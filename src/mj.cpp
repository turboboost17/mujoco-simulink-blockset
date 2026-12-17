// Copyright 2022-2023 The MathWorks, Inc.
#include "mj.hpp"
#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <stdlib.h>
#include <string.h> 
#include <fstream>
#include <cstdio>

// STATIC AND GLOBALS

std::recursive_mutex glfwMutex; 
// OpenGL is not reentrant (and not thread safe). 
// Lock the graphics library so that no other thread can use opengl.

namespace
{
std::once_flag errorHandlerOnce;
std::mutex pluginLoadMutex;
bool pluginLibrariesLoaded = false;

[[noreturn]] void mujocoErrorHandler(const char* message)
{
    throw MuJoCoFatalError(message && message[0] ? message : "MuJoCo reported an unspecified fatal error.");
}

void addCandidate(std::vector<std::filesystem::path>& candidates, const std::filesystem::path& candidate)
{
    if(candidate.empty())
    {
        return;
    }

    std::filesystem::path normalized = candidate.lexically_normal();
    if(std::find(candidates.begin(), candidates.end(), normalized) == candidates.end())
    {
        candidates.push_back(normalized);
    }
}

void addRootCandidates(std::vector<std::filesystem::path>& candidates, const std::filesystem::path& root)
{
    addCandidate(candidates, root / "bin" / "mujoco_plugin");

#ifdef _WIN32
    const std::vector<std::string> archDirs = {"win64"};
#elif defined(__aarch64__)
    const std::vector<std::string> archDirs = {"linux-aarch64"};
#else
    const std::vector<std::string> archDirs = {"linux-x86_64", "glnxa64"};
#endif

    for(const auto& archDir : archDirs)
    {
        addCandidate(candidates, root / "lib" / archDir / "mujoco" / "bin" / "mujoco_plugin");
    }
}

void addAncestorCandidates(std::vector<std::filesystem::path>& candidates, const std::filesystem::path& start)
{
    for(std::filesystem::path cursor = start; !cursor.empty(); )
    {
        addRootCandidates(candidates, cursor);
        std::filesystem::path parent = cursor.parent_path();
        if(parent == cursor)
        {
            break;
        }
        cursor = parent;
    }
}

std::vector<std::filesystem::path> pluginDirectoryCandidates(const std::string& xmlFile)
{
    std::vector<std::filesystem::path> candidates;

#ifdef _WIN32
    if(const wchar_t* envPluginDir = _wgetenv(L"MUJOCO_PLUGIN_DIR"))
    {
        addCandidate(candidates, std::filesystem::path(envPluginDir));
    }
#else
    if(const char* envPluginDir = std::getenv("MUJOCO_PLUGIN_DIR"))
    {
        addCandidate(candidates, std::filesystem::u8path(envPluginDir));
    }
#endif

    std::error_code ec;
    if(!xmlFile.empty())
    {
        std::filesystem::path xmlPath = std::filesystem::u8path(xmlFile);
        std::filesystem::path absoluteXmlPath = std::filesystem::absolute(xmlPath, ec);
        if(!ec)
        {
            addAncestorCandidates(candidates, absoluteXmlPath.parent_path());
        }
        else
        {
            ec.clear();
            addAncestorCandidates(candidates, xmlPath.parent_path());
        }
    }

    std::filesystem::path cwd = std::filesystem::current_path(ec);
    if(!ec)
    {
        addRootCandidates(candidates, cwd);
    }

    return candidates;
}

bool hasPluginLibrary(const std::filesystem::path& directory)
{
    std::error_code ec;
    if(!std::filesystem::is_directory(directory, ec))
    {
        return false;
    }

    for(std::filesystem::directory_iterator it(directory, ec), end; it != end && !ec; it.increment(ec))
    {
        if(!it->is_regular_file(ec))
        {
            continue;
        }

        std::string extension = it->path().extension().string();
        std::transform(extension.begin(), extension.end(), extension.begin(),
            [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });

        if(extension == ".dll" || extension == ".so" || extension == ".dylib")
        {
            return true;
        }
    }

    return false;
}

void loadPluginLibrariesForXml(const std::string& xmlFile)
{
    std::lock_guard<std::mutex> lock(pluginLoadMutex);
    if(pluginLibrariesLoaded)
    {
        return;
    }

    for(const auto& pluginDir : pluginDirectoryCandidates(xmlFile))
    {
        if(hasPluginLibrary(pluginDir))
        {
            mj_loadAllPluginLibraries(pluginDir.u8string().c_str(), nullptr);
            pluginLibrariesLoaded = true;
            return;
        }
    }
}
}

using std::shared_ptr;

void installMuJoCoErrorHandler()
{
    std::call_once(errorHandlerOnce, [] {
        mju_user_error = &mujocoErrorHandler;
    });
}

