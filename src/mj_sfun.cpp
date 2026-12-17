// Copyright 2022-2023 The MathWorks, Inc.
#define S_FUNCTION_NAME  mj_sfun
#define S_FUNCTION_LEVEL 2
#include "simstruc.h"

#include "mj.hpp"
#include "mj_runtime_config.hpp"
#include <string>
#include <stdio.h>
#include <thread>
#include <vector>
#include <mutex>
#include <memory>
#include <algorithm>
#include <codecvt>
#include <locale>
#include <cmath>
#include <limits>
#ifdef __linux__
#include <unistd.h>
#include <linux/limits.h>
#include <sys/stat.h>
#endif

// CONSTANT LIMITS
#define FILE_PATH_LIMIT 1000
#define PORT_STRING_LMT 1000
#define ERROR_LMT 100
#define PARAM_STRING_LIMIT 100

/* S-Function parameter indices */
typedef enum {
    XML_PARAM_INDEX = 0,
    RENDERING_INDEX,
    CONTROL_LENGTH_INDEX, 
    SENSOR_LENGTH_INDEX, 
    RGB_LENGTH_INDEX, 
    DEPTH_LENGTH_INDEX,
    VSYNC_INDEX, 
    VISUAL_FPS_INDEX, 
    CAMERA_SAMPLETIME_INDEX,
    BLOCK_SAMPLETIME_INDEX,
    ZOOM_LEVEL_INDEX,
    KEYFRAME_PARAM_INDEX,
    RGB_OUT_OPTION_INDEX,
    DEPTH_OUT_OPTION_INDEX,
    SEG_OUT_OPTION_INDEX,
    CAM_WIDTH_INDEX,
    CAM_HEIGHT_INDEX,
    TIME_OUT_OPTION_INDEX,        // 0/1 - expose simulation time output
    KEY_STATE_OUT_OPTION_INDEX,   // 0/1 - expose keyframe-layout state output
    FULL_STATE_OUT_OPTION_INDEX,  // 0/1 - expose mjSTATE_INTEGRATION state output
    INIT_STATE_IN_OPTION_INDEX,   // 0=none, 1=keyframe layout, 2=mjSTATE_INTEGRATION
    PAUSE_IN_OPTION_INDEX,        // 0/1 - expose pause input
    RESET_IN_OPTION_INDEX,        // 0/1 - expose reset input (rising edge)
    KEY_STATE_LENGTH_INDEX,       // mj_stateSize(KEYFRAME_STATE_SIG)
    FULL_STATE_LENGTH_INDEX,      // mj_stateSize(mjSTATE_INTEGRATION)
    OFFSCREEN_SAMPLES_INDEX,      // -1 uses MJCF, 0 disables offscreen MSAA
    READBACK_MODE_INDEX,          // Auto PBO or Direct mjr_readPixels
    CAMERA_MODE_INDEX,            // Synchronous or one-period Pipelined (MEX)
    PHYSICS_STEPS_INDEX,          // physics updates per control sample (1..1000)
    PARAM_COUNT
} paramIdx;

// Input indices
typedef enum {
    CONTROL_PORT_INDEX = 0,
    INIT_STATE_PORT_INDEX,
    PAUSE_PORT_INDEX,
    RESET_PORT_INDEX,
    INPORT_COUNT
} inportIndex;

// output indices
typedef enum {
    SENSOR_PORT_INDEX = 0,
    RGB_PORT_INDEX,
    DEPTH_PORT_INDEX,
    SEGMENTATION_PORT_INDEX,
    TIME_PORT_INDEX,
    KEY_STATE_PORT_INDEX,
    FULL_STATE_PORT_INDEX,
    OUTPORT_COUNT
} outportIndex;

typedef enum
{
    INIT_STATE_NONE = 0,
    INIT_STATE_KEYFRAME,
    INIT_STATE_FULL
} initStateModeEnum;

typedef enum 
{
    MI_IW_IDX=0,
    MG_IW_IDX,
    KEYFRAME_IW_IDX,     // keyframe index selected by mask (-1 for model defaults)
    INIT_DONE_IW_IDX,    // initial state input has been applied
    RESET_PREV_IW_IDX,   // previous reset input level (rising edge detection)
    INIT_MODE_IW_IDX,    // cached INIT_STATE_IN_OPTION
    PAUSE_ON_IW_IDX,     // cached PAUSE_IN_OPTION
    RESET_ON_IW_IDX,     // cached RESET_IN_OPTION
    KEY_OUT_ON_IW_IDX,   // cached KEY_STATE_OUT_OPTION
    FULL_OUT_ON_IW_IDX,  // cached FULL_STATE_OUT_OPTION
    IWORK_COUNT
}iWorkIndex;

typedef enum
{
    RENDERING_LOCAL=0,
    RENDERING_GLOBAL,
    RENDERING_NONE
}renderingTypeEnum;

using std::vector;
using std::mutex;
using std::shared_ptr;
using std::make_shared;
void renderingThreadFcn();

// Mutexes inside mujocoModelInstance cannot be copied or moved. So address of mi is stored and moved inside vector
class _StaticData
{
    public:
    vector<shared_ptr<MujocoModelInstance>> mi;
    mutex miInitMutex; // used only during initialization

    vector<shared_ptr<MujocoGUI>> mg;
    mutex mgInitMutex;

    guiErrCodes renderingInitErr = NO_ERR;
    mutex renderingInitErrMutex;
    std::string renderingErrorMessage;

    std::thread renderingThread;
    std::atomic<bool> renderingThreadStarted = false;
    std::atomic<bool> signalThreadExit = false;
    std::mutex renderWakeMutex;
    std::condition_variable renderWake;

    // Window management
    bool leftButton = false;
    bool rightButton = false;
    double lastMouseX = 0;
    double lastMouseY = 0;

    public:
    void deleter()
    {
        // clear the blocks memory after each simulation
        mg.clear();
        mi.clear();
        renderingInitErr = NO_ERR;
        renderingErrorMessage.clear();
        renderingThreadStarted = false;
        signalThreadExit = false;

        leftButton = false;
        rightButton = false;
        lastMouseX = 0;
        lastMouseY = 0;
    }
} sd;
std::mutex sdMutex; // use it only when deleting the whole static data

void wakeRenderer()
{
    std::lock_guard<std::mutex> lock(sd.renderWakeMutex);
    sd.renderWake.notify_one();
}

bool cameraRequestPending()
{
    return std::any_of(sd.mi.begin(), sd.mi.end(), [](const auto& mi) {
        return mi->shouldCameraRenderNow.load();
    });
}

bool rendererRequired()
{
    return !sd.mg.empty() || std::any_of(sd.mi.begin(), sd.mi.end(), [](const auto& mi) {
        return !mi->offscreenCam.empty();
    });
}

std::atomic<unsigned long> activeSimulinkBlocksCount{0};

template<typename Function>
static void runSimulinkWithMuJoCoGuard(SimStruct* S, const char* phase, Function&& function)
{
    installMuJoCoErrorHandler();
    try
    {
        function();
    }
    catch(const MuJoCoFatalError& error)
    {
        static thread_local std::string message;
        message = "MuJoCo fatal error in " + std::string(phase) + ": " + error.what();
        ssSetLocalErrorStatus(S, message.c_str());
    }
}

static void setRenderingError(guiErrCodes code, const std::string& message)
{
    std::lock_guard<std::mutex> lock(sd.renderingInitErrMutex);
    sd.renderingInitErr = code;
    sd.renderingErrorMessage = message;
}

