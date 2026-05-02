/// OBJ File Creation
module objgeometry;

import bindbc.opengl;
import std.stdio, std.conv, std.algorithm, std.array, std.string;
import std.typecons : Tuple, tuple;
import geometry;
import error;
import linear;
import halfedge;


// Handle to a current extrusion so that recomputing raycast is not required for click and drag
struct ExtrusionHandle {
    int    heFaceIdx;       // top n-gon face slot (reused original)
    int[]  newCorners;      // indices into mHEVertices of the displaced top ring
    vec3[] basePositions;   // original corner positions (one per newCorners entry)
    vec3   normal;          // face normal at extrude time
}

/// Geometry stores all of the vertices and/or indices for a 3D object.
/// Geometry also has the responsibility of setting up the 'attributes'
class SurfaceOBJ : ISurface{
    GLuint mVBO;
    GLuint mIBO;

    HEVertex[] mHEVertices;
    HEFace[]   mHEFaces;
    HalfEdge[] mHalfEdges;

    GLfloat[] mVertexData;
    GLuint[]  mIndexData;

    // Maps from a triangle to the face in the HE data structure, since we are triangulating all faces.
    int[] mTriangleToFace;

    /// Geometry data
    this(string filename){
        MakeOBJ(filename);
    }

    GLfloat[] GetVertexData() { return mVertexData; }
    GLuint[]  GetIndexData()  { return mIndexData;  }

