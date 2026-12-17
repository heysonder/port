/* Sends input to the game window (Unity's, or SDL's, which Source 2 uses) from inside its Wine session (macOS blocks synthetic input from outside).
 *   wininput size                 print the game window's client size
 *   wininput click <x> <y>        left-click at client coordinates
 *   wininput key <vk> <ms>        hold a virtual key (decimal) for that many milliseconds
 *   wininput look <dx> <ms>       sweep the mouse horizontally by dx pixels over that time
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static BOOL CALLBACK find_game(HWND w, LPARAM found)
{
    char name[64];
    RECT r;
    if (!IsWindowVisible(w) || !GetClassNameA(w, name, sizeof(name)) || !GetClientRect(w, &r)) return TRUE;
    if ((strcmp(name, "UnityWndClass") && strcmp(name, "SDL_app")) || r.right < 600 || r.bottom < 400) return TRUE;
    *(HWND *)found = w;
    return FALSE;
}

static HWND game(void)
{
    HWND w = NULL;
    EnumWindows(find_game, (LPARAM)&w);
    return w;
}

static void mouse(DWORD flags, int dx, int dy)
{
    INPUT in = {0};
    in.type = INPUT_MOUSE; in.mi.dwFlags = flags; in.mi.dx = dx; in.mi.dy = dy;
    SendInput(1, &in, sizeof(in));
}

int main(int argc, char **argv)
{
    HWND w = game();
    RECT r;
    if (!w) { printf("no game window\n"); return 1; }
    GetClientRect(w, &r);
    if (argc < 2 || !strcmp(argv[1], "size")) { printf("%ld %ld\n", r.right, r.bottom); return 0; }
    SetForegroundWindow(w);
    if (!strcmp(argv[1], "click") && argc == 4)
    {
        POINT p = { atoi(argv[2]), atoi(argv[3]) };
        ClientToScreen(w, &p);
        SetCursorPos(p.x, p.y); Sleep(150);
        mouse(MOUSEEVENTF_MOVE, 1, 0); mouse(MOUSEEVENTF_MOVE, -1, 0); Sleep(150);
        mouse(MOUSEEVENTF_LEFTDOWN, 0, 0); Sleep(90); mouse(MOUSEEVENTF_LEFTUP, 0, 0);
    }
    else if (!strcmp(argv[1], "key") && argc == 4)
    {
        INPUT in = {0};
        in.type = INPUT_KEYBOARD; in.ki.wVk = (WORD)atoi(argv[2]); in.ki.wScan = MapVirtualKeyA(in.ki.wVk, 0);
        SendInput(1, &in, sizeof(in)); Sleep(atoi(argv[3]));
        in.ki.dwFlags = KEYEVENTF_KEYUP; SendInput(1, &in, sizeof(in));
    }
    else if (!strcmp(argv[1], "look") && argc == 4)
    {
        int total = atoi(argv[2]), ms = atoi(argv[3]), steps = ms / 16, i;
        for (i = 0; i < steps; i++) { mouse(MOUSEEVENTF_MOVE, total / steps, 0); Sleep(16); }
    }
    return 0;
}