/* mi and mg data within are protected already by mutexes
    But the vector as a whole is not protected.
    Make sure mi and mg vector are protected during the phase they can change (init)
*/

// END OF STATIC/GLOBAL Variables---------------------------


// WINDOW CALLBACK MANAGEMENT ---------------------------
// Based on MuJoCo's sample code basic.cc

// Mouse callbacks
int getActiveWindowIndex(GLFWwindow* window)
{
    int activeGuiIndex = 0;
    for(int i=0; i<sd.mg.size(); i++)
    {
        if(sd.mg[i]->window == window)
        {
            activeGuiIndex = i;
            break;
        }
    }
    return activeGuiIndex;
}

static void mouseMoveCallback(GLFWwindow* window, double x, double y)
{
    int activeGuiIndex = getActiveWindowIndex(window);
    // If mouse just moves, do not do anything
    if(!sd.leftButton && !sd.rightButton)
    {
        return;
    }

    double dx = x - sd.lastMouseX;
    double dy = y - sd.lastMouseY;
    sd.lastMouseX = x;
    sd.lastMouseY = y;

    bool shiftKeyStatus = (glfwGetKey(window, GLFW_KEY_LEFT_SHIFT)==GLFW_PRESS || glfwGetKey(window, GLFW_KEY_RIGHT_SHIFT)==GLFW_PRESS);

    int width, height;
    glfwGetWindowSize(window, &width, &height);

    mjtMouse action;
    if(sd.rightButton)
    {
        action = shiftKeyStatus ? mjMOUSE_MOVE_H : mjMOUSE_MOVE_V;
    }
    else if(sd.leftButton)
    {
        action = shiftKeyStatus ? mjMOUSE_ROTATE_H : mjMOUSE_ROTATE_V;
    }
    else
    {
        action = mjMOUSE_ZOOM;
    }

    auto &gui = sd.mg[activeGuiIndex];
    mjv_moveCamera(gui->sceneAssetModel->get_m(), action, dx/height, dy/height, &gui->cam);
}

static void mouseButtonCallback(GLFWwindow* window, int button, int action, int mods)
{
    sd.leftButton = (glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_LEFT)==GLFW_PRESS);
    sd.rightButton = (glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_RIGHT)==GLFW_PRESS);
    glfwGetCursorPos(window, &sd.lastMouseX, &sd.lastMouseY);

    // Nothing else to be done for mouse clicks
}

static void scrollCallback(GLFWwindow *window, double xoffset, double yoffset)
{
    int activeGuiIndex = getActiveWindowIndex(window);
    auto &gui = sd.mg[activeGuiIndex];
    mjv_moveCamera(gui->sceneAssetModel->get_m(), mjMOUSE_ZOOM, 0, -0.05*yoffset, &gui->cam);
}

// void glfwCallbackInit()
// {
//     glfwSetCursorPosCallback(window, NULL);
//     glfwSetMouseButtonCallback(window, NULL);
//     glfwSetScrollCallback(window, NULL);
// }

// void window_focus_callback(GLFWwindow* window, int focused)
// {
//     if (focused)
//     {
//         getActiveWindowIndex(window);
//         // The window gained input focus
//         glfwSetCursorPosCallback(window, mouseMoveCallback);
//         glfwSetMouseButtonCallback(window, mouseButtonCallback);
//         glfwSetScrollCallback(window, scrollCallback);
//     }
//     else
//     {
//         // The window lost input focus
//         sd.activeGuiIndex = 0;

//     }
// }

// HELPERS -----------------------------------------------------
std::string getUtf8Param(SimStruct *S, int index)
{
    const mxArray *param = ssGetSFcnParam(S, index);
#ifdef MATLAB_MEX_FILE
    char *text = mxArrayToUTF8String(param);
    if(!text)
    {
        ssSetLocalErrorStatus(S, "Unable to convert MuJoCo string parameter to UTF-8.");
        return {};
    }
    std::string result(text);
    mxFree(text);
    return result;
#else
    // Generated non-inlined S-functions store character code units as doubles.
    const real_T *data = mxGetPr(param);
    std::u16string text;
    for(size_t i = 0; i < mxGetNumberOfElements(param); ++i)
    {
        text.push_back(static_cast<char16_t>(data[i]));
    }
    try
    {
        return std::wstring_convert<std::codecvt_utf8_utf16<char16_t>, char16_t>{}.to_bytes(text);
    }
    catch(const std::range_error&)
    {
        ssSetLocalErrorStatus(S, "Invalid UTF-16 in MuJoCo string parameter.");
        return {};
    }
#endif
}

std::string getXmlFilePath(SimStruct *S, const std::string& overridePath = {})
{
    std::string filePath = getUtf8Param(S, XML_PARAM_INDEX);
    if(!overridePath.empty())
    {
        filePath = overridePath;
    }

#ifdef __linux__
    struct stat st;
    if (stat(filePath.c_str(), &st) != 0)
    {
        std::string basename = filePath;
        size_t lastSlash = basename.find_last_of("/\\");
        if (lastSlash != std::string::npos)
        {
            basename = basename.substr(lastSlash + 1);
        }

        char exePath[PATH_MAX];
        ssize_t len = readlink("/proc/self/exe", exePath, sizeof(exePath) - 1);
        std::string exeDir;
        if (len > 0)
        {
            exePath[len] = '\0';
            exeDir = std::string(exePath);
            size_t dirSlash = exeDir.find_last_of('/');
            if (dirSlash != std::string::npos)
            {
                exeDir = exeDir.substr(0, dirSlash);
            }

            std::string candidate = exeDir + "/" + basename;
            if (stat(candidate.c_str(), &st) == 0)
            {
                return candidate;
            }

            std::string wsRoot = exeDir + "/../../../..";
            std::string pkgDir = exeDir + "/../..";
            char realPkgDir[PATH_MAX];
            if (realpath(pkgDir.c_str(), realPkgDir))
            {
                std::string pkgDirStr(realPkgDir);
                size_t pkgSlash = pkgDirStr.find_last_of('/');
                if (pkgSlash != std::string::npos)
                {
                    std::string pkgName = pkgDirStr.substr(pkgSlash + 1);
                    candidate = wsRoot + "/src/" + pkgName + "/src/" + basename;
                    if (stat(candidate.c_str(), &st) == 0)
                    {
                        char resolvedPath[PATH_MAX];
                        if (realpath(candidate.c_str(), resolvedPath))
                        {
                            return std::string(resolvedPath);
                        }
                        return candidate;
                    }
                }
            }
        }

        if (stat(basename.c_str(), &st) == 0)
        {
            return basename;
        }

        return basename;
    }
#endif

    return filePath;
}

#ifndef MATLAB_MEX_FILE
static void logGeneratedRuntimeOverride(const char* variable, const std::string& value)
{
    std::fprintf(stdout, "[MuJoCo] %s: %s\n", variable, value.c_str());
    std::fflush(stdout);
}

static std::string joinCameraNames(const std::vector<std::string>& cameras)
{
    std::string result;
    for(const auto& camera : cameras)
    {
        if(!result.empty())
        {
            result += ",";
        }
        result += camera;
    }
    return result;
}

