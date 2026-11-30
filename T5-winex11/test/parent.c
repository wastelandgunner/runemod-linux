/* Test parent: plays the role of RuneLite. Toplevel that repaints itself red at ~60 Hz
 * (no WS_CLIPCHILDREN, worst case), then spawns child.exe which embeds a GL window. */
#include <windows.h>
#include <stdio.h>
#include <GL/gl.h>
static HWND glchild; static HDC gldc;
static int nc_mode;
static LRESULT CALLBACK wndproc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    /* "nc" mode: client area covers the whole window, like RuneLite/FlatLaf custom chrome */
    if (m == WM_NCCALCSIZE && nc_mode && w) return 0;
    if (m == WM_PAINT) { PAINTSTRUCT ps; HDC dc = BeginPaint(h, &ps); HBRUSH b = CreateSolidBrush(RGB(255,0,0));
        RECT r; GetClientRect(h, &r); FillRect(dc, &r, b); DeleteObject(b);
        { HBRUSH bl = CreateSolidBrush(RGB(0,0,255)); RECT f = {46, 46, 354, 254}; FillRect(dc, &f, bl); DeleteObject(bl); } EndPaint(h, &ps); return 0; }
    if (m == WM_TIMER) { InvalidateRect(h, NULL, FALSE); UpdateWindow(h); return 0; }
    if (m == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcA(h, m, w, l);
}
int main(int argc, char **argv)
{
    WNDCLASSA wc = {0}; MSG msg; char cmd[256]; STARTUPINFOA si = {sizeof(si)}; PROCESS_INFORMATION pi;
    int secs = argc > 1 ? atoi(argv[1]) : 12;
    nc_mode = argc > 2 && !strcmp(argv[2], "nc");
    wc.lpfnWndProc = wndproc; wc.hInstance = GetModuleHandleA(0); wc.lpszClassName = "T5Parent";
    RegisterClassA(&wc);
    HWND h = CreateWindowA("T5Parent", "T5 onscreen-child test", WS_OVERLAPPEDWINDOW, 100, 100, 400, 300, 0, 0, wc.hInstance, 0);
    ShowWindow(h, SW_SHOWNOACTIVATE); UpdateWindow(h);
    SetTimer(h, 1, 16, NULL);
    if (argc > 2 && !strcmp(argv[2], "gl")) {
        /* in-process GL canvas child, like Java2D's D3D9 canvas inside RuneLite's frame */
        WNDCLASSA gc = {0}; gc.lpfnWndProc = DefWindowProcA; gc.hInstance = wc.hInstance; gc.lpszClassName = "T5Canvas"; gc.style = CS_OWNDC;
        RegisterClassA(&gc);
        RECT r; GetClientRect(h, &r);
        glchild = CreateWindowA("T5Canvas", "", WS_CHILD | WS_VISIBLE, 0, 0, r.right, r.bottom, h, 0, wc.hInstance, 0);
        gldc = GetDC(glchild);
        PIXELFORMATDESCRIPTOR pfd = {sizeof(pfd), 1, PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER, PFD_TYPE_RGBA, 32};
        SetPixelFormat(gldc, ChoosePixelFormat(gldc, &pfd), &pfd);
        wglMakeCurrent(gldc, wglCreateContext(gldc));
    }
    HWND target = h; const char *geom = "50 50 300 200";
    if (argc > 2 && !strcmp(argv[2], "side")) {
        /* RuneLite-like: game canvas child on the left, "sidebar" (parent paint) on the right; the
         * embedded renderer is parented to the canvas but sized like the whole frame */
        WNDCLASSA cc = {0}; cc.lpfnWndProc = DefWindowProcA; cc.hInstance = wc.hInstance; cc.lpszClassName = "T5Canvas2";
        cc.hbrBackground = (HBRUSH)GetStockObject(GRAY_BRUSH);
        RegisterClassA(&cc);
        RECT r; GetClientRect(h, &r);
        target = CreateWindowA("T5Canvas2", "", WS_CHILD | WS_VISIBLE, 0, 0, 250, r.bottom, h, 0, wc.hInstance, 0);
        geom = "0 0 400 300";
        SetWindowLongA(h, GWL_STYLE, GetWindowLongA(h, GWL_STYLE) | WS_CLIPCHILDREN);
    }
    sprintf(cmd, "child.exe %p %d %s", (void*)target, secs - 2, geom);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) printf("spawn failed %lu\n", GetLastError());
    printf("parent hwnd %p\n", (void*)h); fflush(stdout);
    DWORD end = GetTickCount() + secs * 1000;
    while (GetTickCount() < end) {
        while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageA(&msg); }
        if (glchild) { glClearColor(1, 0, 0, 1); glClear(GL_COLOR_BUFFER_BIT); SwapBuffers(gldc); }
        else MsgWaitForMultipleObjects(0, NULL, FALSE, 5, QS_ALLINPUT);
    }
    DestroyWindow(h);
    return 0;
}