mjModel* mj_loadXMLWithPlugins(const std::string& file, const mjVFS* vfs, char* error, int error_sz)
{
    installMuJoCoErrorHandler();
    if(mj_version() != mjVERSION_HEADER)
    {
        std::snprintf(error, error_sz,
            "MuJoCo header/runtime mismatch: compiled with %d, loaded %d. Rebuild all MEX files and plugins with the installed SDK.",
            mjVERSION_HEADER, mj_version());
        return nullptr;
    }
    try
    {
        loadPluginLibrariesForXml(file);
        return mj_loadXML(file.c_str(), vfs, error, error_sz);
    }
    catch(const MuJoCoFatalError& fatalError)
    {
        std::snprintf(error, error_sz, "MuJoCo fatal error: %s", fatalError.what());
        return nullptr;
    }
}

// Aligned malloc - Visual Studio Specific implementation
// #include <malloc.h>
// #define MALLOC(buf, alignment) _aligned_malloc(buf, alignment)
// #define FREE(buf) _aligned_free(buf)

#define MALLOC(buf, alignment) malloc(buf)
#define FREE(buf) free(buf)

// MODEL --------------------------------------------------------------------------
int MujocoModelInstance::initMdl(std::string file, bool shouldInitCam, bool shouldGetCami)
{
    char err[1000] = "err";
    m = mj_loadXMLWithPlugins(file, 0, err, 1000);
    if (!m) 
    {
        lastError = err;
        return -1;
    }

    ci = getControlInterface();
    si = getSensorInterface();

    int errCode = 0;
    if(shouldInitCam)
    {
        errCode = initCameras();
        if(shouldGetCami)
        {
            cami = getCameraInterface();
        }
        else
        {
            cami.count = 0;
        }
    }

    return errCode;
}

int MujocoModelInstance::initCameras()
{
    int ncams = m->ncam;
    for(int camIndex=0; camIndex<ncams; camIndex++)
    {
        offscreenCam.push_back(std::make_shared<MujocoGUI>());
        cameraRenderEnabled.push_back(true);

        guiErrCodes offscreenStatus = offscreenCam[camIndex]->init(this, MJ_OFFSCREEN);
        if(offscreenStatus != NO_ERR)
        {
            // TODO better error message with code
            return -2;
        }

        offscreenCam[camIndex]->camType = mjCAMERA_FIXED; // only handling fixed type camera now. assuming all cameras in xml as fixed type!
        offscreenCam[camIndex]->camId = camIndex;
    }
    return 0;
}

int MujocoModelInstance::initData()
{
    char err[1000] = "err";
    d = mj_makeData(m);
    if(!d) return -1;
    if(pipelinedRender && !offscreenCam.empty())
    {
        renderSnapshot = mj_makeData(m);
        if(!renderSnapshot) return -1;
    }
    return 0;
}

MujocoModelInstance::~MujocoModelInstance()
{
    mj_deleteData(renderSnapshot);
    mj_deleteData(d);
    mj_deleteModel(m);
}

mjModel *MujocoModelInstance::get_m()
{
    return m;
}

mjData *MujocoModelInstance::get_d()
{
    return d;
}

mjData* MujocoModelInstance::getRenderData()
{
    return renderSnapshot ? renderSnapshot : d;
}

void MujocoModelInstance::snapshotForRendering()
{
    std::lock_guard<std::mutex> lock(dMutex);
    mj_copyData(renderSnapshot, m, d);
}

double MujocoModelInstance::getSampleTime()
{
    return m->opt.timestep;
}

sensorInterface MujocoModelInstance::getSensorInterface()
{
    sensorInterface si;
    si.count = m->nsensor;
    
    std::vector<std::string> names;
    for (unsigned index = 0; index < si.count; index++)
    {
        char *namePointer = m->names + m->name_sensoradr[index];
        std::string str(namePointer);
        names.push_back(str);
    }
    si.names = names;

    std::vector<unsigned> dim;
    si.scalarCount = 0;
    for (unsigned index = 0; index < si.count; index++)
    {
        unsigned sensor_dim = m->sensor_dim[index];
        dim.push_back(sensor_dim);
        si.scalarCount += sensor_dim;
    }
    si.dim = dim;

    std::vector<unsigned> addr;
    for (unsigned index = 0; index < si.count; index++)
    {
        unsigned sensor_addr = m->sensor_adr[index];
        addr.push_back(sensor_addr);
    }
    si.addr = addr;
    return si;
}

controlInterface MujocoModelInstance::getControlInterface()
{
    controlInterface ci;
    ci.count = m->nu;

    // One name per control (nu), not per actuator (nactuator): a multi-input actuator such as
    // <orientation input="quat"> takes several controls, named <actuator>_<input>
    std::vector<std::string> names(ci.count);
    for (int act = 0; act < m->nactuator; act++)
    {
        std::string actName(m->names + m->name_actuatoradr[act]);
        int ctrlAdr = m->actuator_ctrladr[act];
        int ctrlNum = m->actuator_ctrlnum[act];
        for (int input = 0; input < ctrlNum; input++)
        {
            if (ctrlNum == 1)
            {
                names[ctrlAdr + input] = actName;
                continue;
            }
            const char *inputName = mj_actuatorInputName(m, act, input);
            std::string suffix = (inputName && inputName[0]) ? inputName : std::to_string(input);
            for (char &ch : suffix)
            {
                if (!std::isalnum(static_cast<unsigned char>(ch)))
                {
                    ch = '_';
                }
            }
            names[ctrlAdr + input] = actName + "_" + suffix;
        }
    }
    ci.names = names;
    return ci;
}

