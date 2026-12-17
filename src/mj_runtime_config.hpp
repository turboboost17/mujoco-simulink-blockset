#pragma once

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <string>
#include <vector>

enum class GeneratedRenderingOverride
{
    UNCHANGED,
    NONE,
    OFFSCREEN
};

struct GeneratedRuntimeConfig
{
    GeneratedRenderingOverride rendering = GeneratedRenderingOverride::UNCHANGED;
    std::string xmlFile;
    std::vector<std::string> cameras;
    std::vector<std::string> cameraSkip;
};

inline std::vector<std::string> parseGeneratedCameraList(const char* value)
{
    std::vector<std::string> cameras;
    if(!value)
    {
        return cameras;
    }

    std::string text(value);
    size_t start = 0;
    while(start <= text.size())
    {
        const size_t comma = text.find(',', start);
        const size_t end = comma == std::string::npos ? text.size() : comma;
        size_t first = start;
        size_t last = end;
        while(first < last && std::isspace(static_cast<unsigned char>(text[first])))
        {
            ++first;
        }
        while(last > first && std::isspace(static_cast<unsigned char>(text[last - 1])))
        {
            --last;
        }
        const std::string name = text.substr(first, last - first);
        if(!name.empty() &&
            std::find(cameras.begin(), cameras.end(), name) == cameras.end())
        {
            cameras.push_back(name);
        }
        if(comma == std::string::npos)
        {
            break;
        }
        start = comma + 1;
    }
    return cameras;
}

inline GeneratedRuntimeConfig parseGeneratedRuntimeConfig(
    const char* renderingValue, const char* xmlValue,
    const char* cameraValue = nullptr, const char* cameraSkipValue = nullptr)
{
    GeneratedRuntimeConfig config;
    if(renderingValue)
    {
        std::string value(renderingValue);
        const auto first = std::find_if_not(value.begin(), value.end(),
            [](unsigned char ch) { return std::isspace(ch) != 0; });
        const auto last = std::find_if_not(value.rbegin(), value.rend(),
            [](unsigned char ch) { return std::isspace(ch) != 0; }).base();
        if(first < last)
        {
            value.assign(first, last);
        }
        else
        {
            value.clear();
        }
        std::transform(value.begin(), value.end(), value.begin(),
            [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });

        if(value == "none" || value == "off" || value == "0")
        {
            config.rendering = GeneratedRenderingOverride::NONE;
        }
        else if(value == "offscreen")
        {
            config.rendering = GeneratedRenderingOverride::OFFSCREEN;
        }
    }
    if(xmlValue && xmlValue[0])
    {
        config.xmlFile = xmlValue;
    }
    config.cameras = parseGeneratedCameraList(cameraValue);
    config.cameraSkip = parseGeneratedCameraList(cameraSkipValue);
    return config;
}

inline bool cameraShouldRender(
    const GeneratedRuntimeConfig& config, const std::string& cameraName)
{
    const bool included = config.cameras.empty() ||
        std::find(config.cameras.begin(), config.cameras.end(), cameraName) != config.cameras.end();
    const bool skipped =
        std::find(config.cameraSkip.begin(), config.cameraSkip.end(), cameraName) !=
        config.cameraSkip.end();
    return included && !skipped;
}

inline GeneratedRuntimeConfig readGeneratedRuntimeConfig()
{
    return parseGeneratedRuntimeConfig(
        std::getenv("MUJOCO_SIMULINK_RENDERING"),
        std::getenv("MUJOCO_SIMULINK_XML"),
        std::getenv("MUJOCO_SIMULINK_CAMERAS"),
        std::getenv("MUJOCO_SIMULINK_CAMERA_SKIP"));
}
