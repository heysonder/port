// Port's freeze recorder. Loaded beside a game (DYLD_INSERT_LIBRARIES), it says in the log what was going on whenever
// no frame came for a while. Nothing in the engine is changed by it.
//
// While frames keep coming it only notes the time of each, and times a few calls that can be slow. During a freeze it
// looks at what each thread has been doing. It never pauses a thread.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/uio.h>
#include <unistd.h>

#define FREEZE_MS 45.0   // longer than this without a frame is a freeze
#define SLOW_MS 2.0      // calls quicker than this are only counted

static double toMs;
static double now(void) { return mach_absolute_time() * toMs; }

// MARK: Slow calls

enum { RENDER_PIPELINE, COMPUTE_PIPELINE, LIBRARY, METALFX, TEXTURE, BUFFER, HEAP, DRAWABLE, READ, PROTECT, KINDS };
static const char *names[KINDS] = { "render shader", "compute shader", "shader library", "MetalFX setup", "texture", "buffer", "heap", "waiting for the screen", "file read", "memory protection" };

struct call { double start, end; uint64_t thread; int kind; size_t size; };
#define RING 4096
static struct call ring[RING];
static _Atomic unsigned ringNext;
static _Atomic unsigned count[KINDS];
static _Atomic uint64_t bytesRead;
static _Atomic bool isOn;

static uint64_t threadID(void) { uint64_t id = 0; pthread_threadid_np(NULL, &id); return id; }

static void noteUntil(int kind, double start, double end, size_t size);
static void note(int kind, double start, size_t size) { noteUntil(kind, start, now(), size); }

static void noteUntil(int kind, double start, double end, size_t size)
{
    atomic_fetch_add_explicit(&count[kind], 1, memory_order_relaxed);
    if (end - start < SLOW_MS) return;
    unsigned i = atomic_fetch_add_explicit(&ringNext, 1, memory_order_relaxed) % RING;
    ring[i] = (struct call){ start, end, threadID(), kind, size };
}

#define INTERPOSE(mine, theirs) __attribute__((used)) static struct { const void *a, *b; } interpose_##theirs \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)mine, (const void *)theirs }

static ssize_t my_pread(int fd, void *to, size_t size, off_t at)
{
    if (!atomic_load_explicit(&isOn, memory_order_relaxed)) return pread(fd, to, size, at);
    double start = now(); ssize_t got = pread(fd, to, size, at); int saved = errno;
    if (got > 0) atomic_fetch_add_explicit(&bytesRead, got, memory_order_relaxed);
    note(READ, start, size); errno = saved; return got;
}
INTERPOSE(my_pread, pread);

static ssize_t my_read(int fd, void *to, size_t size)
{
    if (size < 4096 || !atomic_load_explicit(&isOn, memory_order_relaxed)) return read(fd, to, size);   // small ones are messages, which wait on purpose
    double start = now(); ssize_t got = read(fd, to, size); int saved = errno;
    if (got > 0) atomic_fetch_add_explicit(&bytesRead, got, memory_order_relaxed);
    note(READ, start, size); errno = saved; return got;
}
INTERPOSE(my_read, read);

static int my_mprotect(void *at, size_t size, int how)
{
    if (!atomic_load_explicit(&isOn, memory_order_relaxed)) return mprotect(at, size, how);
    double start = now(); int result = mprotect(at, size, how); int saved = errno;
    note(PROTECT, start, size); errno = saved; return result;
}
INTERPOSE(my_mprotect, mprotect);

// MARK: Metal


/// Times a method that takes up to four plain arguments and returns an object.
static void timeMethod(Class class, const char *name, int kind)
{
    SEL selector = sel_registerName(name);
    struct objc_method *method = class_getInstanceMethod(class, selector);
    if (!method) return;
    IMP original = method_getImplementation(method);
    // An object returned from a "new" method is the caller's to release, and is passed through untouched as a pointer.
    IMP timed = imp_implementationWithBlock(^void *(void *self, void *a, void *b, void *c, void *d) {
        double start = now();
        void *result = ((void *(*)(void *, SEL, void *, void *, void *, void *))original)(self, selector, a, b, c, d);
        note(kind, start, 0);
        return result;
    });
    if (!class_addMethod(class, selector, timed, method_getTypeEncoding(method))) method_setImplementation(method, timed);
}