static void applyGeneratedCameraSelection(
    SimStruct* S, const shared_ptr<MujocoModelInstance>& model,
    const GeneratedRuntimeConfig& config)
{
    if(config.cameras.empty() && config.cameraSkip.empty())
    {
        return;
    }

    const mjModel* mujocoModel = model->get_m();
    std::vector<std::string> cameraNames;
    for(int cameraIndex = 0; cameraIndex < mujocoModel->ncam; ++cameraIndex)
    {
        cameraNames.emplace_back(
            mujocoModel->names + mujocoModel->name_camadr[cameraIndex]);
    }

    const auto validate = [&](const std::vector<std::string>& requested) {
        for(const auto& camera : requested)
        {
            if(std::find(cameraNames.begin(), cameraNames.end(), camera) == cameraNames.end())
            {
                static thread_local std::string message;
                message = "Generated camera override names an unknown MuJoCo camera: " + camera;
                ssSetLocalErrorStatus(S, message.c_str());
                return false;
            }
        }
        return true;
    };
    if(!validate(config.cameras) || !validate(config.cameraSkip))
    {
        return;
    }

    model->cameraRenderEnabled.resize(cameraNames.size(), true);
    for(size_t cameraIndex = 0; cameraIndex < cameraNames.size(); ++cameraIndex)
    {
        model->cameraRenderEnabled[cameraIndex] =
            cameraShouldRender(config, cameraNames[cameraIndex]);
    }

    if(!config.cameras.empty())
    {
        logGeneratedRuntimeOverride(
            "MUJOCO_SIMULINK_CAMERAS", joinCameraNames(config.cameras));
    }
    if(!config.cameraSkip.empty())
    {
        logGeneratedRuntimeOverride(
            "MUJOCO_SIMULINK_CAMERA_SKIP", joinCameraNames(config.cameraSkip));
    }
}
#endif

int getIntParam(SimStruct *S, int index)
{
    const mxArray *mexPtr = ssGetSFcnParam(S, index);
    double param = mxGetScalar(mexPtr);
    return static_cast<int>(param);
}

// Optional ports are always present on the S-Function. Disabled ports have width 1 and are
// terminated/grounded by the mask; enabled ports have their exact width (no dummy element).
int optionalPortWidth(SimStruct *S, int optionIndex, int lengthIndex)
{
    if (getIntParam(S, optionIndex) == 0) return 1;
    int len = getIntParam(S, lengthIndex);
    return len > 0 ? len : 1;
}

int initStatePortWidth(SimStruct *S)
{
    switch (getIntParam(S, INIT_STATE_IN_OPTION_INDEX))
    {
        case INIT_STATE_KEYFRAME: return std::max(1, getIntParam(S, KEY_STATE_LENGTH_INDEX));
        case INIT_STATE_FULL: return std::max(1, getIntParam(S, FULL_STATE_LENGTH_INDEX));
        default: return 1;
    }
}


// MODEL INIT ---------------------------------------------------------
static void mdlInitializeSizes(SimStruct *S)
{
    // ssPrintf("mdlInitializeSizes entered\n");

    //BASIC PARAMETERS --------------------------------------------------------------------------------
    // parameter sizes
    ssSetNumSFcnParams(S, (int)PARAM_COUNT);

    if (ssGetNumSFcnParams(S) != ssGetSFcnParamsCount(S)) {
        if (ssGetErrorStatus(S) != NULL) {
            return;
        }
        return; /* Parameter mismatch will be reported by Simulink */
    }
    
    // sample times
    ssSetNumSampleTimes(S, 1);
    
    /* specify the sim state compliance to be same as a built-in block */
    ssSetOperatingPointCompliance(S, OPERATING_POINT_COMPLIANCE_UNKNOWN);

    /* Set this S-function as runtime thread-safe for multicore execution */
    ssSetRuntimeThreadSafetyCompliance(S, RUNTIME_THREAD_SAFETY_COMPLIANCE_TRUE );

    // Set all parameter as non-tunable
    for(int index = 0; index<PARAM_COUNT; index++)
    {
        ssSetSFcnParamTunable(S, index,  SS_PRM_NOT_TUNABLE);
    }
    
   
    ssSetOptions(S,
                 SS_OPTION_EXCEPTION_FREE_CODE|
                 SS_OPTION_DISCRETE_VALUED_OUTPUT);
    // TODO - not fully exception free. Audit the code for potential exceptions

    ssSupportsMultipleExecInstances(S, true); // support for-each subsystem

    // Operating point compliance is required for enabling fast restart. 
    // But no idea what it means or how to check for it.
    // TODO - support fast restart
    // ssSetOperatingPointCompliance(S, DISALLOW_OPERATING_POINT);

    if (!ssSetNumInputPorts(S, INPORT_COUNT)) return;
    ssSetInputPortWidth(S, CONTROL_PORT_INDEX, getIntParam(S, CONTROL_LENGTH_INDEX) + 1);
    // Last element is a dummy. In case we have a empty count, we will still show a dummy port in S function and handle the nuances in ML/SL layer

    ssSetInputPortDirectFeedThrough(S, CONTROL_PORT_INDEX, 0); // input does not affect the output in the same time step
    ssSetInputPortComplexSignal(S, CONTROL_PORT_INDEX, COMPLEX_NO);
    ssSetInputPortDataType(S, CONTROL_PORT_INDEX, SS_DOUBLE);

    // Initial state input is applied at the first output and on every reset, so it must feed through
    bool initStateOn = getIntParam(S, INIT_STATE_IN_OPTION_INDEX) != INIT_STATE_NONE;
    bool resetOn = getIntParam(S, RESET_IN_OPTION_INDEX) != 0;
    ssSetInputPortWidth(S, INIT_STATE_PORT_INDEX, initStatePortWidth(S));
    ssSetInputPortDirectFeedThrough(S, INIT_STATE_PORT_INDEX, initStateOn ? 1 : 0);
    ssSetInputPortWidth(S, PAUSE_PORT_INDEX, 1);
    ssSetInputPortDirectFeedThrough(S, PAUSE_PORT_INDEX, 0);
    ssSetInputPortWidth(S, RESET_PORT_INDEX, 1);
    ssSetInputPortDirectFeedThrough(S, RESET_PORT_INDEX, resetOn ? 1 : 0);
    for (int port = INIT_STATE_PORT_INDEX; port < INPORT_COUNT; port++)
    {
        ssSetInputPortComplexSignal(S, port, COMPLEX_NO);
        ssSetInputPortDataType(S, port, SS_DOUBLE);
        ssSetInputPortRequiredContiguous(S, port, 0);
    }

    // sensor output
    if (!ssSetNumOutputPorts(S, OUTPORT_COUNT)) return;

    ssSetOutputPortWidth(S, SENSOR_PORT_INDEX, getIntParam(S, SENSOR_LENGTH_INDEX) + 1);
    // last index is a dummy. In case sensor count is 0, it will still let us keep sensor as dummy port.
    ssSetOutputPortDataType(S, SENSOR_PORT_INDEX, SS_DOUBLE);

    // camera output
    ssSetOutputPortWidth(S, RGB_PORT_INDEX, getIntParam(S, RGB_LENGTH_INDEX) + 1);
    ssSetOutputPortWidth(S, DEPTH_PORT_INDEX, getIntParam(S, DEPTH_LENGTH_INDEX) + 1);
    ssSetOutputPortWidth(S, SEGMENTATION_PORT_INDEX, getIntParam(S, RGB_LENGTH_INDEX) + 1); // Use the same size as RGB since segmentation is an RGB image
    ssSetOutputPortDataType(S, RGB_PORT_INDEX, SS_UINT8);
    ssSetOutputPortDataType(S, DEPTH_PORT_INDEX, SS_SINGLE);
    ssSetOutputPortDataType(S, SEGMENTATION_PORT_INDEX, SS_UINT8);

    // simulation control/state outputs
    ssSetOutputPortWidth(S, TIME_PORT_INDEX, 1);
    ssSetOutputPortWidth(S, KEY_STATE_PORT_INDEX, optionalPortWidth(S, KEY_STATE_OUT_OPTION_INDEX, KEY_STATE_LENGTH_INDEX));
    ssSetOutputPortWidth(S, FULL_STATE_PORT_INDEX, optionalPortWidth(S, FULL_STATE_OUT_OPTION_INDEX, FULL_STATE_LENGTH_INDEX));
    ssSetOutputPortDataType(S, TIME_PORT_INDEX, SS_DOUBLE);
    ssSetOutputPortDataType(S, KEY_STATE_PORT_INDEX, SS_DOUBLE);
    ssSetOutputPortDataType(S, FULL_STATE_PORT_INDEX, SS_DOUBLE);

    // INITIALIZE WORK VECTORS
    ssSetNumIWork(S, (int)IWORK_COUNT);
}

