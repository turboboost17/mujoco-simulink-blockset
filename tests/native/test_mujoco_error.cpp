#include "mj.hpp"
#include <iostream>
#include <string>

int main()
{
    installMuJoCoErrorHandler();
    try
    {
        mju_error("fatal handler probe");
    }
    catch(const MuJoCoFatalError& error)
    {
        if(std::string(error.what()).find("fatal handler probe") != std::string::npos)
        {
            return 0;
        }
        std::cerr << "Unexpected MuJoCo error: " << error.what() << std::endl;
        return 2;
    }

    std::cerr << "MuJoCo fatal error was not translated." << std::endl;
    return 1;
}
