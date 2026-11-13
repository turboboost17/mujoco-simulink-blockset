#pragma once
#include <GLFW/glfw3.h>
#include <mujoco/mujoco.h>
#include <array>
#include <cstddef>
#include <cstdio>
#include <string>

#ifdef _WIN32
#define MJ_GL_CALL __stdcall
#else
#define MJ_GL_CALL
#endif

class PixelReadback
{
    using Gen = void (MJ_GL_CALL *)(GLsizei, GLuint*);
    using Delete = void (MJ_GL_CALL *)(GLsizei, const GLuint*);
    using Bind = void (MJ_GL_CALL *)(GLenum, GLuint);
    using Data = void (MJ_GL_CALL *)(GLenum, std::ptrdiff_t, const void*, GLenum);
    using Map = void* (MJ_GL_CALL *)(GLenum, GLenum);
    using Unmap = GLboolean (MJ_GL_CALL *)(GLenum);
    using Blit = void (MJ_GL_CALL *)(GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint,
        GLbitfield, GLenum);
    using Error = GLenum (MJ_GL_CALL *)();
    using String = const GLubyte* (MJ_GL_CALL *)(GLenum);
    using Read = void (MJ_GL_CALL *)(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void*);
    using SelectBuffer = void (MJ_GL_CALL *)(GLenum);
    using Flush = void (MJ_GL_CALL *)();
    static constexpr GLenum PackBuffer = 0x88EB;
    static constexpr GLenum StreamRead = 0x88E1;
    static constexpr GLenum ReadOnly = 0x88B8;
    static constexpr GLenum ReadFramebuffer = 0x8CA8;
    static constexpr GLenum DrawFramebuffer = 0x8CA9;
    static constexpr GLenum ColorAttachment = 0x8CE0;
    static constexpr GLenum Bgra = 0x80E1;

    Gen gen = nullptr;
    Delete remove = nullptr;
    Bind bind = nullptr;
    Data data = nullptr;
    Map map = nullptr;
    Unmap unmap = nullptr;
    Bind framebuffer = nullptr;
    Blit blit = nullptr;
    Error getError = nullptr;
    String getString = nullptr;
    Read readPixels = nullptr;
    SelectBuffer readBuffer = nullptr;
    SelectBuffer drawBuffer = nullptr;
    Flush flushCommands = nullptr;
    std::array<GLuint, 3> buffers{};
    std::array<void*, 3> mapped{};
    std::array<bool, 3> enabled{};
    bool ready = false;
    std::string message;

    template<class T, class Resolver>
    static T load(Resolver resolver, const char* name)
    {
        return reinterpret_cast<T>(resolver(name));
    }

public:
    using Resolver = GLFWglproc (*)(const char*);

    bool init(int width, int height, bool rgb, bool depth, bool seg, bool resolve,
        Resolver resolver = glfwGetProcAddress)
    {
        if(!resolver || width <= 0 || height <= 0)
        {
            message = "Invalid PBO initialization dimensions or entry-point resolver";
            return false;
        }
        enabled = {rgb, depth, seg};
        gen = load<Gen>(resolver, "glGenBuffers");
        remove = load<Delete>(resolver, "glDeleteBuffers");
        bind = load<Bind>(resolver, "glBindBuffer");
        data = load<Data>(resolver, "glBufferData");
        map = load<Map>(resolver, "glMapBuffer");
        unmap = load<Unmap>(resolver, "glUnmapBuffer");
        framebuffer = load<Bind>(resolver, "glBindFramebuffer");
        blit = load<Blit>(resolver, "glBlitFramebuffer");
        getError = load<Error>(resolver, "glGetError");
        getString = load<String>(resolver, "glGetString");
        readPixels = load<Read>(resolver, "glReadPixels");
        readBuffer = load<SelectBuffer>(resolver, "glReadBuffer");
        drawBuffer = load<SelectBuffer>(resolver, "glDrawBuffer");
        flushCommands = load<Flush>(resolver, "glFlush");
        if(!gen || !remove || !bind || !data || !map || !unmap || !framebuffer ||
            !getError || !getString || !readPixels || !readBuffer || !drawBuffer ||
            !flushCommands || (resolve && !blit))
        {
            message = "Required PBO/framebuffer entry points are unavailable";
            return false;
        }
        const auto* version = getString(GL_VERSION);
        int major = 0, minor = 0;
        if(!version || std::sscanf(reinterpret_cast<const char*>(version), "%d.%d", &major, &minor) != 2 ||
            major < 2 || (major == 2 && minor < 1))
        {
            message = "PBO readback requires a desktop OpenGL 2.1 context";
            return false;
        }
        gen(3, buffers.data());
        GLenum error = getError();
        for(size_t i = 0; i < buffers.size() && error == GL_NO_ERROR; ++i)
        {
            if(enabled[i])
            {
                bind(PackBuffer, buffers[i]);
                data(PackBuffer, static_cast<std::ptrdiff_t>(width)*height*4, nullptr, StreamRead);
                error = getError();
            }
        }
        bind(PackBuffer, 0);
        if(error != GL_NO_ERROR)
        {
            message = "PBO allocation failed (OpenGL error " + std::to_string(error) + ")";
            release();
            return false;
        }
        ready = true;
        return true;
    }