static void mdlInitializeSampleTimes(SimStruct *S)
{
    const mxArray *mexPtr = ssGetSFcnParam(S, BLOCK_SAMPLETIME_INDEX);
    double sampleTime = mxGetScalar(mexPtr);

    ssSetSampleTime(S, 0, sampleTime);
    ssSetOffsetTime(S, 0, 0.0);
    ssSetModelReferenceSampleTimeDefaultInheritance(S);
}

// MODEL START - RESOURCE ALLOCATION ----------------------------------------------
#define MDL_START
static void mdlStartImpl(SimStruct *S)
{
    activeSimulinkBlocksCount++; // used to track and free resources later

    // RESOURCE ALLOCATION...
    GeneratedRuntimeConfig runtimeConfig;
#ifndef MATLAB_MEX_FILE
    runtimeConfig = readGeneratedRuntimeConfig();
#endif
    std::string file = getXmlFilePath(S, runtimeConfig.xmlFile);
    if(ssGetLocalErrorStatus(S))
    {
        return;
    }
#ifndef MATLAB_MEX_FILE
    if(!runtimeConfig.xmlFile.empty())
    {
        logGeneratedRuntimeOverride("MUJOCO_SIMULINK_XML", file);
    }
#endif
    const mxArray* samplesParam = ssGetSFcnParam(S, OFFSCREEN_SAMPLES_INDEX);
    const double samples = mxIsNumeric(samplesParam) && !mxIsComplex(samplesParam) ?
        mxGetScalar(samplesParam) : std::numeric_limits<double>::quiet_NaN();
    if(mxGetNumberOfElements(samplesParam) != 1 || !std::isfinite(samples) ||
        samples < -1 || samples > std::numeric_limits<int>::max() || std::floor(samples) != samples)
    {
        ssSetLocalErrorStatus(S, "Offscreen MSAA samples must be an integer >= -1 (-1 uses the MJCF default).");
        return;
    }
    const std::string readbackMode = getUtf8Param(S, READBACK_MODE_INDEX);
    if(readbackMode != "Auto" && readbackMode != "Direct")
    {
        ssSetLocalErrorStatus(S, "Pixel readback mode must be Auto or Direct.");
        return;
    }
    const std::string cameraMode = getUtf8Param(S, CAMERA_MODE_INDEX);
    if(cameraMode != "Synchronous" && cameraMode != "Pipelined")
    {
        ssSetLocalErrorStatus(S, "Camera scheduling must be Synchronous or Pipelined.");
        return;
    }
    const mxArray* stepsParam = ssGetSFcnParam(S, PHYSICS_STEPS_INDEX);
    const double steps = mxIsNumeric(stepsParam) && !mxIsComplex(stepsParam) ?
        mxGetScalar(stepsParam) : std::numeric_limits<double>::quiet_NaN();
    if(mxGetNumberOfElements(stepsParam) != 1 || !std::isfinite(steps) ||
        steps < 1 || steps > 1000 || std::floor(steps) != steps)
    {
        ssSetLocalErrorStatus(S, "Physics steps per sample must be an integer from 1 to 1000.");
        return;
    }
    /* 
        create a unique pointer to instance and assign to mi.
        Had to be done since the instance cannot be movied/copied to another address due to mutex.
        No problems expected as memory is still the same and only the address is put in mi.
        No performance impact expected due to using vector this way (during allocation).
    */
    sd.miInitMutex.lock();
        // expand mi instances
        sd.mi.push_back(make_shared<MujocoModelInstance>());
        int miIndex = sd.mi.size()-1;
        // mi will not be reduced or reordered, so mutex can be unlocked.
    sd.miInitMutex.unlock(); 
    sd.mi[miIndex]->offscreenSamples = static_cast<int>(samples);
    sd.mi[miIndex]->usePbo = readbackMode == "Auto";
    sd.mi[miIndex]->physicsStepsPerSample = static_cast<int>(steps);
#ifdef MATLAB_MEX_FILE
    sd.mi[miIndex]->pipelinedRender = cameraMode == "Pipelined";
#else
    if(cameraMode == "Pipelined")
    {
        ssWarning(S, "Pipelined camera scheduling is for MATLAB simulation; generated code retains asynchronous rendering.");
    }
#endif

    // Decide camera path upfront. On headless targets (Pi/remote ROS2),
    // disabling all image outputs should avoid any offscreen GL init work.
    bool renderRGB = true;
    bool renderDepth = true;
    bool renderSeg = true;
    if (ssGetSFcnParamsCount(S) > SEG_OUT_OPTION_INDEX)
    {
        const mxArray *rgbOptMx = ssGetSFcnParam(S, RGB_OUT_OPTION_INDEX);
        const mxArray *depthOptMx = ssGetSFcnParam(S, DEPTH_OUT_OPTION_INDEX);
        const mxArray *segOptMx = ssGetSFcnParam(S, SEG_OUT_OPTION_INDEX);

        renderRGB = (mxGetScalar(rgbOptMx) != 0);
        renderDepth = (mxGetScalar(depthOptMx) != 0);
        renderSeg = (mxGetScalar(segOptMx) != 0);
    }
    bool shouldInitCam = (renderRGB || renderDepth || renderSeg);
#ifndef MATLAB_MEX_FILE
    if(runtimeConfig.rendering == GeneratedRenderingOverride::NONE)
    {
        renderRGB = false;
        renderDepth = false;
        renderSeg = false;
        shouldInitCam = false;
        logGeneratedRuntimeOverride("MUJOCO_SIMULINK_RENDERING", "none");
    }
    else if(runtimeConfig.rendering == GeneratedRenderingOverride::OFFSCREEN)
    {
        logGeneratedRuntimeOverride("MUJOCO_SIMULINK_RENDERING", "offscreen");
    }
#endif
    
    // MODEL INIT
        if(sd.mi[miIndex]->initMdl(file, shouldInitCam, false) != 0)
    {
         static std::string initErr;
         initErr = "Unable to load MuJoCo model: " + file + "\n" + sd.mi[miIndex]->lastError;
         ssSetLocalErrorStatus(S, initErr.c_str());
       return;
    }
#ifndef MATLAB_MEX_FILE
    applyGeneratedCameraSelection(S, sd.mi[miIndex], runtimeConfig);
    if(ssGetLocalErrorStatus(S))
    {
        return;
    }
#endif

    if(!runtimeConfig.xmlFile.empty() &&
        (sd.mi[miIndex]->ci.count != static_cast<unsigned>(getIntParam(S, CONTROL_LENGTH_INDEX)) ||
         sd.mi[miIndex]->si.scalarCount != static_cast<unsigned>(getIntParam(S, SENSOR_LENGTH_INDEX))))
    {
        ssSetLocalErrorStatus(S,
            "MUJOCO_SIMULINK_XML must preserve the generated model's control and sensor interfaces.");
        return;
    }

    // MODEL DATA INIT
    if(sd.mi[miIndex]->initData() != 0)
    {
       ssSetLocalErrorStatus(S,"Unable to initialize model instance data in mdlStart");
       return;
    }

    // STATE PORT SIZE VALIDATION (mask computes sizes from the XML; guard against stale masks)
    {
        auto &miTemp = sd.mi[miIndex];
        bool keyUsed = getIntParam(S, KEY_STATE_OUT_OPTION_INDEX) != 0 ||
                       getIntParam(S, INIT_STATE_IN_OPTION_INDEX) == INIT_STATE_KEYFRAME;
        bool fullUsed = getIntParam(S, FULL_STATE_OUT_OPTION_INDEX) != 0 ||
                        getIntParam(S, INIT_STATE_IN_OPTION_INDEX) == INIT_STATE_FULL;
        if ((keyUsed && getIntParam(S, KEY_STATE_LENGTH_INDEX) != miTemp->stateSize(MujocoModelInstance::KEYFRAME_STATE_SIG)) ||
            (fullUsed && getIntParam(S, FULL_STATE_LENGTH_INDEX) != miTemp->stateSize(MujocoModelInstance::FULL_STATE_SIG)))
        {
            ssSetLocalErrorStatus(S, "MuJoCo state length does not match the model. Update the block mask (Ctrl+D) after changing the XML.");
            return;
        }
    }
    
    // KEYFRAME INITIALIZATION
    int keyframeIndex = -1;
    if (ssGetSFcnParamsCount(S) > KEYFRAME_PARAM_INDEX)
    {
        std::string keyframeName = getUtf8Param(S, KEYFRAME_PARAM_INDEX);
        if(ssGetLocalErrorStatus(S))
        {
            return;
        }
        keyframeIndex = sd.mi[miIndex]->findKeyframe(keyframeName);
    }
    // Reset also runs mj_forward, so the t = 0 sensor, state and camera
    // outputs describe the initial state even without a keyframe.
    sd.mi[miIndex]->reset(keyframeIndex);
    ssSetIWorkValue(S, KEYFRAME_IW_IDX, keyframeIndex);
    ssSetIWorkValue(S, INIT_DONE_IW_IDX, 0);
    ssSetIWorkValue(S, RESET_PREV_IW_IDX, 0);
    ssSetIWorkValue(S, INIT_MODE_IW_IDX, getIntParam(S, INIT_STATE_IN_OPTION_INDEX));
    ssSetIWorkValue(S, PAUSE_ON_IW_IDX, getIntParam(S, PAUSE_IN_OPTION_INDEX) != 0);
    ssSetIWorkValue(S, RESET_ON_IW_IDX, getIntParam(S, RESET_IN_OPTION_INDEX) != 0);
    ssSetIWorkValue(S, KEY_OUT_ON_IW_IDX, getIntParam(S, KEY_STATE_OUT_OPTION_INDEX) != 0);
    ssSetIWorkValue(S, FULL_OUT_ON_IW_IDX, getIntParam(S, FULL_STATE_OUT_OPTION_INDEX) != 0);
    {
        // INIT CAMERA RENDER INTERVAL
        const mxArray *paramMx = ssGetSFcnParam(S, CAMERA_SAMPLETIME_INDEX);
        double cameraSampleTime = mxGetScalar(paramMx);
        sd.mi[miIndex]->cameraRenderInterval = cameraSampleTime;
    }

    // CONDITIONAL RENDERING FLAGS (from mask parameters)
    sd.mi[miIndex]->renderRGB = renderRGB;
    sd.mi[miIndex]->renderDepth = renderDepth;
    sd.mi[miIndex]->renderSeg = renderSeg;

    // PER-CAMERA RESOLUTION (from mask parameters)
    // CAM_WIDTH and CAM_HEIGHT can be scalar (apply to all cameras) or vector (per-camera)
    // Values <= 0 mean use MJCF default offwidth/offheight
    if (ssGetSFcnParamsCount(S) > CAM_HEIGHT_INDEX)
    {
        const mxArray *camWidthMx = ssGetSFcnParam(S, CAM_WIDTH_INDEX);
        const mxArray *camHeightMx = ssGetSFcnParam(S, CAM_HEIGHT_INDEX);
        
        size_t numWidths = mxGetNumberOfElements(camWidthMx);
        size_t numHeights = mxGetNumberOfElements(camHeightMx);
        const double *widthPtr = mxGetPr(camWidthMx);
        const double *heightPtr = mxGetPr(camHeightMx);
        
        int numCams = static_cast<int>(sd.mi[miIndex]->offscreenCam.size());
        
        for (int camIndex = 0; camIndex < numCams; camIndex++)
        {
            int desiredW = 0;  // 0 means use MJCF default
            int desiredH = 0;
            
            // Width: scalar (apply to all) or vector (per-camera)
            if (numWidths == 1)
            {
                desiredW = static_cast<int>(widthPtr[0]);
            }
            else if (static_cast<size_t>(camIndex) < numWidths)
            {
                desiredW = static_cast<int>(widthPtr[camIndex]);
            }
            
            // Height: scalar (apply to all) or vector (per-camera)
            if (numHeights == 1)
            {
                desiredH = static_cast<int>(heightPtr[0]);
            }
            else if (static_cast<size_t>(camIndex) < numHeights)
            {
                desiredH = static_cast<int>(heightPtr[camIndex]);
            }
            
            // Only set if > 0 (values <= 0 mean use MJCF default)
            if (desiredW > 0) sd.mi[miIndex]->offscreenCam[camIndex]->desiredWidth = desiredW;
            if (desiredH > 0) sd.mi[miIndex]->offscreenCam[camIndex]->desiredHeight = desiredH;
        }
    }

    ssSetIWorkValue(S, MI_IW_IDX, miIndex);

    // VISUALIZATION SETUP
    const mxArray *renderingTypeMx = ssGetSFcnParam(S, RENDERING_INDEX);
    char renderingTypeStr[PARAM_STRING_LIMIT];
    mxGetString(renderingTypeMx, renderingTypeStr, PARAM_STRING_LIMIT-1);

    renderingTypeEnum renderingType;

    if(strcmp(renderingTypeStr, "Local") == 0) renderingType = RENDERING_LOCAL;
    else if(strcmp(renderingTypeStr, "Global") == 0) renderingType = RENDERING_GLOBAL;
    else renderingType = RENDERING_NONE;
#ifndef MATLAB_MEX_FILE
    if(runtimeConfig.rendering != GeneratedRenderingOverride::UNCHANGED)
    {
        renderingType = RENDERING_NONE;
    }
#endif

    sd.mgInitMutex.lock();
    if(renderingType == RENDERING_LOCAL || renderingType == RENDERING_GLOBAL)
    {
        int mgIndex = 0;
        if(sd.mg.size() == 0 || renderingType == RENDERING_LOCAL)
        {
            sd.mg.push_back(make_shared<MujocoGUI>());
            mgIndex = sd.mg.size()-1;

            guiErrCodes guiStatus = sd.mg[mgIndex]->init(sd.mi[miIndex], MJ_WINDOW);

            {
                // SETUP VSYNC
                const mxArray *paramMx = ssGetSFcnParam(S, VSYNC_INDEX);
                double vsync = mxGetScalar(paramMx);
                sd.mg[mgIndex]->isVsyncOn = (static_cast<int>(vsync) == 1) ? true : false;
            }

            {
                // SETUP ZOOM LEVEL
                const mxArray *paramMx = ssGetSFcnParam(S, ZOOM_LEVEL_INDEX);
                double zoomLevel = mxGetScalar(paramMx);
                sd.mg[mgIndex]->zoomLevel = zoomLevel;
            }

            {
                // SETUP FPS
                const mxArray *paramMx = ssGetSFcnParam(S, VISUAL_FPS_INDEX);
                double fps = mxGetScalar(paramMx);
                std::chrono::milliseconds renderInterval{static_cast<int>(1000.0/fps)};
                sd.mg[mgIndex]->renderInterval = renderInterval;
            }

            if(guiStatus != NO_ERR)
            {
                static std::string err = "Unable to initialize GUI in mdlStart. Error code=" + std::to_string(guiStatus);
                ssSetLocalErrorStatus(S, err.c_str()); // do not pass char array that may go out of its lifetime
                return;
            }
            sd.mg[mgIndex]->addMi(sd.mi[miIndex]); // add to the list 
        }
        else
        {
            sd.mg[mgIndex]->addMi(sd.mi[miIndex]); // add to the list 
        }
        ssSetIWorkValue(S, MG_IW_IDX, mgIndex);
    }
    else
    {
        // do nothing. no rendering to be done
        ssSetIWorkValue(S, MG_IW_IDX, -1);
    }
    sd.mgInitMutex.unlock();

}

