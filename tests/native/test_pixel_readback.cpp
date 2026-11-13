#include "pixel_readback.hpp"
#include <iostream>

GLFWglproc noFunctions(const char*)
{
    return nullptr;
}

int main()
{
    PixelReadback readback;
    if(readback.init(72, 48, true, true, true, true, noFunctions) ||
        readback.available() || readback.error().empty())
    {
        std::cerr << "Missing entry points must report unavailability.\n";
        return 1;
    }
    readback.release();
    std::cout << "Unavailable GL entry points select the Direct fallback.\n";
}
