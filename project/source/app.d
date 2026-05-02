import std.stdio, std.math;
import core, linear, platform;

enum float kPixelsPerUnit   = 200.0f; // 1 world unit per 200 pixels of drag along the projected normal

class MyGraphicsApp : GraphicsApp{
	bool mRenderWireframe = false;
	bool  mLeftMouseDown  = false;
	bool  mDragActive     = false;
	float mDragStartX, mDragStartY;
	ExtrusionHandle mActiveExtrusion;
	SurfaceOBJ mMesh;
	vec2  mScreenExtrudeDir;
	vec3 lightPos;

	// Derived class destructor, generally will always call the base class constructor in this setup to
	// help initialize SDL, OpenGL, etc.
	this(string title, int width, int height, int major_ogl_version, int minor_ogl_version){
		super(title,width,height,major_ogl_version,minor_ogl_version);
	}

	override void SetupScene(string obj_filename){
		// Create a pipeline and associate it with a material
		// that can be attached to meshes.
		Pipeline basicPipeline = new Pipeline("basic","./pipelines/solid/vert.glsl","./pipelines/solid/frag.glsl");
		IMaterial basicMaterial    = new BasicMaterial("basic");

		// Create an object and add it to our scene tree
		ISurface obj = new SurfaceOBJ(obj_filename); 
		MeshNode  m        = new MeshNode("mesh",obj,basicMaterial);
		mSceneTree.GetRootNode().AddChildSceneNode(m);

		mMesh = cast(SurfaceOBJ) obj;

		// Add three uniforms to the basic material.
		// The 4th parameter is set to the pointer where the value will be updated each frame.
		// Becauses the model matrix will be different among models, then we will just leave
		// this null for now.
		basicMaterial.AddUniform(new Uniform("uModel", "mat4", null));
		basicMaterial.AddUniform(new Uniform("uView", "mat4", mCamera.mViewMatrix.DataPtr()));
		basicMaterial.AddUniform(new Uniform("uProjection", "mat4", mCamera.mProjectionMatrix.DataPtr()));

		mCamera.SetCameraPosition(0.0f, 0.0f, 2.0f);


	}

	override void Input(){
		static bool wasRightMouseHeld = false;

		SDL_Event event;
		while(SDL_PollEvent(&event)){
			if(event.type == SDL_EVENT_QUIT){
				writeln("Exit event triggered (probably clicked 'x' at top of the window)");
				mGameIsRunning = false;
			}
			if(event.type == SDL_EVENT_KEY_DOWN){
				if(event.key.key == SDLK_ESCAPE){
					writeln("Pressed escape key and now exiting...");
					mGameIsRunning = false;
				} else if(event.key.key == SDLK_TAB){
					mRenderWireframe = !mRenderWireframe;
				}
			}

			if(event.type == SDL_EVENT_MOUSE_BUTTON_DOWN && event.button.button == SDL_BUTTON_LEFT){
				mLeftMouseDown = true;
				mDragStartX    = event.button.x;
				mDragStartY    = event.button.y;
			}
			if(event.type == SDL_EVENT_MOUSE_BUTTON_UP && event.button.button == SDL_BUTTON_LEFT){
				mLeftMouseDown   = false;
				mDragActive      = false;
				mActiveExtrusion = ExtrusionHandle.init;
			}
		}

		// Poll keyboard state every frame for smooth continuous movement
		const(bool)* keystate = SDL_GetKeyboardState(null);
		if(keystate[SDL_SCANCODE_W]) mCamera.MoveForward();
		if(keystate[SDL_SCANCODE_S]) mCamera.MoveBackward();
		if(keystate[SDL_SCANCODE_A]) mCamera.MoveLeft();
		if(keystate[SDL_SCANCODE_D]) mCamera.MoveRight();
		if(keystate[SDL_SCANCODE_E]) mCamera.MoveUp();
		if(keystate[SDL_SCANCODE_Q]) mCamera.MoveDown();
		bool rightMouseHeld = cast(bool)(SDL_GetMouseState(null, null) & SDL_BUTTON_RMASK);
		if(rightMouseHeld){
			float mouseX, mouseY;
			SDL_GetMouseState(&mouseX, &mouseY);
			if(!wasRightMouseHeld){
				mCamera.SeedMousePosition(mouseX, mouseY);
			}
			mCamera.MouseLook(mouseX, mouseY);
		}
		wasRightMouseHeld = rightMouseHeld;
	}