cameraInterface MujocoModelInstance::getCameraInterface()
{
    // CALL THIS FUNCTION ONLY FROM MAIN THREAD (MAC) OR THE THREAD THAT HANDLES THE REST OF RENDERING GLFW OPENGL WORK
    // Run init and initCameras before running this
    cameraInterface camiTemp;
    camiTemp.count = static_cast<unsigned>(offscreenCam.size());

    // Validate camera count matches model
    if (static_cast<unsigned>(m->ncam) != camiTemp.count) {
        std::cerr << "[MuJoCo cameraInterface] Warning: m->ncam (" << m->ncam << ") != offscreenCam.size() (" << camiTemp.count << ")\n";
    }

    // Defensive: check pointers before use
    if (!m->name_camadr || !m->names) {
        std::cerr << "[MuJoCo cameraInterface] Error: m->name_camadr or m->names is null.\n";
        camiTemp.count = 0;
        return camiTemp;
    }

    std::vector<std::string> names;
    for(unsigned index=0; index<camiTemp.count; index++)
    {
        // Defensive: check index bounds
        if (index >= static_cast<unsigned>(m->ncam)) {
            std::cerr << "[MuJoCo cameraInterface] Error: Camera index out of bounds: " << index << ".\n";
            break;
        }
        char *namePointer = m->names + m->name_camadr[index];
        std::string str(namePointer);
        names.push_back(str);
    }
    camiTemp.names = names;

    unsigned long rgbAddr = 0;
    unsigned long depthAddr = 0;
    unsigned long segAddr = 0;
    
    for(int index=0; index<camiTemp.count; index++)
    {
        offscreenSize offSize;
        offscreenCam[index]->initInThread(&offSize, true);
        // TODO: handle error from initInThread
        camiTemp.size.push_back(offSize);
        camiTemp.rgbAddr.push_back(rgbAddr);
        camiTemp.depthAddr.push_back(depthAddr);
        camiTemp.segAddr.push_back(segAddr);
        rgbAddr += 3*offSize.height*offSize.width; // location of next rgb or length of rgb stored so far
        depthAddr += offSize.height*offSize.width;
        segAddr += 3*offSize.height*offSize.width; // segmentation uses 3 channels (RGB) like the regular RGB buffer
    }
    camiTemp.rgbLength = rgbAddr;
    camiTemp.depthLength = depthAddr;
    camiTemp.segLength = segAddr;
    return camiTemp;
}

void MujocoModelInstance::step(std::vector<double> u)
{
    // same memory location will be accessed during gui rendering
    dMutex.lock();
    for (unsigned index = 0; index < u.size(); index++)
    {
        d->ctrl[index] = u[index];
    }
    for(int stepIndex = 0; stepIndex < physicsStepsPerSample; ++stepIndex)
    {
        mj_step(m, d);
    }
    dMutex.unlock();
}

int MujocoModelInstance::stateSize(int sig)
{
    return mj_stateSize(m, static_cast<unsigned int>(sig));
}

void MujocoModelInstance::getState(double *state, int sig)
{
    std::lock_guard<std::mutex> lock(dMutex);
    mj_getState(m, d, state, static_cast<unsigned int>(sig));
}

void MujocoModelInstance::resetToState(const double *state, int sig, int key)
{
    std::lock_guard<std::mutex> lock(dMutex);
    if (key >= 0 && key < m->nkey)
    {
        mj_resetDataKeyframe(m, d, key);
    }
    else
    {
        mj_resetData(m, d);
    }
    mj_setState(m, d, state, static_cast<unsigned int>(sig));
    mj_forward(m, d);
}

void MujocoModelInstance::reset(int key)
{
    std::lock_guard<std::mutex> lock(dMutex);
    if (key >= 0 && key < m->nkey)
    {
        mj_resetDataKeyframe(m, d, key);
    }
    else
    {
        mj_resetData(m, d);
    }
    mj_forward(m, d);
}

int MujocoModelInstance::findKeyframe(const std::string &nameOrIndex)
{
    if (nameOrIndex.empty())
    {
        return -1;
    }
    for (int i = 0; i < m->nkey; ++i)
    {
        if (nameOrIndex == std::string(m->names + m->name_keyadr[i]))
        {
            return i;
        }
    }
    char *endptr = nullptr;
    long idx = std::strtol(nameOrIndex.c_str(), &endptr, 10);
    if (endptr != nameOrIndex.c_str() && *endptr == '\0' && idx >= 0 && idx < m->nkey)
    {
        return static_cast<int>(idx);
    }
    return -1;
}