static _Atomic double lastFrame;
static _Atomic uint64_t frameThread;
static _Atomic unsigned frames;
#define PACES 400
static _Atomic unsigned paces[PACES];   // how many frames took how long, in quarters of a millisecond

// MARK: When frames reach the screen
//
// The time between calls for the next drawable says how fast the game is drawing. What is seen is when each frame
// is put on the screen, which macOS reports for every drawable. With the recorder on, those times are gathered
// and the log gets a line a minute: the usual gap between frames, and the gaps the slowest few had.
//
// Asking macOS for those times is not free of effect: in Deadlock it held the game to the display's 120 a second
// where it had been drawing 135. So it is done only when asked for (a file named pace-shown beside Port's other
// settings), and the line a minute is otherwise made from the gaps between frames drawn.
static bool detailed, askShown;
static const char *counter;   // PORT_FPS_COUNTER: draw the frame rate into the game's frames (counter.m)
void startCounter(const char *options);
void countFrame(id drawable, double at, double gap);
static _Atomic double lastShown;
static _Atomic unsigned shown[PACES], dropped, drawn[PACES];

static void watchShown(void *drawable)
{
    static SEL add, when;
    if (!add) { when = sel_registerName("presentedTime"); add = sel_registerName("addPresentedHandler:"); }
    ((void (*)(id, SEL, void (^)(id)))objc_msgSend)((id)drawable, add, ^(id presented) {
        double at = ((double (*)(id, SEL))objc_msgSend)(presented, when) * 1000;
        if (at <= 0) { atomic_fetch_add(&dropped, 1); return; }    // never shown
        double gap = at - atomic_exchange(&lastShown, at);
        if (gap > 0 && gap < 5000) atomic_fetch_add(&shown[gap < PACES / 4 ? (int)(gap * 4) : PACES - 1], 1);
    });
}

/// The gap, in ms, that the given share of the frames kept within.
static double within(const unsigned *counts, unsigned all, double share)
{
    unsigned seen = 0;
    for (int i = 0; i < PACES; i++) if ((seen += counts[i]) >= all * share) return (i + 0.5) / 4;
    return PACES / 4;
}

static void reportPace(_Atomic unsigned *from, const char *what, unsigned lost)
{
    unsigned counts[PACES], all = 0;
    for (int i = 0; i < PACES; i++) all += counts[i] = atomic_exchange(&from[i], 0);
    if (all < 100) return;
    double mid = within(counts, all, 0.5);
    fprintf(stderr, "port pace: %u frames %s, usual gap %.2f ms (%.0f fps); 95%% within %.2f ms, 99%% within %.2f, 99.9%% within %.2f; over 25 ms: %u; not shown: %u\n",
            all, what, mid, 1000 / mid, within(counts, all, 0.95), within(counts, all, 0.99), within(counts, all, 0.999),
            ({ unsigned n = 0; for (int i = 100; i < PACES; i++) n += counts[i]; n; }), lost);
}

/// For the recorder and the counter both, whichever comes first.
void watchFrames(void)
{
    static atomic_flag watched = ATOMIC_FLAG_INIT;
    if (atomic_flag_test_and_set(&watched)) return;
    Class layer = objc_getClass("CAMetalLayer");
    SEL selector = sel_registerName("nextDrawable");
    struct objc_method *method = class_getInstanceMethod(layer, selector);
    if (!method) return;
    void *(*original)(void *, SEL) = (void *(*)(void *, SEL))method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^void *(void *self) {
        double start = now();
        void *result = original(self, selector);
        double end = now();
        if (detailed)   // who draws, and how long the wait was, matter only to the freeze reports
        {
            if (askShown && result) watchShown(result);
            noteUntil(DRAWABLE, start, end, 0);
            uint64_t thread = threadID();
            if (atomic_load_explicit(&frameThread, memory_order_relaxed) != thread) atomic_store(&frameThread, thread);
        }
        double took = end - atomic_exchange_explicit(&lastFrame, end, memory_order_relaxed);
        if (took >= 0 && took < 5000)
        {
            int pace = took < PACES / 4 ? (int)(took * 4) : PACES - 1;
            atomic_fetch_add(&paces[pace], 1);
            if (detailed) atomic_fetch_add(&drawn[pace], 1);
        }
        atomic_fetch_add(&frames, 1);
        if (counter) countFrame((id)result, end, took);
        return result;
    }));
}

