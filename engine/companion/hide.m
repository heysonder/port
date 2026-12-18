// Keeps a program's windows out of sight, for what Port runs by itself while it sets things up.
//
// With PORT_HIDE_WINDOWS set, every window is see-through from the moment it exists, lets clicks past, and its program
// neither comes to the front nor shows in the Dock. The program can't tell: Steam's updater stops without a window.
// Hiding the app from outside is too late, and macOS doesn't always do it for one that isn't in the Dock.
#import <Foundation/Foundation.h>
#include <CoreGraphics/CGGeometry.h>
#include <crt_externs.h>
#include <objc/message.h>
#include <objc/runtime.h>

static void (*setAlpha)(id, SEL, double), (*setIgnoresMouse)(id, SEL, BOOL);
static id (*create)(id, SEL, CGRect, unsigned long, unsigned long, BOOL);
static BOOL (*setPolicy)(id, SEL, long);

static void alwaysClear(id window, SEL name, double alpha) { setAlpha(window, name, 0); }
static void alwaysIgnores(id window, SEL name, BOOL ignores) { setIgnoresMouse(window, name, YES); }
static void staysBehind(id app, SEL name, BOOL ignoring) {}
static BOOL staysOutOfDock(id app, SEL name, long policy) { return setPolicy(app, name, policy == 0 ? 1 : policy); }
static id createHidden(id window, SEL name, CGRect frame, unsigned long style, unsigned long backing, BOOL defer)
{
    window = create(window, name, frame, style, backing, defer);
    if (window) { setAlpha(window, sel_registerName("setAlphaValue:"), 0); setIgnoresMouse(window, sel_registerName("setIgnoresMouseEvents:"), YES); }
    return window;
}

// Steam's updater, whose window says no more than "Updating Steam", has no need to be seen on any start. It is the only
// window of steam.exe itself with just that title: Steam's real ones belong to its helper, and its errors say so.
static void (*setTitle)(id, SEL, NSString *);
// The program is the first argument that names an .exe. Steam's helper, which owns Steam's real windows (the main one
// is titled "Steam" too), is told where steam.exe is in a later argument, so looking for the name anywhere takes the
// helper for Steam and leaves its main window see-through.
static BOOL isSteam(void)
{
    for (int i = 1; i < *_NSGetArgc(); i++)
    {
        const char *argument = (*_NSGetArgv())[i];
        size_t length = strlen(argument);
        if (argument[0] == '-' || length < 4 || strcasecmp(argument + length - 4, ".exe")) continue;
        const char *name = argument + length;
        while (name > argument && name[-1] != '/' && name[-1] != '\\') name--;
        return !strcasecmp(name, "steam.exe");
    }
    return NO;
}
static BOOL isUpdater(id window) { return objc_getAssociatedObject(window, &setTitle) != nil; }
static void clearIfUpdater(id window, SEL name, double alpha) { setAlpha(window, name, isUpdater(window) ? 0 : alpha); }
static void noticeUpdater(id window, SEL name, NSString *title)
{
    BOOL was = isUpdater(window), is = [title isEqualToString:@"Steam"];
    setTitle(window, name, title);
    if (was == is) return;
    objc_setAssociatedObject(window, &setTitle, is ? @YES : nil, OBJC_ASSOCIATION_RETAIN);
    setAlpha(window, sel_registerName("setAlphaValue:"), is ? 0 : 1);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(window, sel_registerName("setIgnoresMouseEvents:"), is);
}

static void *replace(Class class, const char *name, void *with)
{
    Method method = class_getInstanceMethod(class, sel_registerName(name));
    return method ? (void *)method_setImplementation(method, (IMP)with) : NULL;
}

static void hide(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    Class window = objc_getClass("NSWindow"), app = objc_getClass("NSApplication");
    if (!window || !app || setAlpha) return;
    if (!getenv("PORT_HIDE_WINDOWS"))
    {
        setAlpha = replace(window, "setAlphaValue:", clearIfUpdater);
        setTitle = replace(window, "setTitle:", noticeUpdater);
        return;
    }
    setAlpha = replace(window, "setAlphaValue:", alwaysClear);
    setIgnoresMouse = replace(window, "setIgnoresMouseEvents:", alwaysIgnores);
    create = replace(window, "initWithContentRect:styleMask:backing:defer:", createHidden);
    setPolicy = replace(app, "setActivationPolicy:", staysOutOfDock);
    replace(app, "activateIgnoringOtherApps:", staysBehind);
}

__attribute__((constructor)) static void start(void)
{
    if (getenv("PORT_HIDE_WINDOWS") || isSteam())
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &create, hide, CFSTR("NSApplicationWillFinishLaunchingNotification"),
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