double MujocoModelInstance::getTime()
{
    std::lock_guard<std::mutex> lock(dMutex);
    return d->time;
}

std::vector<double> MujocoModelInstance::getSensor(unsigned index)
{
    std::vector<double> sensorData;

    dMutex.lock();
    auto addrStart = si.addr[index];
    auto addrEnd = addrStart + si.dim[index] - 1;
    for (unsigned i = addrStart; i <= addrEnd; i++)
    {
        sensorData.push_back(d->sensordata[i]);
    }
    dMutex.unlock();
    return sensorData;
}

void forcopy(uint8_t *to, uint8_t *from, size_t size)
{
    for(size_t index = 0; index<size; index++)
    {
        to[index] = from[index];
    }
}

size_t MujocoModelInstance::getCameraRGB(uint8_t *buffer, size_t maxBufferSize)
{
    std::lock_guard<std::mutex> mutLock(camiMutex);
    // if cami.count is 0, either no camera is in model or camera is not initialized
    size_t addr = 0;
    for(int index=0; index<cami.count; index++ )
    {
        size_t rgbArraySize = 3*cami.size[index].height*cami.size[index].width;
        // Safety check: prevent buffer overflow if custom resolution exceeds output buffer
        if (maxBufferSize > 0 && (addr + rgbArraySize) > maxBufferSize) {
            size_t remaining = (addr < maxBufferSize) ? (maxBufferSize - addr) : 0;
            if (remaining > 0 && offscreenCam[index]->rgb) {
                std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
                memcpy(buffer+addr, offscreenCam[index]->rgb, remaining*sizeof(uint8_t));
            }
            return maxBufferSize; // Buffer full, return early
        }
        if (offscreenCam[index]->rgb) {
            std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
            memcpy(buffer+addr, offscreenCam[index]->rgb, rgbArraySize*sizeof(uint8_t));
        }
        addr += rgbArraySize;
    }
    return addr;
}

size_t MujocoModelInstance::getCameraDepth(float *buffer, size_t maxBufferSize)
{
    std::lock_guard<std::mutex> mutLock(camiMutex);
    size_t addr = 0;
    for(int index=0; index<cami.count; index++ )
    {
        size_t depthArraySize = cami.size[index].height*cami.size[index].width;
        // Safety check: prevent buffer overflow if custom resolution exceeds output buffer
        if (maxBufferSize > 0 && (addr + depthArraySize) > maxBufferSize) {
            size_t remaining = (addr < maxBufferSize) ? (maxBufferSize - addr) : 0;
            if (remaining > 0 && offscreenCam[index]->depth) {
                std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
                memcpy(buffer+addr, offscreenCam[index]->depth, remaining*sizeof(float));
            }
            return maxBufferSize; // Buffer full, return early
        }
        if (offscreenCam[index]->depth) {
            std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
            memcpy(buffer+addr, offscreenCam[index]->depth, depthArraySize*sizeof(float));
        }
        addr += depthArraySize;
    }
    return addr;
}

size_t MujocoModelInstance::getCameraSegmentation(uint8_t *buffer, size_t maxBufferSize)
{
    std::lock_guard<std::mutex> mutLock(camiMutex);
    size_t addr = 0;
    for(int index=0; index<cami.count; index++ )
    {
        size_t segArraySize = 3*cami.size[index].height*cami.size[index].width;
        // Safety check: prevent buffer overflow if custom resolution exceeds output buffer
        if (maxBufferSize > 0 && (addr + segArraySize) > maxBufferSize) {
            size_t remaining = (addr < maxBufferSize) ? (maxBufferSize - addr) : 0;
            if (remaining > 0 && offscreenCam[index]->segmentation) {
                std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
                memcpy(buffer+addr, offscreenCam[index]->segmentation, remaining*sizeof(uint8_t));
            }
            return maxBufferSize; // Buffer full, return early
        }
        if (offscreenCam[index]->segmentation) {
            std::lock_guard<std::mutex> mutLock(offscreenCam[index]->camBufferMutex);
            memcpy(buffer+addr, offscreenCam[index]->segmentation, segArraySize*sizeof(uint8_t));
        }
        addr += segArraySize;
    }
    return addr;
}

// GUI rendering ------------------------------------------------------------------

guiErrCodes MujocoGUI::init(std::shared_ptr<MujocoModelInstance> mdlInstance, glTarget openglTarget)
{
    return init(mdlInstance.get(), openglTarget);
}

static int err;
static char des[1000];
void glfwFailCallback(int error, const char* description)
{
    err = error;
    strncpy(des, description, sizeof(des));
}