	override void Update(){
		// Update our first object
		MeshNode m = cast(MeshNode)mSceneTree.FindNode("mesh");
		m.mModelMatrix = MakeMatrix4Translation(vec3(0.0f,0.0f,-1.0f));

		if(mLeftMouseDown){
			float mx, my;
			SDL_GetMouseState(&mx, &my);
			float dx = mx - mDragStartX;
			float dy = my - mDragStartY;

			if(!mDragActive){
				float fovY   = 90.0f * (PI / 180.0f);
				float aspect = 1280.0f / 960.0f;

				Ray ray = ScreenToRay(
					mDragStartX, mDragStartY, 1280.0f, 960.0f,
					mCamera.mEyePosition,
					mCamera.mForwardVector,
					mCamera.mRightVector,
					mCamera.mUpVector,
					fovY, aspect
				);

				HitResult hit = RaycastMesh(ray, mMesh.GetVertexData(),mMesh.GetIndexData(),m.mModelMatrix);
				if(hit.hit){
					mActiveExtrusion = mMesh.BeginExtrudeFace(hit.faceIndex);
					mScreenExtrudeDir = ComputeScreenExtrudeDir(mActiveExtrusion, m.mModelMatrix, mCamera, 1280.0f, 960.0f);
					mDragActive = true;
					
				}
			}

			if(mDragActive){
				float screenAlong = dx * mScreenExtrudeDir.x + dy * mScreenExtrudeDir.y;
				float displacement = screenAlong / kPixelsPerUnit;
				mMesh.UpdateExtrudeFace(mActiveExtrusion, displacement);
			}
		}
	}

	override void Render(){
		if(mRenderWireframe){
			glPolygonMode(GL_FRONT_AND_BACK,GL_LINE); 
		}else{
			glPolygonMode(GL_FRONT_AND_BACK,GL_FILL); 
		}

		mRenderer.Render(mSceneTree,mCamera);
	}
}


vec2 ComputeScreenExtrudeDir(ExtrusionHandle h, mat4 model, Camera cam, float w, float hpx){
	vec3 c = vec3(0.0f, 0.0f, 0.0f); // centroid of face
	foreach(p; h.basePositions) c = c + p;
	c = c * (1.0f / cast(float)h.basePositions.length);

	// convert it to screen space
	mat4 mvp = cam.mProjectionMatrix * cam.mViewMatrix * model;
	vec4 a = mvp * vec4(c.x, c.y, c.z, 1.0f);
	vec4 b = mvp * vec4(c.x + h.normal.x, c.y + h.normal.y, c.z + h.normal.z, 1.0f);

	writeln(a.w, b.w);
	float ax = a.x / a.w, ay = a.y / a.w;
	float bx = b.x / b.w, by = b.y / b.w;

	float sax = (ax * 0.5f + 0.5f) * w;
	float say = (1.0f - (ay * 0.5f + 0.5f)) * hpx;
	float sbx = (bx * 0.5f + 0.5f) * w;
	float sby = (1.0f - (by * 0.5f + 0.5f)) * hpx;

	float ddx = sbx - sax;
	float ddy = sby - say;
	float len = sqrt(ddx*ddx + ddy*ddy);

	if(len < 1e-4f) return vec2(0.0f, -1.0f);
	return vec2(ddx/len, ddy/len);
}

/// Program entry point
/// NOTE: When debugging, this is '_Dmain'
void main(string[] args)
{
	if (args.length != 2) {
			writeln("Usage: dub -- path_to_obj.obj");
			return;
	}
	GraphicsApp app = new MyGraphicsApp("dlang - OpenGL 4.5 PSET template",1280,960,4,5);
	app.Loop(args[1]);
}
