/// This represents a camera abstraction.
module camera;

import std.math;
import linear;
import bindbc.opengl;

/// Camera abstraction.
class Camera{
    mat4 mViewMatrix;
    mat4 mProjectionMatrix;

    vec3 mEyePosition;          /// This is our 'translation' value
    // Axis of the camera
    vec3 mUpVector;             /// This is 'up' in the world
    vec3 mForwardVector;        /// This is on the camera axis
    vec3 mRightVector;          /// This is where 'right' is

    float mLastMouseX = 0.0f;
    float mLastMouseY = 0.0f;

    float speed = 0.1f;

    /// Constructor for a camera
    this(){
        // Setup our camera (view matrix) 
        mViewMatrix = MakeMatrix4Identity();

        // Setup our perspective projection matrix
        // NOTE: Assumption made here is our window is always 640/480 or the similar aspect ratio.
        mProjectionMatrix = MakeMatrix4Perspective(90.0f.ToRadians,1.0f, 0.1f, 1000.0f);

        /// Initial Camera setup
        mEyePosition    = vec3(0.0f, 0.0f, 0.0f);
        // Eye position
        // Forward vector matching the positive z-axis
        mForwardVector  = vec3(0.0f, 0.0f, 1.0f);
        // Where up is in the world initially
        mUpVector       = vec3(0.0f,1.0f,0.0f);
        // Where right is initially
        mRightVector    = vec3(1.0f, 0.0f, 0.0f);

    }

    /// Position the eye of the camera in the world
    void SetCameraPosition(vec3 v){
        mEyePosition = v;
        UpdateViewMatrix();
    }
    /// Position the eye of the camera in the world
    void SetCameraPosition(float x, float y, float z){
        mEyePosition = vec3(x,y,z);
        UpdateViewMatrix();
    }

    /// Builds a matrix for where the matrix is looking
    /// given the following parameters
    mat4 LookAt(vec3 eye, vec3 direction, vec3 up){
        // Handle the translation, but negate the values
        mat4 translation = MakeMatrix4Translation(-mEyePosition);
        
        mat4 look = mat4(mRightVector.x,    mRightVector.y,     mRightVector.z  , 0.0f,
                         mUpVector.x,       mUpVector.y,        mUpVector.z     , 0.0f,
                         mForwardVector.x,  mForwardVector.y,   mForwardVector.z, 0.0f,
                         0.0f, 0.0f, 0.0f, 1.0f);
				look = look.Matrix4Transpose();

        return (look * translation); 
    }

    /// Sets the view matrix and also retrieves it
    /// Retrieves the camera view matrix
    mat4 UpdateViewMatrix(){
        mViewMatrix = LookAt(mEyePosition,
                             mEyePosition + mForwardVector,
                             mUpVector);
        return mViewMatrix;
    }

    void SeedMousePosition(float mouseX, float mouseY){
        mLastMouseX = mouseX;
        mLastMouseY = mouseY;
    }


    void MouseLook(float mouseX, float mouseY){
        float deltaX = (mouseX - mLastMouseX) * 0.005f;
        float deltaY = (mouseY - mLastMouseY) * 0.005f;

        mForwardVector = mat3(MakeMatrix4RotationY(deltaX)) * mForwardVector;
        mForwardVector = mForwardVector.Normalize();

        vec3 worldUp = vec3(0.0f, 1.0f, 0.0f);
        mRightVector = Cross(mForwardVector, worldUp).Normalize();

        mUpVector    = Cross(mRightVector, mForwardVector).Normalize();

        mLastMouseX = mouseX;
        mLastMouseY = mouseY;
        UpdateViewMatrix();
    }

    void MoveForward(){
        UpdateViewMatrix();
		vec3 direction = mForwardVector;
		direction = direction * speed;		
        SetCameraPosition(mEyePosition.x - direction.x, mEyePosition.y - direction.y,mEyePosition.z - direction.z);
    }

    void MoveBackward(){
        UpdateViewMatrix();
		vec3 direction = mForwardVector;
		direction = direction * speed;		
        SetCameraPosition(mEyePosition.x + direction.x, mEyePosition.y + direction.y,mEyePosition.z + direction.z);
    }

    void MoveLeft(){
        UpdateViewMatrix();
        vec3 direction = mRightVector;
		direction = direction * speed;		
        SetCameraPosition(mEyePosition.x - direction.x, mEyePosition.y - direction.y, mEyePosition.z - direction.z);
    }

    void MoveRight(){
        UpdateViewMatrix();
		vec3 direction = mRightVector;
		direction = direction * speed;		
        SetCameraPosition(mEyePosition.x + direction.x, mEyePosition.y + direction.y,  mEyePosition.z + direction.z);
    }

    void MoveUp(){
        UpdateViewMatrix();
        SetCameraPosition(mEyePosition.x,mEyePosition.y +speed,mEyePosition.z);
    }

    void MoveDown(){
        UpdateViewMatrix();
        SetCameraPosition(mEyePosition.x,mEyePosition.y - speed,mEyePosition.z);
    }
}