guiErrCodes MujocoGUI::init(MujocoModelInstance* mdlInstance, glTarget openglTarget)
{
    // sets some variables and initializes opengl. Window creation is done in thread init.
    target = openglTarget;

    // sceneAssetModel resources are uploaded to GPU. Note that the different model instances can share the same GPU resources
    sceneAssetModel = mdlInstance;

    if(target == MJ_OFFSCREEN)
    {
        addMi(mdlInstance);
    }
    
    return NO_ERR;
}

offscreenSize MujocoGUI::cameraSize() const
{
    int width = desiredWidth;
    int height = desiredHeight;
    const mjModel* model = sceneAssetModel->get_m();
    if(width <= 0 || height <= 0)
    {
        width = model->cam_resolution[2*camId];
        height = model->cam_resolution[2*camId+1];
    }
    if(width <= 0 || height <= 0)
    {
        width = model->vis.global.offwidth;
        height = model->vis.global.offheight;
    }
    if(width <= 0 || height <= 0)
    {
        width = 640;
        height = 480;
    }
    return {static_cast<unsigned>(height), static_cast<unsigned>(width)};
}

bool MujocoGUI::allocateCameraBuffers(size_t pixels)
{
    rgb = (unsigned char*) MALLOC(3*pixels, 8);
    depth = (float*) MALLOC(sizeof(float)*pixels, 8);
    segmentation = (unsigned char*) MALLOC(3*pixels, 8);
    rawRGB = (unsigned char*) MALLOC(4*pixels, 8);
    rawDepth = (float*) MALLOC(sizeof(float)*pixels, 8);
    rawSegmentation = (unsigned char*) MALLOC(4*pixels, 8);
    if(!rgb || !depth || !segmentation || !rawRGB || !rawDepth || !rawSegmentation)
    {
        freeCameraBuffers();
        return false;
    }
    memset(rgb, 0, 3*pixels);
    memset(depth, 0, sizeof(float)*pixels);
    memset(segmentation, 0, 3*pixels);
    return true;
}

void MujocoGUI::freeCameraBuffers()
{
    FREE(rgb);
    FREE(depth);
    FREE(segmentation);
    FREE(rawRGB);
    FREE(rawDepth);
    FREE(rawSegmentation);
    rgb = nullptr;
    depth = nullptr;
    segmentation = nullptr;
    rawRGB = nullptr;
    rawDepth = nullptr;
    rawSegmentation = nullptr;
}

void MujocoGUI::initReadback()
{
    if(sceneAssetModel->usePbo)
    {
        const mjrContext& context = renderOwner ? renderOwner->con : con;
        if(!readback.init(viewport.width, viewport.height, sceneAssetModel->renderRGB,
            sceneAssetModel->renderDepth, sceneAssetModel->renderSeg, context.offSamples != 0))
        {
            std::cerr << "[MuJoCo rendering] " << readback.error()
                << "; using Direct pixel readback." << std::endl;
        }
    }
}

