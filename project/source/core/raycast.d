/// Raycasting / picking module.
module raycast;

import linear;
import std.math : abs, sqrt, tan;
import std.stdio;
import bindbc.opengl;

// ─────────────────────────────────────────────
// Data types
// ─────────────────────────────────────────────

struct Ray {
    vec3 origin;
    vec3 direction;
}

struct HitResult {
    bool  hit = false;
    float t = float.max;
    int   faceIndex = -1;
    vec3  hitPoint;
    vec3  normal;
    vec3[3] vertices;
}

bool RayTriangle(Ray ray, vec3 v0, vec3 v1, vec3 v2, out float t) {
    const float EPSILON = 0.00000001f;

    vec3 edge1 = v1 - v0;
    vec3 edge2 = v2 - v0;

    vec3  h = Cross(ray.direction, edge2);
    float a = Dot(edge1, h);



    if (abs(a) < EPSILON) return false;

    float f = 1.0f / a;
    vec3  s = ray.origin - v0;
    float u = f * Dot(s, h);
    if (u < 0.0f || u > 1.0f) return false;

    vec3  q = Cross(s, edge1);
    float v = f * Dot(ray.direction, q);
    if (v < 0.0f || u + v > 1.0f) return false;

    t = f * Dot(edge2, q);
    
    return t > EPSILON;
}


HitResult RaycastMesh(Ray ray,
                      GLfloat[] vertexData,
                      GLuint[]  indexData,
                      mat4      modelMatrix)
{
    HitResult best;
    for (int i = 0; i + 2 < cast(int)indexData.length; i += 3) {
        int i0 = indexData[i  ] * 6;
        int i1 = indexData[i+1] * 6;
        int i2 = indexData[i+2] * 6;

        vec3 v0 = TransformPoint(modelMatrix, vec3(vertexData[i0], vertexData[i0+1], vertexData[i0+2]));
        vec3 v1 = TransformPoint(modelMatrix, vec3(vertexData[i1], vertexData[i1+1], vertexData[i1+2]));
        vec3 v2 = TransformPoint(modelMatrix, vec3(vertexData[i2], vertexData[i2+1], vertexData[i2+2]));

        float t;
        if (RayTriangle(ray, v0, v1, v2, t) && t < best.t) {
            best.hit       = true;
            best.t         = t;
            best.faceIndex = i / 3;
            best.hitPoint  = ray.origin + ray.direction * t;
            best.vertices  = [v0, v1, v2];
            best.normal    = Cross(v1 - v0, v2 - v0).Normalize();
        }
    }

    return best;
}


Ray ScreenToRay(float mouseX,   float mouseY,
                float screenW,  float screenH,
                vec3  eyePos,
                vec3  forward,  vec3 right,   vec3 up,
                float fovY,     float aspect)
{
    float ndcX =  (2.0f * mouseX / screenW) - 1.0f;
    float ndcY = -((2.0f * mouseY / screenH) - 1.0f);


    float halfH = tan(fovY * 0.5f);

    vec3 dir = -forward + right * (ndcX * halfH) + up    * (ndcY * halfH);

    Ray ray;
    ray.origin    = eyePos;
    ray.direction = dir.Normalize();
    return ray;
}

// ─────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────

/// Multiply a mat4 by a position vector (w=1) and return the xyz result.
private vec3 TransformPoint(mat4 m, vec3 v) {
    vec4 r = m * vec4(v, 1.0f);
    return vec3(r.x, r.y, r.z);
}