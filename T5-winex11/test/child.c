/* Test child: plays the role of the RuneMod renderer. Own-process window, SetParent'ed into
 * the parent's toplevel (cross-process), renders solid green with OpenGL as fast as vsync allows. */
#include <windows.h>
#include <GL/gl.h>
#include <stdio.h>
static LRESULT CALLBACK wndproc(HWND h, UINT m, WPARAM w, LPARAM l) { return DefWindowProcA(h, m, w, l); }
int main(int argc, char **argv)
{
    HWND parent = (HWND)(ULONG_PTR)strtoull(argv[1], NULL, 16); int secs = atoi(argv[2]);
    int gx = argc > 6 ? atoi(argv[3]) : 50, gy = argc > 6 ? atoi(argv[4]) : 50;
    int gw = argc > 6 ? atoi(argv[5]) : 300, gh = argc > 6 ? atoi(argv[6]) : 200;
    WNDCLASSA wc = {0}; MSG msg;
    wc.lpfnWndProc = wndproc; wc.hInstance = GetModuleHandleA(0); wc.lpszClassName = "T5Child"; wc.style = CS_OWNDC;
    RegisterClassA(&wc);
    HWND h = CreateWindowA("T5Child", "child", WS_POPUP, 0, 0, 300, 200, 0, 0, wc.hInstance, 0);
    SetWindowLongA(h, GWL_STYLE, WS_CHILD | WS_CLIPSIBLINGS);
    SetParent(h, parent);
    SetWindowPos(h, HWND_TOP, gx, gy, gw, gh, SWP_SHOWWINDOW | SWP_FRAMECHANGED);
    HDC dc = GetDC(h);
    PIXELFORMATDESCRIPTOR pfd = {sizeof(pfd), 1, PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER, PFD_TYPE_RGBA, 32};
    SetPixelFormat(dc, ChoosePixelFormat(dc, &pfd), &pfd);
    HGLRC rc = wglCreateContext(dc); wglMakeCurrent(dc, rc);
    printf("child hwnd %p parent %p\n", (void*)h, (void*)parent); fflush(stdout);
    DWORD end = GetTickCount() + secs * 1000; int frames = 0;
    while (GetTickCount() < end) {
        while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&msg);
        glViewport(0, 0, gw, gh); glClearColor(0, 1, 0, 1); glClear(GL_COLOR_BUFFER_BIT); SwapBuffers(dc); frames++;
    }
    printf("child frames %d\n", frames);
    return 0;
}