guiErrCodes MujocoGUI::initInThread(offscreenSize *offSize, bool stopAtOffScreenSizeCalc,
    MujocoGUI* sharedRenderer)
{
    std::lock_guard<std::recursive_mutex> glLock (glfwMutex); //opengl is not threadsafe or reentrant. lock until it is safe to unlock
    renderOwner = sharedRenderer;
    if(renderOwner)
    {
        if(renderOwner->exited)
        {
            exited = true;
            return WINDOW_CREATION_FAILED;
        }
        window = renderOwner->window;
        mjv_defaultCamera(&cam);
        cam.type = camType;
        cam.fixedcamid = camId;
        const auto size = cameraSize();
        viewport = {0, 0, static_cast<int>(size.width), static_cast<int>(size.height)};
        if(offSize)
        {
            *offSize = size;
        }
        if(!allocateCameraBuffers(static_cast<size_t>(size.width)*size.height))
        {
            exited = true;
            return RGBD_BUFFER_ALLOC_FAILED;
        }
        glfwMakeContextCurrent(window);
        initReadback();
        return NO_ERR;
    }

    glfwSetErrorCallback(&glfwFailCallback);
    if(glfwInit() == 0) 
    {
        exited = true;
        // stop any further opengl work for this object
        return GLFW_INIT_FAILED;
    }

    if(target == MJ_WINDOW)
    {
        glfwWindowHint(GLFW_VISIBLE, GLFW_TRUE);
        glfwWindowHint(GLFW_DOUBLEBUFFER, GLFW_TRUE); 
    }
    else if(target == MJ_OFFSCREEN)
    {
        glfwWindowHint(GLFW_VISIBLE, GLFW_FALSE);
        glfwWindowHint(GLFW_DOUBLEBUFFER, GLFW_FALSE);
    }
    else
    {
        exited = true;
        return UNKNOWN_TARGET;
    }

    window = glfwCreateWindow(800, 800, "Simulation", NULL, NULL);
    if(!window && target == MJ_OFFSCREEN)
    {
        // NVIDIA GLX under PRIME render offload may only expose double-buffered configs.
        // Offscreen cameras render into MuJoCo's framebuffer, so the window buffer mode is immaterial.
        glfwWindowHint(GLFW_DOUBLEBUFFER, GLFW_TRUE);
        window = glfwCreateWindow(800, 800, "Simulation", NULL, NULL);
    }
    if(!window)
    {
        exited = true;
        return WINDOW_CREATION_FAILED;
    }

    glfwMakeContextCurrent(window);

    if(target == MJ_WINDOW) glfwSwapInterval(static_cast<int>(isVsyncOn)); // turn vsync for on screen rendering

    // init all rendering stuff
    mjv_defaultCamera(&cam);
    if (target == MJ_OFFSCREEN)
    {   
        cam.type = camType;
        cam.fixedcamid = camId;
    }
    else
    {
        for(int i=0; i<3; i++)
        {
            cam.lookat[i] = sceneAssetModel->get_m()->stat.center[i];
        }
        
        cam.distance = (sceneAssetModel->get_m()->stat.extent)/zoomLevel;
        cam.type = mjCAMERA_FREE;
    }
 
    mjv_defaultOption(&opt);
    mjv_defaultScene(&scn);
    mjr_defaultContext(&con);

    // upload GPU assets
    mjv_makeScene(sceneAssetModel->get_m(), &scn, 2000);
    std::unique_ptr<mjModel, decltype(&mj_deleteModel)> renderModel(nullptr, mj_deleteModel);
    if(target == MJ_OFFSCREEN && sceneAssetModel->offscreenSamples >= 0)
    {
        renderModel.reset(mj_copyModel(nullptr, sceneAssetModel->get_m()));
        if(!renderModel)
        {
            mjv_freeScene(&scn);
            glfwDestroyWindow(window);
            exited = true;
            return RGBD_BUFFER_ALLOC_FAILED;
        }
        renderModel->vis.quality.offsamples = sceneAssetModel->offscreenSamples;
    }
    mjr_makeContext(renderModel ? renderModel.get() : sceneAssetModel->get_m(), &con, mjFONTSCALE_100);
    con.readDepthMap = mjDEPTH_ZERONEAR;

    // Set target for the current context and verify the same
    if (target == MJ_OFFSCREEN)
    {
        mjr_setBuffer(mjFB_OFFSCREEN, &con);
        if(con.currentBuffer != mjFB_OFFSCREEN)
        {
            mjv_freeScene(&scn);
            mjr_freeContext(&con);
            glfwDestroyWindow(window);
            exited = true;
            return OFFSCREEN_TARGET_NOT_SUPPORTED;
        }

        const auto size = cameraSize();
        unsigned maxWidth = size.width;
        unsigned maxHeight = size.height;
        for(const auto& camera : sceneAssetModel->offscreenCam)
        {
            const auto other = camera->cameraSize();
            maxWidth = std::max(maxWidth, other.width);
            maxHeight = std::max(maxHeight, other.height);
        }
        mjr_resizeOffscreen(maxWidth, maxHeight, &con);
        viewport = {0, 0, static_cast<int>(size.width), static_cast<int>(size.height)};
        if(offSize)
        {
            *offSize = size;
            if(stopAtOffScreenSizeCalc)
            {
                mjv_freeScene(&scn);
                mjr_freeContext(&con);
                glfwDestroyWindow(window);
                return NO_ERR;
            }
        }

        if(!allocateCameraBuffers(static_cast<size_t>(size.width)*size.height))
        {
            mjv_freeScene(&scn);
            mjr_freeContext(&con);
            glfwDestroyWindow(window);

            exited = true;
            return RGBD_BUFFER_ALLOC_FAILED;
        }
        initReadback();

    }

    glfwMakeContextCurrent(NULL);
    return NO_ERR;
}

