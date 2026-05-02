// Half-edge structs and potential helpers

module halfedge;

import linear;

struct HEVertex {
    vec3 position;
    int  outHalfEdge = -1; // arbitrary half edge coming out of the vertex
}

struct HEFace {
    int halfEdge = -1; // arbitrary half edge belonging to the face
}
struct HalfEdge {
    int  vertex = -1; // from vertex idx
    int  twin   = -1;   // twin edge idx
    int  next   = -1;   // next half-edge around this face
    int  face   = -1;   // face this half-edge borders (with ccw winding order)
    vec3 normal;        // shading normal at the destination corner (from OBJ vn)
}
