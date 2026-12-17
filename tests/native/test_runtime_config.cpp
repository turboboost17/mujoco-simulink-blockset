#include "mj_runtime_config.hpp"
#include <iostream>

int main()
{
    const auto unset = parseGeneratedRuntimeConfig(nullptr, nullptr);
    const auto none = parseGeneratedRuntimeConfig(" NoNe ", "alternate.xml");
    const auto off = parseGeneratedRuntimeConfig("off", nullptr);
    const auto zero = parseGeneratedRuntimeConfig("0", nullptr);
    const auto offscreen = parseGeneratedRuntimeConfig("OFFSCREEN", nullptr);
    const auto unchanged = parseGeneratedRuntimeConfig("viewer", "");
    const auto cameraSelection = parseGeneratedRuntimeConfig(
        nullptr, nullptr, " front,overview,front ", "overview,missing");

    if(unset.rendering != GeneratedRenderingOverride::UNCHANGED ||
        !unset.xmlFile.empty() ||
        none.rendering != GeneratedRenderingOverride::NONE ||
        none.xmlFile != "alternate.xml" ||
        off.rendering != GeneratedRenderingOverride::NONE ||
        zero.rendering != GeneratedRenderingOverride::NONE ||
        offscreen.rendering != GeneratedRenderingOverride::OFFSCREEN ||
        unchanged.rendering != GeneratedRenderingOverride::UNCHANGED ||
        !unchanged.xmlFile.empty() ||
        cameraSelection.cameras.size() != 2 ||
        cameraSelection.cameras[0] != "front" ||
        cameraSelection.cameras[1] != "overview" ||
        cameraSelection.cameraSkip.size() != 2 ||
        cameraShouldRender(cameraSelection, "front") != true ||
        cameraShouldRender(cameraSelection, "overview") != false ||
        cameraShouldRender(cameraSelection, "side") != false)
    {
        std::cerr << "Generated runtime configuration parsing failed." << std::endl;
        return 1;
    }
    return 0;
}