int MujocoGUI::loopInThread()
{
    if(exited == false && (!renderOwner || !renderOwner->exited))
    {
        mjrContext& con = renderOwner ? renderOwner->con : this->con;
        mjvScene& scn = renderOwner ? renderOwner->scn : this->scn;
        {
            std::lock_guard<std::recursive_mutex> glLock (glfwMutex);
            if(glfwWindowShouldClose(window)) 
            {
                // If user clicks on X to close the visualization. Close opengl window but let the simulation continue.
                releaseInThread();
                return -1;
            }

            {
                if(glfwGetCurrentContext() != window)
                {
                    glfwMakeContextCurrent(window);
                }

                if(renderOwner)
                {
                    std::lock_guard<std::mutex> dataLock(sceneAssetModel->dMutex);
                    mjv_updateCamera(sceneAssetModel->get_m(), sceneAssetModel->getRenderData(), &cam, &scn);
                    // Headlights follow each camera even when scene geometry is shared.
                    mjv_makeLights(sceneAssetModel->get_m(), sceneAssetModel->getRenderData(), &scn);
                }
                else
                {
                    for(int index=0; index<mdlInstances.size(); index++)
                    {
                        if(index==0)
                        {
                            refreshScene(mdlInstances[index]);
                        }
                        else
                        {
                            addGeomsToScene(mdlInstances[index]);
                        }
                    }
                }
                
                if(target == MJ_WINDOW)
                {
                    // Standard window rendering
                    mjr_render(viewport, &scn, &con);
                    
                    // this is a blocking call due to vsync (Update will be done in sync with monitor refresh rate. Doing faster than that can result in screen tearing effects)
                    glfwSwapBuffers(window);
                    glfwPollEvents();
                }
                else
                {   
                    std::lock_guard<std::mutex> mutLock(camBufferMutex);
                    
                    // Get render flags from owner MujocoModelInstance
                    auto* ownerMi = sceneAssetModel;
                    bool doRGB   = ownerMi->renderRGB;
                    bool doDepth = ownerMi->renderDepth;
                    bool doSeg   = ownerMi->renderSeg;
                    bool readOk = true;
                    
                    // Standard RGB and depth rendering (only if needed)
                    if (doRGB || doDepth)
                    {
                        mjr_render(viewport, &scn, &con);
                        if(readback.available())
                        {
                            readOk = readback.enqueue(con, viewport, false);
                        }
                        else
                        {
                            mjr_readPixels(doRGB ? rawRGB : NULL,
                                doDepth ? rawDepth : NULL, viewport, &con);
                        }
                    }
                    
                    // Segmentation rendering (only if needed)
                    if (doSeg)
                    {
                        // Save original flags state
                        int originalFlags[mjNRNDFLAG] = {0};
                        for (int i = 0; i < mjNRNDFLAG; i++) {
                            originalFlags[i] = scn.flags[i];
                        }
                        
                        // Clear all rendering flags
                        for (int i = 0; i < mjNRNDFLAG; i++) {
                            scn.flags[i] = 0;
                        }
                        
                        // Enable only ID colors for segmentation
                        scn.flags[mjRND_IDCOLOR] = 1;
                        scn.flags[mjRND_SEGMENT] = 1;
                        // Render segmentation view
                        mjr_render(viewport, &scn, &con);
                        
                        // Read pixels (rgb buffer only, no depth)
                        if(readback.available())
                        {
                            readOk = readback.enqueue(con, viewport, true) && readOk;
                        }
                        else
                        {
                            mjr_readPixels(rawSegmentation, NULL, viewport, &con);
                        }
                        
                        // Restore original rendering flags
                        for (int i = 0; i < mjNRNDFLAG; i++) {
                            scn.flags[i] = originalFlags[i];
                        }
                    }
                    if(!readOk)
                    {
                        std::cerr << "[MuJoCo rendering] " << readback.error() << std::endl;
                        return -1;
                    }
                    if(!readback.available())
                    {
                        packCameraImages();
                    }
                }
                
                if(target == MJ_WINDOW)
                {
                    glfwMakeContextCurrent(NULL);
                }
            }
        }
        return 0;
    }
    else
    {
        return -1;
    }
}

int MujocoGUI::finishCameraImages()
{
    if(exited)
    {
        return -1;
    }
    if(!readback.available())
    {
        return 0;
    }
    std::lock_guard<std::recursive_mutex> glLock(glfwMutex);
    std::lock_guard<std::mutex> bufferLock(camBufferMutex);
    if(glfwGetCurrentContext() != window)
    {
        glfwMakeContextCurrent(window);
    }
    if(readback.available())
    {
        readback.flush();
        if(!readback.mapAll())
        {
            std::cerr << "[MuJoCo rendering] " << readback.error() << std::endl;
            return -1;
        }
    }
    packCameraImages();
    if(readback.available() && !readback.unmapAll())
    {
        std::cerr << "[MuJoCo rendering] " << readback.error() << std::endl;
        return -1;
    }
    return 0;
}

