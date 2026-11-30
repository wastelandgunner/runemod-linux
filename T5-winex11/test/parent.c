/* Test parent: plays the role of RuneLite. Toplevel that repaints itself red at ~60 Hz
 * (no WS_CLIPCHILDREN, worst case), then spawns child.exe which embeds a GL window. */
#include <windows.h>
#include <stdio.h>
static LRESULT CALLBACK wndproc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    if (m == WM_PAINT) { PAINTSTRUCT ps; HDC dc = BeginPaint(h, &ps); HBRUSH b = CreateSolidBrush(RGB(255,0,0));
        RECT r; GetClientRect(h, &r); FillRect(dc, &r, b); DeleteObject(b); EndPaint(h, &ps); return 0; }
    if (m == WM_TIMER) { InvalidateRect(h, NULL, FALSE); UpdateWindow(h); return 0; }
    if (m == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcA(h, m, w, l);
}
int main(int argc, char **argv)
{
    WNDCLASSA wc = {0}; MSG msg; char cmd[256]; STARTUPINFOA si = {sizeof(si)}; PROCESS_INFORMATION pi;
    int secs = argc > 1 ? atoi(argv[1]) : 12;
    wc.lpfnWndProc = wndproc; wc.hInstance = GetModuleHandleA(0); wc.lpszClassName = "T5Parent";
    RegisterClassA(&wc);
    HWND h = CreateWindowA("T5Parent", "T5 onscreen-child test", WS_OVERLAPPEDWINDOW, 100, 100, 400, 300, 0, 0, wc.hInstance, 0);
    ShowWindow(h, SW_SHOWNOACTIVATE); UpdateWindow(h);
    SetTimer(h, 1, 16, NULL);
    sprintf(cmd, "child.exe %p %d", (void*)h, secs - 2);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) printf("spawn failed %lu\n", GetLastError());
    printf("parent hwnd %p\n", (void*)h); fflush(stdout);
    DWORD end = GetTickCount() + secs * 1000;
    while (GetTickCount() < end) {
        while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageA(&msg); }
        MsgWaitForMultipleObjects(0, NULL, FALSE, 5, QS_ALLINPUT);
    }
    DestroyWindow(h);
    return 0;
}