static void timeMetal(void)
{
    id (*create)(void) = dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    Class device = create ? object_getClass(create()) : nil;
    if (!device) return;
    timeMethod(device, "newRenderPipelineStateWithDescriptor:error:", RENDER_PIPELINE);
    timeMethod(device, "newRenderPipelineStateWithDescriptor:options:reflection:error:", RENDER_PIPELINE);
    timeMethod(device, "newRenderPipelineStateWithMeshDescriptor:options:reflection:error:", RENDER_PIPELINE);
    timeMethod(device, "newComputePipelineStateWithFunction:error:", COMPUTE_PIPELINE);
    timeMethod(device, "newComputePipelineStateWithFunction:options:reflection:error:", COMPUTE_PIPELINE);
    timeMethod(device, "newComputePipelineStateWithDescriptor:options:reflection:error:", COMPUTE_PIPELINE);
    timeMethod(device, "newLibraryWithData:error:", LIBRARY);
    timeMethod(device, "newLibraryWithURL:error:", LIBRARY);
    timeMethod(device, "newTextureWithDescriptor:", TEXTURE);
    timeMethod(device, "newBufferWithLength:options:", BUFFER);
    timeMethod(device, "newHeapWithDescriptor:", HEAP);
    Class scaler = objc_getClass("MTLFXTemporalScalerDescriptor");
    if (scaler) timeMethod(scaler, "newTemporalScalerWithDevice:", METALFX);
}

// MARK: Watching

#define MOST 512
struct look { int n; uint64_t id[MOST]; double cpu[MOST]; bool running[MOST]; char name[MOST][28]; double at; long pageIns, faults; uint64_t disk, read; unsigned count[KINDS]; };

static void lookAround(struct look *look, bool withNames)
{
    thread_act_array_t list; mach_msg_type_number_t n;
    look->n = 0; look->at = now();
    for (int k = 0; k < KINDS; k++) look->count[k] = atomic_load(&count[k]);
    look->read = atomic_load(&bytesRead);
    struct rusage_info_v4 usage;
    if (!proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage)) { look->disk = usage.ri_diskio_bytesread; look->pageIns = usage.ri_pageins; }
    task_events_info_data_t events; mach_msg_type_number_t size = TASK_EVENTS_INFO_COUNT;
    if (!task_info(mach_task_self(), TASK_EVENTS_INFO, (task_info_t)&events, &size)) look->faults = events.faults;
    if (task_threads(mach_task_self(), &list, &n)) return;
    for (unsigned i = 0; i < n; i++)
    {
        thread_identifier_info_data_t who; mach_msg_type_number_t a = THREAD_IDENTIFIER_INFO_COUNT;
        thread_extended_info_data_t info; mach_msg_type_number_t b = THREAD_EXTENDED_INFO_COUNT;
        if (look->n < MOST && !thread_info(list[i], THREAD_IDENTIFIER_INFO, (thread_info_t)&who, &a) && !thread_info(list[i], THREAD_EXTENDED_INFO, (thread_info_t)&info, &b))
        {
            int k = look->n++;
            look->id[k] = who.thread_id;
            look->cpu[k] = (info.pth_user_time + info.pth_system_time) / 1e6;
            look->running[k] = info.pth_run_state == TH_STATE_RUNNING;
            if (withNames) strlcpy(look->name[k], info.pth_name, sizeof(look->name[k]));
        }
        mach_port_deallocate(mach_task_self(), list[i]);
    }
    vm_deallocate(mach_task_self(), (vm_address_t)list, n * sizeof(*list));
}

