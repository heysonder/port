// Shows a running game, and Port's Steam, in the Dock with the icon Port made for it. The engine would show the
// program's Windows icon, flat. PORT_ICONS names the folder: <app id>.png for a game, steam.png for Steam.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *file;
static id picture;
static IMP original;

// The engine sets the icon again now and then, from the program's windows. It gets this one each time.
static void setIcon(id app, SEL name, id given) { ((void (*)(id, SEL, id))original)(app, name, picture ?: given); }

static void takeOver(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    SEL set = sel_registerName("setApplicationIconImage:");
    Class application = objc_getClass("NSApplication"); Method method = class_getInstanceMethod(application, set);
    if (original || !method) return;
    picture = ((id (*)(id, SEL, id))objc_msgSend)([objc_getClass("NSImage") alloc], sel_registerName("initWithContentsOfFile:"), file);
    if (!picture) return;   // the engine's own icon will do
    original = method_setImplementation(method, (IMP)setIcon);
    id app = ((id (*)(id, SEL))objc_msgSend)((id)application, sel_registerName("sharedApplication"));
    ((void (*)(id, SEL, id))objc_msgSend)(app, set, picture);
}

void startIcon(const char *name)
{
    const char *folder = getenv("PORT_ICONS");
    if (!folder) return;
    file = [[NSString alloc] initWithFormat:@"%s/%s.png", folder, name];
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &file, takeOver,
                                    CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