    void MakeOBJ(string filepath){
        // Temporary raw data from file
        GLfloat[] positions;
        GLfloat[] normals;

        // Faces as arrays of (vIdx, nIdx) corner tuples (0-based, -1 means missing)
        Tuple!(int, int)[][] faces;

        File file = File(filepath);

        foreach (line; file.byLine) {
            auto str = to!string(line);

            if (str.startsWith("v ")) {
                auto t = str.split();
                positions ~= to!float(t[1]);
                positions ~= to!float(t[2]);
                positions ~= to!float(t[3]);
            } else if (str.startsWith("vn ")) {
                auto t = str.split();
                normals ~= to!float(t[1]);
                normals ~= to!float(t[2]);
                normals ~= to!float(t[3]);
            } else if (str.startsWith("f ")) {
                auto t = str.split();
                Tuple!(int, int)[] face;

                for (int i = 1; i < t.length; i++) {
                    auto parts = t[i].split("/");

                    int vIdx = to!int(parts[0]);
                    
                    // deal with negative indices for vertices
                    if (vIdx < 0) {
                        vIdx = cast(int)(positions.length / 3) + vIdx;
                    } else {
                        vIdx -= 1; //bc of it being 1-indexed
                    }

                    int nIdx = 0;
                    if (parts.length == 3 && parts[2].length > 0) {
                        nIdx = to!int(parts[2]);
                    }

                    // deal with negative indices for normals
                    if (nIdx < 0) {
                        nIdx = cast(int)(normals.length / 3) + nIdx;
                    }
                    else {
                        nIdx -= 1; //bc of it being 1-indexed
                    }

                    face ~= tuple(vIdx, nIdx);
                }
                faces ~= face;
            }
        }

        // Populate HE representation
        BuildHalfEdge(positions, normals, faces);

        BuildGPUBuffers();

        glGenVertexArrays(1, &mVAO);
        glBindVertexArray(mVAO);

        glGenBuffers(1, &mIBO);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mIBO);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,
            mIndexData.length * GLuint.sizeof,
            mIndexData.ptr,
            GL_STATIC_DRAW);

        glGenBuffers(1, &mVBO);
        glBindBuffer(GL_ARRAY_BUFFER, mVBO);
        glBufferData(GL_ARRAY_BUFFER,
            mVertexData.length * GLfloat.sizeof,
            mVertexData.ptr,
            GL_STATIC_DRAW);

        SetVertexAttributes!VertexFormat3F3F();

        glBindVertexArray(0);
        DisableVertexAttributes!VertexFormat3F3F();
    }

    // Build the half-edge structure from parsed OBJ data
    void BuildHalfEdge(GLfloat[] positions, GLfloat[] normals, Tuple!(int, int)[][] faces) {
        int numVerts = cast(int)(positions.length / 3);
        mHEVertices.length = numVerts;
        for (int i = 0; i < numVerts; i++) {
            mHEVertices[i].position = vec3(positions[i*3], positions[i*3 + 1], positions[i*3 + 2]);
            mHEVertices[i].outHalfEdge = -1;
        }

        int[Tuple!(int, int)] edgeMap;

        // process each face
        foreach (faceIdx, face; faces) {
            if (face.length < 3) continue;

            int n = cast(int)face.length;
            int firstHe = cast(int)mHalfEdges.length;

            // process each edge going around this face
            for (int i = 0; i < n; i++) {
                int nexti = (i + 1) % n;

                HalfEdge he;
                he.vertex = face[nexti][0];
                he.face   = cast(int)faceIdx;
                he.next   = firstHe + nexti;

                int nIdx = face[nexti][1];
                if (nIdx >= 0) {
                    he.normal = vec3(normals[nIdx*3], normals[nIdx*3 + 1], normals[nIdx*3 + 2]);
                } else {
                    he.normal = vec3(0.0f, 0.0f, 1.0f);
                }

                mHalfEdges ~= he;

                int startV = face[i][0];
                int endV   = face[nexti][0];
                edgeMap[tuple(startV, endV)] = firstHe + i;

                if (mHEVertices[startV].outHalfEdge == -1) {
                    mHEVertices[startV].outHalfEdge = firstHe + i;
                }
            }

            HEFace hef;
            hef.halfEdge = firstHe; // arbitrarily add the first he in this face
            mHEFaces ~= hef;
        }

        // pair twin half-edges since for a manifold mesh each edge has a twin.
        foreach (key, heIdx; edgeMap) {
            auto twinKey= tuple(key[1], key[0]);
            if (twinKey in edgeMap) {
                mHalfEdges[heIdx].twin = edgeMap[twinKey];
            }
        }
    }

    /// Update GPU buffers to match HE structure
    void BuildGPUBuffers() {
        mVertexData     = [];
        mIndexData      = [];
        mTriangleToFace = [];

        foreach (faceIdx, face; mHEFaces) {
            // walk the face's half-edge cycle to find vertices again
            int[] cornerHEs;
            int he = face.halfEdge;
            do {
                cornerHEs ~= he;
                he = mHalfEdges[he].next;
            } while (he != face.halfEdge);

            GLuint[] cornerIndices;
            foreach (heIdx; cornerHEs) {
                HalfEdge h = mHalfEdges[heIdx];
                vec3 p = mHEVertices[h.vertex].position;
                vec3 n = h.normal;

                GLuint vi = cast(GLuint)(mVertexData.length / 6);
                mVertexData ~= p.x;
                mVertexData ~= p.y;
                mVertexData ~= p.z;
                mVertexData ~= n.x;
                mVertexData ~= n.y;
                mVertexData ~= n.z;
                cornerIndices ~= vi;
            }

            // triangulate the faces
            for (int i = 1; i + 1 < cast(int)cornerIndices.length; ++i) {
                mIndexData ~= cornerIndices[0];
                mIndexData ~= cornerIndices[i];
                mIndexData ~= cornerIndices[i + 1];
                mTriangleToFace ~= cast(int)faceIdx;
            }
        }
    }

    /// Render our geometry from GPU bufferes
    override void Render(){
        glBindVertexArray(mVAO);
        glDrawElements(GL_TRIANGLES, cast(GLuint)mIndexData.length, GL_UNSIGNED_INT, null);
    }

    void UpdateBuffers() {
        glBindVertexArray(mVAO);

        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mIBO);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,
            mIndexData.length * GLuint.sizeof,
            mIndexData.ptr,
            GL_DYNAMIC_DRAW);

        glBindBuffer(GL_ARRAY_BUFFER, mVBO);
        glBufferData(GL_ARRAY_BUFFER,
            mVertexData.length * GLfloat.sizeof,
            mVertexData.ptr,
            GL_DYNAMIC_DRAW);

        glBindVertexArray(0);
    }


    // Extrude a face by modifying HE data structure and returning a handle to keep track of which face is being extruded
    ExtrusionHandle BeginExtrudeFace(int faceIndex) {
        if (faceIndex < 0 || faceIndex >= cast(int)mTriangleToFace.length) return ExtrusionHandle.init;
        int heFaceIdx = mTriangleToFace[faceIndex];

        // walk the face's half-edges
        int[] boundary;
        int he = mHEFaces[heFaceIdx].halfEdge;
        do {
            boundary ~= he;
            he = mHalfEdges[he].next;
        } while (he != mHEFaces[heFaceIdx].halfEdge);

        int n = cast(int)boundary.length;
        if (n < 3) return ExtrusionHandle.init;

        // boundary[i] runs from corners[i] to corners[(i+1) % n]
        int[] corners;
        corners.length = n;
        for (int i = 0; i < n; i++) {
            corners[i] = mHalfEdges[boundary[(i - 1 + n) % n]].vertex;
        }

        // Recalculate normal in case normal given by obj is for texturing or otherwise not accurate
        vec3 p0 = mHEVertices[corners[0]].position;
        vec3 p1 = mHEVertices[corners[1]].position;
        vec3 p2 = mHEVertices[corners[2]].position;
        vec3 faceNormal = Cross(p1 - p0, p2 - p0).Normalize();


        // Duplicate vertices on face and add to mHEVertices
        int firstNewVert = cast(int)mHEVertices.length;
        int[] newCorners;
        newCorners.length = n;
        vec3[] basePositions;
        basePositions.length = n;
        for (int i = 0; i < n; i++) {
            vec3 base = mHEVertices[corners[i]].position;
            HEVertex nv;
            nv.position = base;
            nv.outHalfEdge = -1;
            mHEVertices ~= nv;
            newCorners[i] = firstNewVert + i;
            basePositions[i] = base;
        }

        // make new half edges for the new n extrusion faces. Since each new extrusion is a quad, we need to add three more half edges for the boundary of each new extrusion face.
        int[] heRight; heRight.length = n;
        int[] heTop; heTop.length = n;
        int[] heLeft; heLeft.length = n;
        for (int i = 0; i < n; i++) {
            heRight[i] = cast(int)mHalfEdges.length;
            HalfEdge hr;
            hr.vertex = newCorners[(i + 1) % n];
            mHalfEdges ~= hr;

            heTop[i] = cast(int)mHalfEdges.length;
            HalfEdge ht;
            ht.vertex = newCorners[i];
            mHalfEdges ~= ht;

            heLeft[i] = cast(int)mHalfEdges.length;
            HalfEdge hl;
            hl.vertex = corners[i];
            mHalfEdges ~= hl;
        }

        // create new half edges around the new face
        int[] topHe; topHe.length = n;
        for (int i = 0; i < n; i++) {
            topHe[i] = cast(int)mHalfEdges.length;
            HalfEdge h;
            h.vertex = newCorners[(i + 1) % n];
            h.normal = faceNormal;
            mHalfEdges ~= h;
        }

        // allocate face slots for the n side faces 
        int[] sideFaceIdx; sideFaceIdx.length = n;
        for (int i = 0; i < n; i++) {
            sideFaceIdx[i] = cast(int)mHEFaces.length;
            HEFace sf;
            sf.halfEdge = boundary[i];
            mHEFaces ~= sf;
        }

        // Update the half edges for each side face to match the HE data structure
        for (int i = 0; i < n; i++) {
            vec3 va = mHEVertices[corners[i]].position;
            vec3 vb = mHEVertices[corners[(i + 1) % n]].position;
            vec3 sideNormal = Cross(vb - va, faceNormal).Normalize();

            int b = boundary[i];
            int r = heRight[i];
            int t = heTop[i];
            int l = heLeft[i];

            mHalfEdges[b].face   = sideFaceIdx[i];
            mHalfEdges[b].next   = r;
            mHalfEdges[b].normal = sideNormal;

            mHalfEdges[r].face   = sideFaceIdx[i];
            mHalfEdges[r].next   = t;
            mHalfEdges[r].normal = sideNormal;

            mHalfEdges[t].face   = sideFaceIdx[i];
            mHalfEdges[t].next   = l;
            mHalfEdges[t].normal = sideNormal;

            mHalfEdges[l].face   = sideFaceIdx[i];
            mHalfEdges[l].next   = b;
            mHalfEdges[l].normal = sideNormal;

            int iNext = (i + 1) % n;
            int iPrev = (i - 1 + n) % n;
            mHalfEdges[r].twin = heLeft[iNext];
            mHalfEdges[l].twin = heRight[iPrev];

            mHalfEdges[t].twin = topHe[i];
        }

        // Update the new face's half edges
        mHEFaces[heFaceIdx].halfEdge = topHe[0];
        for (int i = 0; i < n; i++) {
            mHalfEdges[topHe[i]].face = heFaceIdx;
            mHalfEdges[topHe[i]].next = topHe[(i + 1) % n];
            mHalfEdges[topHe[i]].twin = heTop[i];
        }


        for (int i = 0; i < n; i++) {
            mHEVertices[newCorners[i]].outHalfEdge = topHe[i];
        }

        BuildGPUBuffers();
        UpdateBuffers();

        ExtrusionHandle h;
        h.heFaceIdx = heFaceIdx;
        h.newCorners = newCorners;
        h.basePositions = basePositions;
        h.normal = faceNormal;
        return h;
    }


    // The per frame update to the extrusion face, simply change the position for each vertex on the extrusion face
    void UpdateExtrudeFace(ExtrusionHandle h, float displacement) {
        vec3 offset = h.normal * (displacement);
        foreach (j; 0 .. cast(int)h.newCorners.length) {
            mHEVertices[h.newCorners[j]].position = h.basePositions[j] + offset;
        }
        BuildGPUBuffers();
        UpdateBuffers();
    }
}
