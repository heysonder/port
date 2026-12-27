/* port-friends.exe: asks the Steam that is running who is on the friends list, and prints it.
 *
 * Port runs it inside the engine, beside Steam for Windows. It loads Steam's own steamclient64.dll from Steam's
 * folder and talks to the running Steam as a game does, but without an app ID: nothing shows as being played,
 * and no key or sign-in is needed, as Steam is signed in already.
 *
 * One line each, the fields set apart by tabs, the name last:
 *     me      <Steam ID>  <1 if Steam is signed in>  <status>  <name>
 *     friend  <Steam ID>  <status>  <game>  <name>
 * Status is Steam's number (0 offline, 1 online, 2 busy, 3 away, 4 snooze, 5 and 6 looking to trade and play).
 * Game is Steam's game ID, 0 when none is being played.
 *
 * Steam's interfaces are C++ objects. Their layouts are the published ones of the Steamworks headers
 * (isteamclient.h, isteamuser.h, isteamfriends.h), called here by position.
 */
#include <windows.h>
#include <stdio.h>
#include <stdint.h>

#define CALL(object, position, type) ((type)((*(void ***)(object))[position]))

/* FriendGameInfo_t */
typedef struct { uint64_t game; uint32_t address; uint16_t port, query; uint64_t lobby; } GameInfo;

enum { IMMEDIATE = 4 };   /* k_EFriendFlagImmediate: friends, and not the blocked or the invited */

int main(void)
{
    char path[MAX_PATH] = "";
    DWORD size = sizeof(path);
    /* Steam notes where its library is for as long as it runs. */
    RegGetValueA(HKEY_CURRENT_USER, "Software\\Valve\\Steam\\ActiveProcess", "SteamClientDll64", RRF_RT_REG_SZ, NULL, path, &size);
    if (!path[0]) return 2;
    HMODULE library = LoadLibraryExA(path, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!library) return 3;
    void *(*create)(const char *, int *) = (void *(*)(const char *, int *))GetProcAddress(library, "CreateInterface");
    void *client = create ? create("SteamClient020", NULL) : NULL;
    if (!client) return 4;

    int pipe = CALL(client, 0, int (*)(void *))(client);                        /* CreateSteamPipe */
    int user = pipe ? CALL(client, 2, int (*)(void *, int))(client, pipe) : 0;   /* ConnectToGlobalUser */
    if (!user) return 5;   /* no Steam is running */
    void *account = CALL(client, 5, void *(*)(void *, int, int, const char *))(client, user, pipe, "SteamUser020");
    void *friends = CALL(client, 8, void *(*)(void *, int, int, const char *))(client, user, pipe, "SteamFriends017");
    if (!account || !friends) return 6;

    /* A Steam ID is handed back through a pointer: it is a C++ class. */
    uint64_t me = 0;
    CALL(account, 2, uint64_t *(*)(void *, uint64_t *))(account, &me);                 /* GetSteamID */
    int signedIn = CALL(account, 1, int (*)(void *))(account) & 0xff;                  /* BLoggedOn */
    printf("me\t%llu\t%d\t%d\t%s\n", (unsigned long long)me, signedIn ? 1 : 0,
           CALL(friends, 2, int (*)(void *))(friends),                                 /* GetPersonaState */
           CALL(friends, 0, const char *(*)(void *))(friends));                        /* GetPersonaName */

    int count = CALL(friends, 3, int (*)(void *, int))(friends, IMMEDIATE);            /* GetFriendCount */
    for (int i = 0; i < count; i++) {
        uint64_t id = 0;
        CALL(friends, 4, uint64_t *(*)(void *, uint64_t *, int, int))(friends, &id, i, IMMEDIATE);   /* GetFriendByIndex */
        if (!id) continue;
        int status = CALL(friends, 6, int (*)(void *, uint64_t))(friends, id);                       /* GetFriendPersonaState */
        const char *name = CALL(friends, 11, const char *(*)(void *, uint64_t))(friends, id);        /* GetPlayerNickname: yours for them */
        if (!name || !name[0]) name = CALL(friends, 7, const char *(*)(void *, uint64_t))(friends, id);   /* GetFriendPersonaName */
        GameInfo info = {0};
        int playing = CALL(friends, 8, int (*)(void *, uint64_t, GameInfo *))(friends, id, &info) & 0xff;   /* GetFriendGamePlayed */
        printf("friend\t%llu\t%d\t%llu\t%s\n", (unsigned long long)id, status, playing ? (unsigned long long)info.game : 0ULL, name ? name : "");
    }
    fflush(stdout);

    CALL(client, 4, void (*)(void *, int, int))(client, pipe, user);   /* ReleaseUser */
    CALL(client, 1, int (*)(void *, int))(client, pipe);               /* BReleaseSteamPipe */
    return 0;
}