    bool available() const { return ready; }
    const std::string& error() const { return message; }
    const unsigned char* rgb() const { return static_cast<const unsigned char*>(mapped[0]); }
    const float* depth() const { return static_cast<const float*>(mapped[1]); }
    const unsigned char* segmentation() const { return static_cast<const unsigned char*>(mapped[2]); }
    void flush() { flushCommands(); }

    bool enqueue(const mjrContext& context, mjrRect view, bool segmentationPass)
    {
        const bool color = segmentationPass ? enabled[2] : enabled[0];
        const bool depth = !segmentationPass && enabled[1];
        const GLbitfield mask = (color ? GL_COLOR_BUFFER_BIT : 0) |
            (depth ? GL_DEPTH_BUFFER_BIT : 0);
        if(!mask)
        {
            return true;
        }
        framebuffer(ReadFramebuffer, context.offFBO);
        readBuffer(ColorAttachment);
        if(context.offSamples)
        {
            framebuffer(DrawFramebuffer, context.offFBO_r);
            drawBuffer(ColorAttachment);
            blit(view.left, view.bottom, view.left+view.width, view.bottom+view.height,
                view.left, view.bottom, view.left+view.width, view.bottom+view.height, mask, GL_NEAREST);
            framebuffer(ReadFramebuffer, context.offFBO_r);
        }
        if(color)
        {
            bind(PackBuffer, buffers[segmentationPass ? 2 : 0]);
            readPixels(view.left, view.bottom, view.width, view.height, Bgra, GL_UNSIGNED_BYTE, nullptr);
        }
        if(depth)
        {
            bind(PackBuffer, buffers[1]);
            readPixels(view.left, view.bottom, view.width, view.height, GL_DEPTH_COMPONENT, GL_FLOAT, nullptr);
        }
        bind(PackBuffer, 0);
        mjr_restoreBuffer(&context);
        const GLenum error = getError();
        if(error != GL_NO_ERROR)
        {
            message = "PBO read failed (OpenGL error " + std::to_string(error) + ")";
            return false;
        }
        return true;
    }

    bool mapAll()
    {
        for(size_t i = 0; i < buffers.size(); ++i)
        {
            if(enabled[i])
            {
                bind(PackBuffer, buffers[i]);
                mapped[i] = map(PackBuffer, ReadOnly);
                if(!mapped[i])
                {
                    message = "PBO mapping failed; select Direct pixel readback";
                    unmapAll();
                    return false;
                }
            }
        }
        bind(PackBuffer, 0);
        return true;
    }

    bool unmapAll()
    {
        bool valid = true;
        for(size_t i = 0; i < buffers.size(); ++i)
        {
            if(mapped[i])
            {
                bind(PackBuffer, buffers[i]);
                valid = (unmap(PackBuffer) == GL_TRUE) && valid;
                mapped[i] = nullptr;
            }
        }
        bind(PackBuffer, 0);
        if(!valid)
        {
            message = "PBO contents were invalidated; select Direct pixel readback";
        }
        return valid;
    }

    void release()
    {
        if(remove && (buffers[0] || buffers[1] || buffers[2]))
        {
            remove(3, buffers.data());
        }
        buffers = {};
        ready = false;
    }
};

#undef MJ_GL_CALL