static void mdlStart(SimStruct *S)
{
    runSimulinkWithMuJoCoGuard(S, "mdlStart", [&] {
        mdlStartImpl(S);
    });
}

#define MDL_UPDATE
static void mdlUpdateImpl(SimStruct *S, int_T tid)
{
    int miIndex = ssGetIWorkValue(S, MI_IW_IDX);
    if (miIndex < 0 || miIndex >= (int)sd.mi.size() || !sd.mi[miIndex] ||
        !sd.mi[miIndex]->get_m() || !sd.mi[miIndex]->get_d())
    {
        ssSetLocalErrorStatus(S, "MuJoCo model not initialized. Check XML file path.");
        return;
    }

    // progress simulation by 1 time step in discrete time
    vector<double> uVec;
    int_T nInputs = ssGetInputPortWidth(S, CONTROL_PORT_INDEX) - 1; // last index is a dummy
    InputRealPtrsType uPtrs = ssGetInputPortRealSignalPtrs(S, CONTROL_PORT_INDEX);
    for (int i = 0; i < nInputs; i++) 
    {
        uVec.push_back((double) *uPtrs[i]);
    }

    auto &miTemp = sd.mi[miIndex]; 

    // Paused: hold the state (time does not advance)
    if (ssGetIWorkValue(S, PAUSE_ON_IW_IDX))
    {
        InputRealPtrsType pausePtr = ssGetInputPortRealSignalPtrs(S, PAUSE_PORT_INDEX);
        if (*pausePtr[0] != 0.0)
        {
            return;
        }
    }

    // Step the simulation by one discrete time step. Outputs (sensors and camera) get reflected in the next step
    miTemp->step(uVec);
}