void MujocoGUI::packCameraImages()
{
    const mjModel* model = sceneAssetModel->get_m();
    const double zNear = model->vis.map.znear * model->stat.extent;
    const double zFar = model->vis.map.zfar * model->stat.extent;
    const double ratio = 1.0 - zNear / zFar;
    const bool orthographic = model->cam_projection[camId] == mjPROJ_ORTHOGRAPHIC;
    const size_t width = viewport.width;
    const size_t height = viewport.height;
    const size_t pixels = width * height;
    const bool rgbOn = sceneAssetModel->renderRGB;
    const bool depthOn = sceneAssetModel->renderDepth;
    const bool segOn = sceneAssetModel->renderSeg;
    const bool pbo = readback.available();
    const unsigned char* rgbSource = pbo ? readback.rgb() : rawRGB;
    const unsigned char* segSource = pbo ? readback.segmentation() : rawSegmentation;
    const float* depthSource = pbo ? readback.depth() : rawDepth;
    const size_t stride = pbo ? 4 : 3;
    const size_t redChannel = pbo ? 2 : 0;
    const size_t blueChannel = pbo ? 0 : 2;
    unsigned char* green = rgb + pixels;
    unsigned char* blue = rgb + 2*pixels;
    unsigned char* segGreen = segmentation + pixels;
    unsigned char* segBlue = segmentation + 2*pixels;
    // Keep both the row-major source and column-major destination cache-local.
    constexpr size_t tile = 32;
    for(size_t row = 0; row < height; row += tile)
    {
        for(size_t column = 0; column < width; column += tile)
        {
            const size_t lastRow = std::min(row + tile, height);
            const size_t lastColumn = std::min(column + tile, width);
            for(size_t y = row; y < lastRow; ++y)
            {
                size_t source = y * width + column;
                size_t destination = column * height + height - 1 - y;
                for(size_t x = column; x < lastColumn; ++x, ++source, destination += height)
                {
                    if(depthOn)
                    {
                        const double value = pbo ?
                            static_cast<float>(1.0 - depthSource[source]) : depthSource[source];
                        depth[destination] = static_cast<float>(orthographic ?
                            zNear + value * (zFar - zNear) : zNear / (1.0 - value * ratio));
                    }
                    if(rgbOn)
                    {
                        rgb[destination] = rgbSource[stride*source+redChannel];
                        green[destination] = rgbSource[stride*source+1];
                        blue[destination] = rgbSource[stride*source+blueChannel];
                    }
                    if(segOn)
                    {
                        segmentation[destination] = segSource[stride*source+redChannel];
                        segGreen[destination] = segSource[stride*source+1];
                        segBlue[destination] = segSource[stride*source+blueChannel];
                    }
                }
            }
        }
    }
}

void MujocoGUI::releaseInThread()
{
    if(exited == false)
    {
        std::lock_guard<std::recursive_mutex> glLock (glfwMutex);
        glfwMakeContextCurrent(window);
        readback.release();
        freeCameraBuffers();
        if(!renderOwner)
        {
            glfwMakeContextCurrent(window);
            mjv_freeScene(&scn);
            mjr_freeContext(&con);
            glfwDestroyWindow(window);
        }
        exited = true;
    }
}

MujocoGUI::~MujocoGUI()
{   
    return;
}

void MujocoGUI::refreshScene(MujocoModelInstance* mi)
{
    // refreshScene clears previous scene and adds mi to the new scene

    // retrieve the screen width and height from active window
    if(target != MJ_OFFSCREEN)
    {
        glfwGetFramebufferSize(window, &viewport.width, &viewport.height);
    }
    mi->dMutex.lock(); // lock before using simulation data
    mjv_updateScene(mi->get_m(), target == MJ_OFFSCREEN ? mi->getRenderData() : mi->get_d(),
        &opt, NULL, &cam, mjCAT_ALL, &scn);
    mi->dMutex.unlock();
}
void MujocoGUI::addGeomsToScene(MujocoModelInstance* mi)
{
    // adds additional dynamic bodies to the same visualization.
    // This should help with visualizing parallel simulations on the same window
    mi->dMutex.lock();
    mjv_addGeoms(mi->get_m(), mi->get_d(), &opt, NULL, mjCAT_DYNAMIC, &scn);
    mi->dMutex.unlock();
}

void MujocoGUI::addMi(shared_ptr<MujocoModelInstance> mdlInstance)
{
    // model instances that are to be rendered.
    // the first instance is rendered with mjCAT_ALL option
    //  the later instances (if any) are rendered with mjCAT_DYNAMIC
    addMi(mdlInstance.get());
}

void MujocoGUI::addMi(MujocoModelInstance* mdlInstance)
{
    modelInstancesLock.lock();
    mdlInstances.push_back(mdlInstance);
    modelInstancesLock.unlock();
}

// INTERFACES ------------------------------------------------
std::size_t sensorInterface::hash()
{
    using std::to_string;
    std::string str;

    str += "count=" + to_string(count);

    str += "\nnames=";
    for(auto& nameItem: names) str += nameItem + ",";

    str += "\ndim=";
    for(auto& dimItem: dim) str += to_string(dimItem) + ",";

    str += "\naddr=";
    for(auto& addrItem: addr) str += to_string(addrItem) + ",";

    std::hash<std::string> hasher;
    return hasher(str);
}

std::size_t controlInterface::hash()
{
    using std::to_string;
    std::string str;

    str += "count=" + to_string(count);

    str += "\nnames=";
    for(auto& nameItem: names) str += nameItem + ",";

    std::hash<std::string> hasher;
    return hasher(str);
}

std::size_t cameraInterface::hash()
{
    using std::to_string;
    std::string str;

    str += to_string(count);
    for(auto& nameItem: names) str += nameItem;
    for(auto& item: size) 
    {
        str += to_string(item.height);
        str += to_string(item.width);
    }
    // The above uniquely determine camera size properties
    // for(auto& item: depthAddr) str += to_string(item);
    // for(auto& item: rgbAddr) str += to_string(item);

    std::hash<std::string> hasher;
    return hasher(str);
}