#pragma once

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <string>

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
};

inline GeneratedRuntimeConfig parseGeneratedRuntimeConfig(
    const char* renderingValue, const char* xmlValue)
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
    return config;
}

inline GeneratedRuntimeConfig readGeneratedRuntimeConfig()
{
    return parseGeneratedRuntimeConfig(
        std::getenv("MUJOCO_SIMULINK_RENDERING"),
        std::getenv("MUJOCO_SIMULINK_XML"));
}