static void mdlUpdate(SimStruct *S, int_T tid)
{
    runSimulinkWithMuJoCoGuard(S, "mdlUpdate", [&] {
        mdlUpdateImpl(S, tid);
    });
}

void renderingThreadFcnImpl()
{
    // should run only after all initialization is done for mg.
    
    // Do opengl or glfw calls only in this thread. Or its gonna crash/error out. 

    // TODO - 
    // Ideally glfw calls is to be made from main thread. In case of linux and windows, 
    //  even using a single thread other than main should work. 
    // But in mac I expect this workflow to break (normal simulation)

    // I am not sure about the thread MATLAB uses to execute this s function

    // MODEL CAMERA INIT
    for(int miIndex=0; miIndex<sd.mi.size(); miIndex++)
    {
        auto &miTemp = sd.mi[miIndex];
        std::lock_guard<std::mutex> mutLock(miTemp->camiMutex);
        
        cameraInterface &camiTemp = miTemp->cami;
        // Note: Set count AFTER populating size vector to avoid race condition
        // where getCameraRGB sees count > 0 but size vector is empty
        unsigned int camCount = miTemp->offscreenCam.size();
        // names are not needed here in s function.

        unsigned long rgbAddr = 0;
        unsigned long depthAddr = 0;
        unsigned long segAddr = 0;
        
        for(int camIndex = 0; camIndex<camCount; camIndex++)
        {
            offscreenSize offSize = {0, 0};
            MujocoGUI* shared = camIndex == 0 ? nullptr : miTemp->offscreenCam[0].get();
            auto guiStatus = miTemp->offscreenCam[camIndex]->initInThread(&offSize, false, shared);
            if(guiStatus != NO_ERR)
            {
                std::lock_guard<std::mutex> renderingInitErrLock(sd.renderingInitErrMutex);
                sd.renderingInitErr = guiStatus;
                // STOP SIMULATION HERE ITSELF!
                // lets not stop simulation due to a rendering issue. 
                // throw a warning at the end of simulation
                // TODO - Donot know how to stop simulation here. (that works in both codegen and normal mode)
            }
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
        // Set count LAST to avoid race condition with getCameraRGB/Depth/Segmentation
        camiTemp.count = camCount;
    }

    // INIT GUI windows
    for(int index = 0; index<sd.mg.size(); index++)
    {
        auto guiStatus = sd.mg[index]->initInThread();
        if(guiStatus != NO_ERR)
        {
            std::lock_guard<std::mutex> renderingInitErrLock(sd.renderingInitErrMutex);
            sd.renderingInitErr = guiStatus;
            // lets not stop simulation due to a rendering issue. 
            // throw a warning at the end of simulation         
            continue;
        }
        glfwSetCursorPosCallback(sd.mg[index]->window, mouseMoveCallback);
        glfwSetMouseButtonCallback(sd.mg[index]->window, mouseButtonCallback);
        glfwSetScrollCallback(sd.mg[index]->window, scrollCallback);
    }
    

    // Visualization window and offscreen buffer rendering loop
    while(1)
    {
        bool didRenderWork = false;

        // Offscreen buffers
        for(int miIndex=0; miIndex<sd.mi.size(); miIndex++)
        {   
            auto &miTemp = sd.mi[miIndex];

            if(miTemp->shouldCameraRenderNow == true)
            {
                std::lock_guard<std::mutex> frameLock(miTemp->cameraFrameMutex);
                // if rendering is already done and not consumed, dont do again
                bool rendered = true;
                for(int camIndex=0; camIndex<miTemp->offscreenCam.size(); camIndex++)
                {
                    if(camIndex < static_cast<int>(miTemp->cameraRenderEnabled.size()) &&
                        !miTemp->cameraRenderEnabled[camIndex])
                    {
                        continue;
                    }
                    auto status = miTemp->offscreenCam[camIndex]->loopInThread();
                    rendered = rendered && (status == 0);
                }
                if(rendered)
                {
                    for(size_t camIndex = 0; camIndex < miTemp->offscreenCam.size(); ++camIndex)
                    {
                        if(camIndex < miTemp->cameraRenderEnabled.size() &&
                            !miTemp->cameraRenderEnabled[camIndex])
                        {
                            continue;
                        }
                        rendered =
                            (miTemp->offscreenCam[camIndex]->finishCameraImages() == 0) &&
                            rendered;
                    }
                }
                if(rendered)
                {
                    if(!miTemp->pipelinedRender)
                    {
                        miTemp->lastRenderTime = miTemp->getTime();
                    }
                    miTemp->isCameraDataNew = true;
                }
                else
                {
                    miTemp->isCameraDataNew = false;
                    std::lock_guard<std::mutex> errorLock(sd.renderingInitErrMutex);
                    sd.renderingInitErr = PIXEL_READBACK_FAILED;
                }
                miTemp->shouldCameraRenderNow = false;
                miTemp->cameraSync.release();
                didRenderWork = true;
                
            }
        }
        if(sd.signalThreadExit)
        {
            break;
        }

        // A GUI swap may wait for vsync; service queued camera work first.
        for(int index=0; index<sd.mg.size(); index++)
        {
            if(cameraRequestPending())
            {
                std::lock_guard<std::recursive_mutex> glLock(glfwMutex);
                glfwPollEvents();
                break;
            }
            auto duration = std::chrono::steady_clock::now() - sd.mg[index]->lastRenderClockTime;
            if(duration > sd.mg[index]->renderInterval)
            {
                if(sd.mg[index]->loopInThread() == 0)
                {
                    sd.mg[index]->lastRenderClockTime = std::chrono::steady_clock::now();
                    didRenderWork = true;
                }
            }
        }
        // If there is nothing to render, donot keep spinning while loop
        if(sd.signalThreadExit == true) break;
        if(!didRenderWork)
        {
            auto deadline = std::chrono::steady_clock::time_point::max();
            for(const auto& gui : sd.mg)
            {
                if(!gui->exited)
                {
                    deadline = std::min(deadline,
                        gui->lastRenderClockTime + gui->renderInterval);
                }
            }
            std::unique_lock<std::mutex> lock(sd.renderWakeMutex);
            auto ready = [] { return sd.signalThreadExit.load() || cameraRequestPending(); };
            if(deadline == std::chrono::steady_clock::time_point::max())
            {
                sd.renderWake.wait(lock, ready);
            }
            else
            {
                sd.renderWake.wait_until(lock, deadline, ready);
            }
        }
    }

    // Release visualization resources
    for(int index=0; index<sd.mg.size(); index++)
    {
        sd.mg[index]->releaseInThread();
    }

    // Release offscreen buffers
    for(int miIndex=0; miIndex<sd.mi.size(); miIndex++)
    {
        for(int camIndex = static_cast<int>(sd.mi[miIndex]->offscreenCam.size())-1; camIndex>=0; --camIndex)
        {
            sd.mi[miIndex]->offscreenCam[camIndex]->releaseInThread();
        }
    }
    
    glfwTerminate();
}

void renderingThreadFcn()
{
    installMuJoCoErrorHandler();
    try
    {
        renderingThreadFcnImpl();
    }
    catch(const MuJoCoFatalError& error)
    {
        setRenderingError(MUJOCO_FATAL_ERROR,
            "MuJoCo fatal error in the rendering thread: " + std::string(error.what()));
        sd.signalThreadExit = true;
        for(const auto& model : sd.mi)
        {
            model->shouldCameraRenderNow = false;
            model->cameraSync.release();
        }
        wakeRenderer();
    }
}

static bool rendererHasError(SimStruct* S)
{
    std::lock_guard<std::mutex> lock(sd.renderingInitErrMutex);
    if(sd.renderingInitErr == NO_ERR) return false;
    static thread_local std::string message;
    if(sd.renderingInitErr == MUJOCO_FATAL_ERROR)
    {
        message = sd.renderingErrorMessage;
    }
    else
    {
        message = sd.renderingInitErr == PIXEL_READBACK_FAILED ?
            "MuJoCo pixel readback failed. Select Direct readback and check the renderer diagnostic." :
            "MuJoCo rendering initialization failed. Check OpenGL support and camera settings.";
    }
    ssSetLocalErrorStatus(S, message.c_str());
    return true;
}

static void copyCameraOutputs(SimStruct* S, const shared_ptr<MujocoModelInstance>& mi)
{
#ifdef MATLAB_MEX_FILE
    std::unique_lock<std::mutex> lock(mi->cameraFrameMutex);
#else
    std::unique_lock<std::mutex> lock(mi->cameraFrameMutex, std::try_to_lock);
    if(!lock.owns_lock()) return;
#endif
    if(mi->isCameraDataNew.exchange(false))
    {
        mi->getCameraRGB(static_cast<uint8_t*>(ssGetOutputPortSignal(S, RGB_PORT_INDEX)),
            ssGetOutputPortWidth(S, RGB_PORT_INDEX));
        mi->getCameraDepth(static_cast<float*>(ssGetOutputPortSignal(S, DEPTH_PORT_INDEX)),
            ssGetOutputPortWidth(S, DEPTH_PORT_INDEX));
        mi->getCameraSegmentation(static_cast<uint8_t*>(ssGetOutputPortSignal(S, SEGMENTATION_PORT_INDEX)),
            ssGetOutputPortWidth(S, SEGMENTATION_PORT_INDEX));
    }
}

static void clearDisabledCameraOutputs(SimStruct* S, const shared_ptr<MujocoModelInstance>& mi)
{
    if(!mi->renderRGB)
    {
        std::fill_n(static_cast<uint8_t*>(ssGetOutputPortSignal(S, RGB_PORT_INDEX)),
            ssGetOutputPortWidth(S, RGB_PORT_INDEX), static_cast<uint8_t>(0));
    }
    if(!mi->renderDepth)
    {
        std::fill_n(static_cast<float*>(ssGetOutputPortSignal(S, DEPTH_PORT_INDEX)),
            ssGetOutputPortWidth(S, DEPTH_PORT_INDEX), 0.0f);
    }
    if(!mi->renderSeg)
    {
        std::fill_n(static_cast<uint8_t*>(ssGetOutputPortSignal(S, SEGMENTATION_PORT_INDEX)),
            ssGetOutputPortWidth(S, SEGMENTATION_PORT_INDEX), static_cast<uint8_t>(0));
    }
}

static void mdlOutputsImpl(SimStruct *S, int_T tid)
{
    int miIndex = ssGetIWorkValue(S, MI_IW_IDX);
    if (miIndex < 0 || miIndex >= (int)sd.mi.size() || !sd.mi[miIndex] ||
        !sd.mi[miIndex]->get_m() || !sd.mi[miIndex]->get_d())
    {
        ssSetLocalErrorStatus(S, "MuJoCo model not initialized. Check XML file path.");
        return;
    }

    auto &miTemp = sd.mi[miIndex]; 
    clearDisabledCameraOutputs(S, miTemp);
    [[maybe_unused]] bool restartCameraPipeline = false;

    // INITIAL STATE / RESET (applied before outputs so they reflect the new state in this step)
    {
        int initMode = ssGetIWorkValue(S, INIT_MODE_IW_IDX);
        bool initOn = initMode != INIT_STATE_NONE;
        bool resetEdge = false;
        if (ssGetIWorkValue(S, RESET_ON_IW_IDX))
        {
            InputRealPtrsType resetPtr = ssGetInputPortRealSignalPtrs(S, RESET_PORT_INDEX);
            int resetNow = (*resetPtr[0] != 0.0) ? 1 : 0;
            resetEdge = resetNow && !ssGetIWorkValue(S, RESET_PREV_IW_IDX);
            ssSetIWorkValue(S, RESET_PREV_IW_IDX, resetNow);
        }
        bool firstCall = !ssGetIWorkValue(S, INIT_DONE_IW_IDX);
        restartCameraPipeline = firstCall || resetEdge;
        ssSetIWorkValue(S, INIT_DONE_IW_IDX, 1);
        int keyIndex = ssGetIWorkValue(S, KEYFRAME_IW_IDX);

        if (initOn && (firstCall || resetEdge))
        {
            int width = ssGetInputPortWidth(S, INIT_STATE_PORT_INDEX);
            InputRealPtrsType xPtrs = ssGetInputPortRealSignalPtrs(S, INIT_STATE_PORT_INDEX);
            vector<double> x0(width);
            for (int i = 0; i < width; i++) x0[i] = *xPtrs[i];
            int sig = (initMode == INIT_STATE_FULL) ? MujocoModelInstance::FULL_STATE_SIG : MujocoModelInstance::KEYFRAME_STATE_SIG;
            miTemp->resetToState(x0.data(), sig, keyIndex);
            miTemp->lastRenderTime = miTemp->get_d()->time - miTemp->cameraRenderInterval;
        }
        else if (resetEdge)
        {
            miTemp->reset(keyIndex);
            miTemp->lastRenderTime = miTemp->get_d()->time - miTemp->cameraRenderInterval;
        }
    }

    // Simulation time and state outputs
    {
        real_T *tOut = ssGetOutputPortRealSignal(S, TIME_PORT_INDEX);
        tOut[0] = miTemp->getTime();
        if (ssGetIWorkValue(S, KEY_OUT_ON_IW_IDX))
        {
            miTemp->getState(ssGetOutputPortRealSignal(S, KEY_STATE_PORT_INDEX), MujocoModelInstance::KEYFRAME_STATE_SIG);
        }
        else
        {
            ssGetOutputPortRealSignal(S, KEY_STATE_PORT_INDEX)[0] = 0.0;
        }
        if (ssGetIWorkValue(S, FULL_OUT_ON_IW_IDX))
        {
            miTemp->getState(ssGetOutputPortRealSignal(S, FULL_STATE_PORT_INDEX), MujocoModelInstance::FULL_STATE_SIG);
        }
        else
        {
            ssGetOutputPortRealSignal(S, FULL_STATE_PORT_INDEX)[0] = 0.0;
        }
    }
    
    // Copy sensors to output
    real_T *y = ssGetOutputPortRealSignal(S, SENSOR_PORT_INDEX);
    int_T ny = ssGetOutputPortWidth(S, SENSOR_PORT_INDEX);
    int_T index = 0;

    auto nSensors = miTemp->si.count;
    for(int_T i=0; i<nSensors; i++)
    {
        vector<double> yVec = miTemp->getSensor(i);
        for(auto elem: yVec)
        {
            y[index] = elem;
            index++;
            // TODO add a check in case index exceeds the allowed limit
        }
    }
    y[index] = static_cast<double>(nSensors); // last element is a dummy to handle empty sensor case

    // mdlOutputs precedes mdlUpdate; initialization/reset can request a frame immediately.
    if(!sd.renderingThreadStarted && rendererRequired())
    {
        sd.renderingThreadStarted = true;
        sd.renderingThread = std::thread(renderingThreadFcn);
    }
    if(rendererHasError(S)) return;

#ifdef MATLAB_MEX_FILE
    if(miTemp->pipelinedRender && !miTemp->offscreenCam.empty())
    {
        const bool cameraHit = restartCameraPipeline ||
            miTemp->getTime() - miTemp->lastRenderTime.load() > miTemp->cameraRenderInterval - 0.00001;
        if(cameraHit)
        {
            auto finishPending = [&] {
                if(miTemp->pipelineRequestPending &&
                    !miTemp->cameraSync.try_acquire_for(std::chrono::seconds(30)))
                {
                    ssSetLocalErrorStatus(S, "MuJoCo pipelined camera rendering timed out after 30 seconds.");
                    return false;
                }
                miTemp->pipelineRequestPending = false;
                return !rendererHasError(S);
            };
            auto request = [&] {
                miTemp->snapshotForRendering();
                miTemp->lastRenderTime = miTemp->getTime();
                miTemp->pipelineRequestPending = true;
                miTemp->shouldCameraRenderNow = true;
                wakeRenderer();
            };
            if(!finishPending()) return;
            if(restartCameraPipeline)
            {
                // Prime startup/reset synchronously; never expose a pre-reset frame.
                request();
                if(!finishPending()) return;
                copyCameraOutputs(S, miTemp);
            }
            else
            {
                copyCameraOutputs(S, miTemp);
                request();
            }
        }
        return;
    }
#endif

    // Render camera based on the current states. mdlupdate will be called after mdloutputs and update moves the time tk to tk+1
    if(miTemp->offscreenCam.size() != 0)
    {
        double elapsedTimeSinceRender = miTemp->getTime() - miTemp->lastRenderTime.load();
        if( elapsedTimeSinceRender > (miTemp->cameraRenderInterval-0.00001) )
        {
            // maintain camera and physics in sync at required camera sample time
            if(!miTemp->shouldCameraRenderNow.exchange(true))
            {
                wakeRenderer();
            }
#ifdef MATLAB_MEX_FILE
            if (!miTemp->cameraSync.try_acquire_for(std::chrono::seconds(30)))
            {
                ssSetLocalErrorStatus(S, "MuJoCo camera rendering timed out after 30 seconds.");
                return;
            }
#endif

            // ssPrintf("sim time=%lf & render time=%lf\n", miTemp->get_d()->time, miTemp->lastRenderTime);
        }
    }

    if(rendererHasError(S)) return;
    copyCameraOutputs(S, miTemp);
}

static void mdlOutputs(SimStruct *S, int_T tid)
{
    runSimulinkWithMuJoCoGuard(S, "mdlOutputs", [&] {
        mdlOutputsImpl(S, tid);
    });
}

static void mdlTerminateImpl(SimStruct *S)
{
    sd.signalThreadExit = true;
    wakeRenderer();
    if(sd.renderingThread.joinable()) sd.renderingThread.join();

    std::lock_guard<std::mutex> lockSD (sdMutex);
    activeSimulinkBlocksCount--;
    if(activeSimulinkBlocksCount == 0)
    {
        sd.renderingInitErrMutex.lock();
        if (sd.renderingInitErr != NO_ERR)
        {
            std::string err = "MuJoCo rendering failed. Error code is ";
            err += std::to_string(static_cast<int>(sd.renderingInitErr)) + "\n";
            ssWarning(S, err.c_str());
        }
        sd.renderingInitErrMutex.unlock();
        
        sd.deleter();
    }
}

static void mdlTerminate(SimStruct *S)
{
    runSimulinkWithMuJoCoGuard(S, "mdlTerminate", [&] {
        mdlTerminateImpl(S);
    });
}

#ifdef  MATLAB_MEX_FILE    /* Is this file being compiled as a MEX-file? */
#include "simulink.c"      /* MEX-file interface mechanism */
#else
#include "cg_sfun.h"       /* Code generation registration function */
#endif
