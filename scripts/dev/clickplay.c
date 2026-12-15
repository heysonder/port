/* Clicks "Play!" in a Unity launcher ("... Configuration") window. Run inside the Wine session that owns it.
 * Exits 0 once clicked, 1 if no such window turned up within 20 seconds. */
#include <windows.h>
#include <string.h>

static BOOL CALLBACK find_play(HWND h, LPARAM out)
{
    char text[64];
    GetWindowTextA(h, text, sizeof(text));
    if (!strcmp(text, "Play!")) { *(HWND *)out = h; return FALSE; }
    return TRUE;
}

static BOOL CALLBACK find_launcher(HWND h, LPARAM clicked)
{
    char title[128];
    HWND button = NULL;
    GetWindowTextA(h, title, sizeof(title));
    if (!strstr(title, "Configuration")) return TRUE;
    EnumChildWindows(h, find_play, (LPARAM)&button);
    if (button) { PostMessageA(button, BM_CLICK, 0, 0); *(int *)clicked = 1; }
    return TRUE;
}

int main(void)
{
    int clicked = 0, i;
    for (i = 0; i < 40 && !clicked; i++)
    {
        EnumWindows(find_launcher, (LPARAM)&clicked);
        if (!clicked) Sleep(500);
    }
    return clicked ? 0 : 1;
}
