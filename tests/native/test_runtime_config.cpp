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

    if(unset.rendering != GeneratedRenderingOverride::UNCHANGED ||
        !unset.xmlFile.empty() ||
        none.rendering != GeneratedRenderingOverride::NONE ||
        none.xmlFile != "alternate.xml" ||
        off.rendering != GeneratedRenderingOverride::NONE ||
        zero.rendering != GeneratedRenderingOverride::NONE ||
        offscreen.rendering != GeneratedRenderingOverride::OFFSCREEN ||
        unchanged.rendering != GeneratedRenderingOverride::UNCHANGED ||
        !unchanged.xmlFile.empty())
    {
        std::cerr << "Generated runtime configuration parsing failed." << std::endl;
        return 1;
    }
    return 0;
}