static void report(const struct look *before, const struct look *after, double from, double to)
{
    char line[2048]; int at = 0;
#define ADD(...) do { if (at < (int)sizeof(line)) at += snprintf(line + at, sizeof(line) - at, __VA_ARGS__); } while (0)
    uint64_t drawing = atomic_load(&frameThread);
    time_t t = time(NULL); struct tm tm; localtime_r(&t, &tm);
    ADD("port freeze: %02d:%02d:%02d %.0f ms |", tm.tm_hour, tm.tm_min, tm.tm_sec, to - from);

    double took[KINDS] = {0}, most[KINDS] = {0}, mine[KINDS] = {0}; int slow[KINDS] = {0};
    for (int i = 0; i < RING; i++)
    {
        struct call c = ring[i];
        if (!c.end || c.end < from || c.start > to) continue;
        double part = fmin(c.end, to) - fmax(c.start, from);
        slow[c.kind]++; took[c.kind] += part; most[c.kind] = fmax(most[c.kind], c.end - c.start);
        if (c.thread == drawing) mine[c.kind] += part;
    }
    for (int k = 0; k < KINDS; k++) if (slow[k]) ADD(" %s: %d slow, %.0f ms (longest %.0f, %.0f on the drawing thread);", names[k], slow[k], took[k], most[k], mine[k]);
    ADD(" in all"); for (int k = 0; k < KINDS; k++) if (after->count[k] != before->count[k]) ADD(" %u %s,", after->count[k] - before->count[k], names[k]);
    ADD(" read %.1f MB, from disk %.1f MB, page-ins %ld, faults %ld |", (after->read - before->read) / 1e6, (after->disk - before->disk) / 1e6, after->pageIns - before->pageIns, after->faults - before->faults);

    // the busiest threads, as a share of the part of the freeze that was watched
    double watched = after->at - before->at; bool used[MOST] = {0}; int shown = 0;
    for (int round = 0; round < 6; round++)
    {
        int best = -1; double share = 0;
        for (int i = 0; i < after->n; i++)
        {
            if (used[i]) continue;
            for (int j = 0; j < before->n; j++) if (before->id[j] == after->id[i]) { double s = (after->cpu[i] - before->cpu[j]) / watched; if (s > share) { share = s; best = i; } break; }
        }
        if (best < 0 || share < 0.1) break;
        used[best] = true; shown++;
        ADD(" %s%s %.0f%%,", after->name[best][0] ? after->name[best] : "unnamed", after->id[best] == drawing ? " (drawing)" : "", share * 100);
    }
    if (!shown) ADD(" no thread busy");
    for (int i = 0; i < after->n; i++) if (after->id[i] == drawing && !used[i]) ADD(" drawing thread (%s) was waiting", after->name[i]);
    fprintf(stderr, "%s\n", line);
#undef ADD
}

// detailed, above, is PORT_RECORD_FREEZES: time calls and say in the log what each freeze was
static char tallyFile[1024];   // PORT_SESSIONS/<app id>.txt: a line every 15 seconds, which Port rates the game by

/// The frame rate that all but the slowest hundredth of the frames since the last time kept up.
static double slowest(void)
{
    unsigned counts[PACES], all = 0, slower = 0;
    for (int i = 0; i < PACES; i++) all += counts[i] = atomic_exchange(&paces[i], 0);
    for (int i = PACES - 1; i > 0; i--) if ((slower += counts[i]) * 100 > all) return 1000 / ((i + 0.5) / 4);
    return 0;
}

/// "when it ended, seconds in front of you, frames, freezes, longest freeze in ms, slowest hundredth in fps, seconds
/// into the session when it began"
static void tally(double seconds, unsigned n, unsigned freezes, double longest, double began)
{
    double low = slowest();
    if (!tallyFile[0] || seconds < 8 || !n) return;
    FILE *file = fopen(tallyFile, "a"); if (!file) return;
    fprintf(file, "%ld %.1f %u %u %.0f %.0f %.0f\n", (long)time(NULL), seconds, n, freezes, longest, low, began);
    fclose(file);
}

static void *watch(void *unused)
{
    sigset_t all; sigfillset(&all); pthread_sigmask(SIG_BLOCK, &all, NULL);   // Wine's signals are for its own threads
    pthread_setname_np("Port freeze recorder");
    usleep(300000);   // the framework that brought us here is still loading
    @autoreleasepool { watchFrames(); if (detailed) timeMetal(); }
    atomic_store(&isOn, detailed);
    if (detailed) fprintf(stderr, "port freeze: recorder is on%s\n", objc_getClass("MTLFXTemporalScalerDescriptor") ? ", MetalFX too" : "");
    static struct look before, after;
    double cost = 0, away = 0, longest = 0; unsigned freezes = 0, lastFrames = 0; double lastReport = now();
    double began = lastReport, lastTally = began; unsigned tallied = 0, stops = 0;
    for (;;)
    {
        double last = atomic_load(&lastFrame), t = now();
        if (t - lastTally > 15000)
        {
            unsigned n = atomic_load(&frames);
            tally((t - lastTally - away) / 1000, n - tallied, stops, longest, (lastTally - began) / 1000);
            tallied = n; stops = 0; away = longest = 0; lastTally = t;
        }
        if (t - lastReport > 60000)
        {
            unsigned n = atomic_load(&frames);
            if (detailed && n != lastFrames) fprintf(stderr, "port freeze: in the last minute %u frames, %u freezes, %.1f ms spent looking\n", n - lastFrames, freezes, cost);
            static unsigned reads, protects; unsigned r = atomic_load(&count[READ]), p = atomic_load(&count[PROTECT]);
            if (detailed && n != lastFrames) fprintf(stderr, "port freeze: timed %u file reads and %u memory protection calls\n", r - reads, p - protects);
            reads = r; protects = p;
            if (detailed) reportPace(drawn, "drawn", 0);
            if (askShown) reportPace(shown, "shown", atomic_exchange(&dropped, 0));
            lastFrames = n; freezes = 0; cost = 0; lastReport = t;
        }
        // Asleep until the newest frame would be late: about 25 wake-ups a second while frames come, where a
        // fixed 8 ms was 125, and a freeze is noticed the moment it becomes one.
        if (!last || t - last < FREEZE_MS) { usleep((useconds_t)((last ? FREEZE_MS - (t - last) : FREEZE_MS) * 1000) + 500); continue; }
        if (detailed) lookAround(&before, false);
        cost += now() - t;
        while (atomic_load(&lastFrame) == last && now() - last < 5000) usleep(4000);
        double end = atomic_load(&lastFrame), s = now();
        if (end == last) { while (atomic_load(&lastFrame) == last) usleep(50000); away += now() - last; continue; }   // not a freeze: hidden, or loading
        if (detailed) { lookAround(&after, true); report(&before, &after, last, end); }
        longest = fmax(longest, end - last);
        cost += now() - s; freezes++; stops++;
    }
    return NULL;
}

static void imageAdded(const struct mach_header *header, intptr_t slide)
{
    static atomic_flag started = ATOMIC_FLAG_INIT, counting = ATOMIC_FLAG_INIT;
    Dl_info info;
    if (!dladdr(header, &info) || !info.dli_fname) return;
    bool direct3D = strstr(info.dli_fname, "D3DMetal.framework"), vulkan = strstr(info.dli_fname, "libMoltenVK.dylib");
    if (counter && (direct3D || vulkan) && !atomic_flag_test_and_set(&counting)) startCounter(counter);
    if (!direct3D || (!tallyFile[0] && !detailed) || atomic_flag_test_and_set(&started)) return;
    pthread_t thread; pthread_create(&thread, NULL, watch, NULL); pthread_detach(thread);
}

/// Called by identity.m, for games only.
void startRecorder(int game)
{
    const char *sessions = getenv("PORT_SESSIONS");
    if (sessions) snprintf(tallyFile, sizeof(tallyFile), "%s/%d.txt", sessions, game);
    detailed = getenv("PORT_RECORD_FREEZES") != NULL;
    const char *blur = getenv("PORT_MOTION_BLUR_FILE"), *slash = blur ? strrchr(blur, '/') : NULL;
    if (detailed && slash)
    {
        char file[1024]; snprintf(file, sizeof(file), "%.*s/pace-shown", (int)(slash - blur), blur);
        askShown = access(file, F_OK) == 0;
    }
    counter = getenv("PORT_FPS_COUNTER");
    if (!sessions && !detailed && !counter) return;
    mach_timebase_info_data_t base; mach_timebase_info(&base);
    toMs = (double)base.numer / base.denom / 1e6;
    _dyld_register_func_for_add_image(imageAdded);
}
