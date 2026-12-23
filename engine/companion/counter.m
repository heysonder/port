// Port's own frame rate counter: a small number in the top left corner of a game, and beside it, if asked for, a graph
// of the last frames. PORT_FPS_COUNTER turns it on: "1", or a list of "graph" and "small".
//
// It is drawn into the game's own frame just before that is presented. A layer over the game would be simpler, but
// then macOS has to put the two together for every frame, which can cost frame rate and add delay.
//
// Frames are presented in three ways, and each is watched:
//   - presentDrawable: on a command buffer (D3DMetal on Metal 3): the counter goes on the end of that buffer.
//   - signalDrawable: on a Metal 4 queue (D3DMetal 4, by default from macOS 27): a buffer of our own goes before it.
//   - present on the drawable alone (MoltenVK): a buffer of our own draws the counter and then presents the drawable.
//
// Everything slow is done on a thread of its own, and frames go without a counter until it is ready. If anything goes
// wrong the counter stays off and the game presents as it always did.
//
// Metal and the text frameworks aren't linked but found at run time: this file is loaded into every program the engine
// runs, and most of them never draw.
#import <CoreText/CoreText.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <unistd.h>

void watchFrames(void);   // recorder.m

#define COUNT_MS 1000.0     // how often the number changes; it is the average over that time
#define FOCUS_MS 450.0      // how long a digit that changed takes to come into focus, as pictures in Port do; 0 has it sharp at once
#define START_BLUR 0.13     // how blurred it starts, as a share of the font's size
#define SHADOW 0.30         // how strong the soft shadow behind the digits is, in the colour opposite to theirs; 0 for none
#define SHADOW_BLUR 0.35    // and how wide, as a share of the font's size
#define FADE_MS 200.0       // from white to dark and back
#define LOOK_MS 250.0       // how often the brightness behind it is measured
#define DARK_ABOVE 0.62     // text turns dark over a picture brighter than this,
#define WHITE_BELOW 0.45    // and white again under this
#define SLOW 1.5            // a frame that took this many times the usual is orange in the graph
#define BARS 40
#define MOST_QUADS (1 + 8 + BARS)
#define SIZES 64

static bool graph, small;
static _Atomic bool ready, broken;

// MARK: What is drawn

enum { DIGIT, SHADE, BAR, SLOW_BAR };
struct quad { float at[4]; float from, soft, kind; };   // where in pixels; where across the atlas; which of its rows, or between which two
struct look { float size[2]; float dark, white; int linear; float cell, shadow; };

/// The digits at one size, side by side: a row of them sharp, and under it more, each twice as blurred as the one
/// above. Red is the digit; green, in the first row, its shadow.
#define ROWS 4
struct atlas { id<MTLTexture> texture; int cell[2], pad; float advance; };

static const char *shader =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct Quad { packed_float4 at; float from, soft, kind; };\n"
    "struct Look { packed_float2 size; float dark, white; int linear; float cell, shadow; };\n"
    "struct V { float4 position [[position]]; float2 local; float from [[flat]]; float soft [[flat]]; float kind [[flat]]; };\n"
    "vertex V counter_vertex(uint v [[vertex_id]], uint i [[instance_id]], constant Quad *quads [[buffer(0)]], constant Look &look [[buffer(1)]]) {\n"
    "    constant Quad &q = quads[i]; float4 at = q.at; float2 corner = float2(v & 1, v >> 1), p = at.xy + corner * at.zw;\n"
    "    V out; out.position = float4(p.x / look.size.x * 2 - 1, 1 - p.y / look.size.y * 2, 0, 1);\n"
    "    out.local = corner * at.zw; out.from = q.from; out.soft = q.soft; out.kind = q.kind; return out;\n"
    "}\n"
    // Every format is taken to the same scale, near what the eye sees, with 1 for the white of ordinary windows.
    "static float3 seen(float3 c, constant Look &look) { c = max(c, 0.0); return (look.linear ? pow(c, 1 / 2.2) : c) / look.white; }\n"
    "static float3 stored(float3 c, constant Look &look) { c *= look.white; return look.linear ? pow(c, 2.2) : c; }\n"
    // The game's picture is read from the tile being drawn, which is allowed even when the drawable can't be read as a
    // texture, so the text can be blended the same way in every format and the brightness measured without a copy.
    "fragment float4 counter_fragment(V in [[stage_in]], float4 under [[color(0)]], constant Look &look [[buffer(1)]], texture2d<float> atlas [[texture(0)]]) {\n"
    "    float cover = 0.9; float3 text = mix(float3(1.0), float3(0.07), look.dark);\n"
    "    uint2 p = uint2(in.local + float2(in.from, 0));\n"
    "    if (in.kind == 0) {\n"
    "        uint2 row = uint2(0, uint(look.cell)); uint soft = uint(in.soft);\n"
    "        cover = mix(atlas.read(p + row * soft).r, atlas.read(p + row * min(soft + 1, atlas.get_height() / row.y - 1)).r, in.soft - float(soft));\n"
    "    } else if (in.kind == 1) {\n"
    "        cover = atlas.read(p).g * look.shadow; text = mix(float3(0.0), float3(1.0), look.dark);\n"
    "    } else if (in.kind == 3) text = mix(float3(1.0, 0.6, 0.1), float3(0.85, 0.35, 0.0), look.dark);\n"
    "    if (cover <= 0.0) return under;\n"
    "    float3 c = mix(seen(under.rgb, look), text, cover);\n"
    "    return float4(stored(c, look), under.a);\n"
    "}\n"
    "fragment void counter_measure(V in [[stage_in]], float4 under [[color(0)]], constant Look &look [[buffer(1)]], device atomic_uint *sum [[buffer(2)]]) {\n"
    "    float light = dot(min(seen(under.rgb, look), 1.0), float3(0.2126, 0.7152, 0.0722));\n"
    "    atomic_fetch_add_explicit(&sum[0], uint(light * 255 + 0.5), memory_order_relaxed);\n"
    "    atomic_fetch_add_explicit(&sum[1], 1, memory_order_relaxed);\n"
    "}\n";

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;      // for drawables presented by themselves
static id<MTLBuffer> sums;             // the brightness behind the counter: a sum, and how many pixels it is of
static _Atomic(struct atlas *) atlases[SIZES];   // by the height of a digit in pixels; made when first needed, and kept
static _Atomic bool wanted[SIZES];
static dispatch_semaphore_t work;

static const MTLPixelFormat formats[] = { MTLPixelFormatBGRA8Unorm, MTLPixelFormatBGRA8Unorm_sRGB, MTLPixelFormatRGBA16Float, MTLPixelFormatBGR10A2Unorm, MTLPixelFormatRGB10A2Unorm };
#define FORMATS (int)(sizeof(formats) / sizeof(*formats))
static id<MTLRenderPipelineState> drawing[FORMATS], measuring[FORMATS];

// MARK: The number and the frames

static _Atomic uint64_t number;        // the last number, the one before it, and when it changed (ms, 32 bits), as one value
static _Atomic double frameAt, usual;  // ms
static _Atomic float took[64];         // the last frames, for the graph
static _Atomic unsigned tookNext;
static _Atomic float white = 1;        // what an ordinary white is in this layer's colours

// Drawables handed out and not drawn on yet. One way of presenting calls another, and each drawable is taken off this
// list by the first, so none is drawn on twice.
#define FRESH 16
static _Atomic(void *) fresh[FRESH];
static _Atomic unsigned freshNext;

static bool claim(void *drawable)
{
    if (!drawable) return false;
    for (int i = 0; i < FRESH; i++) { void *expected = drawable; if (atomic_compare_exchange_strong(&fresh[i], &expected, NULL)) return true; }
    return false;
}

static _Atomic(void *) first;          // the first drawable, which the counter's own thread learns the device and classes from
static bool (*usesPQ)(CGColorSpaceRef);

/// Called by recorder.m for every drawable a game gets: when, and how long after the one before, in ms.
void countFrame(id<CAMetalDrawable> drawable, double at, double gap)
{
    static _Atomic unsigned frames; static _Atomic double since;
    if (!drawable || atomic_load_explicit(&broken, memory_order_relaxed)) return;
    if (!atomic_load_explicit(&first, memory_order_relaxed))
    {
        void *none = NULL;
        if (atomic_compare_exchange_strong(&first, &none, (void *)drawable)) { [drawable retain]; dispatch_semaphore_signal(work); }
    }
    for (int i = 0; i < FRESH; i++) { void *old = drawable; atomic_compare_exchange_strong(&fresh[i], &old, NULL); }   // handed out before and never presented
    atomic_store(&fresh[atomic_fetch_add(&freshNext, 1) % FRESH], (void *)drawable);

    atomic_store_explicit(&frameAt, at, memory_order_relaxed);
    if (gap > 0 && gap < 5000)
    {
        atomic_store_explicit(&took[atomic_fetch_add(&tookNext, 1) % 64], (float)gap, memory_order_relaxed);
        double u = atomic_load_explicit(&usual, memory_order_relaxed);
        atomic_store_explicit(&usual, u ? u + 0.05 * (fmin(gap, 2 * u) - u) : gap, memory_order_relaxed);
    }
    unsigned n = atomic_fetch_add(&frames, 1) + 1; double from = atomic_load(&since);
    if (from && at - from < COUNT_MS) return;
    atomic_store(&since, at); atomic_store(&frames, 0);
    if (!from) return;
    double rate = fmin(9999, n * 1000 / (at - from));
    uint64_t now = round(rate), before = atomic_load(&number) & 0xffff;
    if (fabs(rate - before) > 0.75) atomic_store(&number, (uint64_t)(uint32_t)(int64_t)at << 32 | before << 16 | now);   // not for less: a steady 120 would keep going to 119 and back
    CGColorSpaceRef space = drawable.layer.colorspace;
    atomic_store(&white, space && usesPQ && usesPQ(space) ? 0.58f : 1.0f);   // in HDR10, 1 is as bright as a screen could ever be
}

/// How dark the text is to be, from 0 to 1, and whether this frame is to measure the brightness behind it. What the
/// GPU summed up is read long after it was written, so nothing ever waits for it.
static float darkness(double at, int area, bool *measure)
{
    static _Atomic bool busy; static _Atomic float last;
    static bool dark, known, pending; static int streak, askedOf; static double flipped = -1e9, asked = -1e9;
    *measure = false;
    if (atomic_exchange(&busy, true)) return atomic_load(&last);
    if (at - asked >= LOOK_MS)
    {
        volatile uint32_t *sum = sums.contents;
        uint32_t pixels = sum[1], total = sum[0];
        if (pending && pixels >= (uint32_t)askedOf)
        {
            double light = total / 255.0 / pixels;
            bool want = light > (dark ? WHITE_BELOW : DARK_ABOVE);
            streak = want == dark ? 0 : streak + 1;
            if (streak == 2 || (streak && !known)) { dark = want; flipped = known ? at : -1e9; streak = 0; }   // twice, so a flash changes nothing
            known = true; pending = false;
        }
        if (!pending || at - asked > 2000)   // a frame that was never sent off leaves its sum short
        {
            sum[0] = sum[1] = 0;
            pending = *measure = true; asked = at; askedOf = area;
        }
    }
    float along = fmin(1, fmax(0, (at - flipped) / FADE_MS)), result = dark ? along : 1 - along;
    atomic_store(&last, result);
    atomic_store(&busy, false);
    return result;
}

/// The row of the atlas for a blur, as a share of the widest. What lies between two rows is a mix of them, by the square
/// of the blur, which is what adds up when blurs are combined.
static float rowFor(double blur)
{
    double above = 0;
    for (int i = 1; i < ROWS; i++)
    {
        double here = pow(2, i - (ROWS - 1));
        if (blur <= here) return i - 1 + (blur * blur - above * above) / (here * here - above * above);
        above = here;
    }
    return ROWS - 1;
}

/// SwiftUI's easeOut, the curve (0, 0, 0.58, 1), which pictures in Port come into focus by.
static double eased(double x)
{
    double low = 0, high = 1, t = 0.5;
    for (int i = 0; i < 16; i++, t = (low + high) / 2) if (3 * (1 - t) * t * t * 0.58 + t * t * t < x) low = t; else high = t;
    return 3 * (1 - t) * t * t + t * t * t;
}

struct drawing { struct quad quads[MOST_QUADS]; struct look look; int count, width, height, format; struct atlas *atlas; bool measure; };

/// Lays out the counter for a frame. The first quad is the area the brightness is measured in.
static bool arrange(struct drawing *d, id<MTLTexture> texture)
{
    uint64_t packed = atomic_load(&number); int now = packed & 0xffff, before = packed >> 16 & 0xffff;
    if (!now || !texture || texture.device != device || texture.sampleCount != 1 || !(texture.usage & MTLTextureUsageRenderTarget)) return false;
    MTLPixelFormat format = texture.pixelFormat;
    for (d->format = 0; d->format < FORMATS && formats[d->format] != format; d->format++);
    if (d->format == FORMATS || !drawing[d->format] || !measuring[d->format]) return false;

    int across = (int)texture.width, down = (int)texture.height;
    int size = (int)fmin(SIZES - 1, fmax(small ? 7 : 9, round(down * 0.012 * (small ? 0.75 : 1))));
    struct atlas *a = d->atlas = atomic_load(&atlases[size]);
    if (!a) { if (!atomic_exchange(&wanted[size], true)) dispatch_semaphore_signal(work); return false; }

    double at = atomic_load(&frameAt), moved = (uint32_t)((uint32_t)(int64_t)at - (uint32_t)(packed >> 32));
    float soft = FOCUS_MS > 0 && moved < FOCUS_MS ? rowFor(1 - eased(moved / FOCUS_MS)) : 0;
    char digits[8], old[8]; int n = snprintf(digits, sizeof(digits), "%d", now);
    bool all = snprintf(old, sizeof(old), "%d", before) != n || !before;

    // A digit that changed is there at once, blurred, and comes into focus: all of them when there are more or fewer
    // than before. The shadows go first, so that none falls on the digit beside it.
    int margin = (int)fmax(6, round(size * 0.8)), count = 1;
    for (int kind = SHADOW > 0 ? SHADE : DIGIT; kind >= DIGIT; kind--) for (int i = 0; i < n; i++)
    {
        bool changed = all || old[i] != digits[i];
        d->quads[count++] = (struct quad){ { margin + i * a->advance - a->pad, margin - a->pad, a->cell[0], a->cell[1] }, (digits[i] - '0') * a->cell[0], changed ? soft : 0, kind };
    }
    int right = margin + n * a->advance;
    if (graph)
    {
        int wide = (int)fmax(1, round(size * 0.09)), apart = (int)fmax(1, round(size * 0.06)), x = margin + (n < 3 ? 3 : n) * a->advance + (int)round(size * 0.6);
        unsigned next = atomic_load(&tookNext); double u = atomic_load(&usual);
        for (int i = 0; i < BARS; i++, x += wide + apart)
        {
            float t = atomic_load_explicit(&took[(next - BARS + i) % 64], memory_order_relaxed);
            if (!t || !u) continue;
            int tall = (int)fmax(1, round(size * fmin(1, t / (3 * u))));   // the usual frame is a third of the way up
            d->quads[count++] = (struct quad){ { x, margin + size - tall, wide, tall }, 0, 0, t > SLOW * u ? SLOW_BAR : BAR };
        }
        right = x;
    }
    d->count = count; d->width = right + a->pad; d->height = margin + size + a->pad;
    if (d->width > across || d->height > down) return false;
    d->quads[0] = (struct quad){ { margin, margin, right - margin, size } };
    d->look = (struct look){ { d->width, d->height }, 0, atomic_load(&white), format == MTLPixelFormatBGRA8Unorm_sRGB || format == MTLPixelFormatRGBA16Float, a->cell[1] };
    d->look.dark = darkness(at, (right - margin) * size, &d->measure);
    d->look.shadow = SHADOW * (1 + d->look.dark / 6);   // a light one shows less
    return true;
}

static void giveUp(const char *why)
{
    if (!atomic_exchange(&broken, true)) fprintf(stderr, "port counter: off: %s\n", why);
}

/// The pass covers only the corner (renderTargetWidth), so the rest of the frame is neither loaded nor stored again.
static bool drawOn(id<MTLCommandBuffer> buffer, id<CAMetalDrawable> drawable)
{
    static Class passes; if (!passes) passes = objc_getClass("MTLRenderPassDescriptor");
    id<MTLRenderCommandEncoder> encoder = nil; bool done = false;
    @autoreleasepool {
        @try {
            struct drawing d; id<MTLTexture> texture = drawable.texture;
            if (!arrange(&d, texture)) return false;
            MTLRenderPassDescriptor *pass = [passes renderPassDescriptor];
            pass.colorAttachments[0].texture = texture;
            pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
            pass.colorAttachments[0].storeAction = MTLStoreActionStore;
            pass.renderTargetWidth = d.width; pass.renderTargetHeight = d.height;
            encoder = [buffer renderCommandEncoderWithDescriptor:pass];
            if (!encoder) return false;
            [encoder setViewport:(MTLViewport){ 0, 0, d.width, d.height, 0, 1 }];
            [encoder setVertexBytes:d.quads length:d.count * sizeof(struct quad) atIndex:0];
            [encoder setVertexBytes:&d.look length:sizeof(d.look) atIndex:1];
            [encoder setFragmentBytes:&d.look length:sizeof(d.look) atIndex:1];
            if (d.measure)
            {
                [encoder setRenderPipelineState:measuring[d.format]];
                [encoder setFragmentBuffer:sums offset:0 atIndex:2];
                [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
            }
            [encoder setRenderPipelineState:drawing[d.format]];
            [encoder setFragmentTexture:d.atlas->texture atIndex:0];
            [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:d.count - 1 baseInstance:1];
            [encoder endEncoding];
            done = true;
        } @catch (id problem) {
            giveUp([[problem description] UTF8String]);
            @try { [encoder endEncoding]; } @catch (id again) {}
        }
    }
    return done;
}

// MARK: Metal 4

// A Metal 4 buffer's memory is the caller's to keep until the GPU is done with it, so there are a few sets in turn, each
// with an event that says how far the GPU got. Should all be in use, that frame goes without a counter.
#define SETS 8
struct set { id allocator, buffer, table; id<MTLBuffer> data; id<MTLSharedEvent> event; uint64_t value; _Atomic bool busy; };
static struct set sets[SETS];
static bool metal4;
static id<MTLResidencySet> resident API_AVAILABLE(macos(15.0));   // what the GPU may touch: nothing is worked out for us here

API_AVAILABLE(macos(26.0)) static bool prepareMetal4(void)
{
    MTLResidencySetDescriptor *about = [[objc_getClass("MTLResidencySetDescriptor") new] autorelease];
    resident = [device newResidencySetWithDescriptor:about error:NULL];
    [resident addAllocation:sums];
    MTL4ArgumentTableDescriptor *bindings = [[objc_getClass("MTL4ArgumentTableDescriptor") new] autorelease];
    bindings.maxBufferBindCount = 3; bindings.maxTextureBindCount = 1;
    for (int i = 0; i < SETS; i++)
    {
        struct set *s = &sets[i];
        s->allocator = [device newCommandAllocator]; s->buffer = [device newCommandBuffer]; s->event = [device newSharedEvent];
        s->table = [device newArgumentTableWithDescriptor:bindings error:NULL];
        s->data = [device newBufferWithLength:MOST_QUADS * sizeof(struct quad) + 256 options:MTLResourceStorageModeShared];
        if (!s->allocator || !s->buffer || !s->event || !s->table || !s->data) return false;
        [resident addAllocation:s->data];
        [s->table setAddress:s->data.gpuAddress + 256 atIndex:0];
        [s->table setAddress:s->data.gpuAddress atIndex:1];
        [s->table setAddress:sums.gpuAddress atIndex:2];
    }
    [resident commit];
    return resident != nil;
}

API_AVAILABLE(macos(26.0)) static void drawOnQueue(id<MTL4CommandQueue> on, id<CAMetalDrawable> drawable)
{
    static Class passes; if (!passes) passes = objc_getClass("MTL4RenderPassDescriptor");
    struct set *s = NULL;
    for (int i = 0; i < SETS && !s; i++)
    {
        if (atomic_exchange(&sets[i].busy, true)) continue;
        if (sets[i].event.signaledValue >= sets[i].value) s = &sets[i]; else atomic_store(&sets[i].busy, false);
    }
    if (!s) return;
    @autoreleasepool {
        @try {
            struct drawing d; id<MTLTexture> texture = drawable.texture;
            if (arrange(&d, texture))
            {
                memcpy(s->data.contents, &d.look, sizeof(d.look));
                memcpy((char *)s->data.contents + 256, d.quads, d.count * sizeof(struct quad));
                id<MTL4ArgumentTable> table = s->table; id<MTL4CommandBuffer> buffer = s->buffer;
                [table setTexture:d.atlas->texture.gpuResourceID atIndex:0];
                [s->allocator reset];
                [buffer beginCommandBufferWithAllocator:s->allocator];
                [buffer useResidencySet:resident];
                [buffer useResidencySet:drawable.layer.residencySet];
                MTL4RenderPassDescriptor *pass = [[passes new] autorelease];
                pass.colorAttachments[0].texture = texture;
                pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
                pass.colorAttachments[0].storeAction = MTLStoreActionStore;
                pass.renderTargetWidth = d.width; pass.renderTargetHeight = d.height;
                id<MTL4RenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
                // Nor is any order kept: the game's last pass has to be waited for by name.
                [encoder barrierAfterQueueStages:MTLStageFragment beforeStages:MTLStageFragment visibilityOptions:MTL4VisibilityOptionDevice];
                [encoder setViewport:(MTLViewport){ 0, 0, d.width, d.height, 0, 1 }];
                [encoder setArgumentTable:table atStages:MTLRenderStageVertex | MTLRenderStageFragment];
                if (d.measure)
                {
                    [encoder setRenderPipelineState:measuring[d.format]];
                    [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
                }
                [encoder setRenderPipelineState:drawing[d.format]];
                [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:d.count - 1 baseInstance:1];
                [encoder endEncoding];
                [buffer endCommandBuffer];
                [on commit:&buffer count:1];
                [on signalEvent:s->event value:++s->value];
            }
        } @catch (id problem) { giveUp([[problem description] UTF8String]); }
    }
    atomic_store(&s->busy, false);
}

// MARK: Where frames are presented

static bool mayDraw(id drawable) { return atomic_load(&ready) && claim(drawable) && !atomic_load(&broken); }

static void (*bufferPresent)(id, SEL, id), (*bufferPresentAt)(id, SEL, id, double), (*bufferPresentAfter)(id, SEL, id, double);
static void onBufferPresent(id self, SEL name, id drawable) { if (mayDraw(drawable)) drawOn(self, drawable); bufferPresent(self, name, drawable); }
static void onBufferPresentAt(id self, SEL name, id drawable, double t) { if (mayDraw(drawable)) drawOn(self, drawable); bufferPresentAt(self, name, drawable, t); }
static void onBufferPresentAfter(id self, SEL name, id drawable, double t) { if (mayDraw(drawable)) drawOn(self, drawable); bufferPresentAfter(self, name, drawable, t); }

// A drawable presented by itself waits only for work the GPU has already been given. So the present goes along with the
// counter's buffer, which does it once that is so, and the game's thread isn't held up. The buffer is on another queue
// than the game's, so it comes after the game's work only if that has been scheduled, as it has when MoltenVK presents.
static void (*drawablePresent)(id, SEL), (*drawablePresentAt)(id, SEL, double), (*drawablePresentAfter)(id, SEL, double);
static id<MTLCommandBuffer> drawnAlone(id drawable)
{
    if (!mayDraw(drawable)) return nil;
    id<MTLCommandBuffer> buffer = [queue commandBuffer];
    return buffer && drawOn(buffer, drawable) ? buffer : nil;
}
static void onPresent(id self, SEL name)
{
    @autoreleasepool {
        id<MTLCommandBuffer> buffer = drawnAlone(self);
        if (buffer) { [buffer presentDrawable:self]; [buffer commit]; } else drawablePresent(self, name);
    }
}
static void onPresentAt(id self, SEL name, double t)
{
    @autoreleasepool {
        id<MTLCommandBuffer> buffer = drawnAlone(self);
        if (buffer) { [buffer presentDrawable:self atTime:t]; [buffer commit]; } else drawablePresentAt(self, name, t);
    }
}
static void onPresentAfter(id self, SEL name, double t)
{
    @autoreleasepool {
        id<MTLCommandBuffer> buffer = drawnAlone(self);
        if (buffer) { [buffer presentDrawable:self afterMinimumDuration:t]; [buffer commit]; } else drawablePresentAfter(self, name, t);
    }
}

static void (*queueSignal)(id, SEL, id);
static void onSignal(id self, SEL name, id drawable)
{
    // Taken off the list even when it can't be drawn on: the present that follows is too late for a buffer of our own.
    if (@available(macOS 26.0, *)) if (mayDraw(drawable) && metal4) drawOnQueue(self, drawable);
    queueSignal(self, name, drawable);
}

static void watchMethod(Class class, const char *name, void *mine, void *original)
{
    struct objc_method *method = class_getInstanceMethod(class, sel_registerName(name));
    if (!method) return;
    *(IMP *)original = method_getImplementation(method);   // before the change: the game may be presenting right now
    method_setImplementation(method, (IMP)mine);
}

// MARK: Getting ready

#define FIND(name) __typeof__(name) *find_##name = (__typeof__(name) *)dlsym(RTLD_DEFAULT, #name); if (!find_##name) return NULL

/// Digits are far enough apart in the atlas that none reaches the next one's cell.
static bool blurred(const uint8_t *from, uint8_t *to, int row, int h, double sigma)
{
    int r = (int)ceil(3 * sigma); double weights[2 * r + 1], all = 0;
    float *half = malloc(row * h * sizeof(float));
    if (!half) return false;
    for (int i = -r; i <= r; i++) all += weights[i + r] = exp(-i * i / fmax(1e-9, 2 * sigma * sigma));
    for (int y = 0; y < h; y++) for (int x = 0; x < row; x++)
    {
        double sum = 0;
        for (int i = -r; i <= r; i++) if (x + i >= 0 && x + i < row) sum += weights[i + r] * from[y * row + x + i];
        half[y * row + x] = sum / all;
    }
    for (int y = 0; y < h; y++) for (int x = 0; x < row; x++)
    {
        double sum = 0;
        for (int i = -r; i <= r; i++) if (y + i >= 0 && y + i < h) sum += weights[i + r] * half[(y + i) * row + x];
        to[y * row + x] = (uint8_t)fmin(255, sum / all + 0.5);
    }
    free(half);
    return true;
}

/// Draws the ten digits, so many pixels tall, with blurred copies of them and their shadows.
static struct atlas *makeAtlas(int size)
{
    dlopen("/System/Library/Frameworks/CoreText.framework/CoreText", RTLD_LAZY);
    FIND(CTLineCreateWithAttributedString); FIND(CTLineDraw); FIND(CTLineGetTypographicBounds);
    FIND(CGColorSpaceCreateDeviceGray); FIND(CGColorSpaceRelease); FIND(CGBitmapContextCreate); FIND(CGContextRelease);
    FIND(CGContextSetGrayFillColor); FIND(CGContextSetTextPosition); FIND(CGContextSetShouldSmoothFonts);
    Class fonts = objc_getClass("NSFont"); SEL make = sel_registerName("monospacedDigitSystemFontOfSize:weight:"), capital = sel_registerName("capHeight");
    if (![fonts respondsToSelector:make]) return NULL;
    id (*font)(id, SEL, double, double) = (id (*)(id, SEL, double, double))[fonts methodForSelector:make];
    id big = font(fonts, make, 100, 0.3);   // 0.3 is semibold
    double tall = ((double (*)(id, SEL))[big methodForSelector:capital])(big, capital);
    id right = tall > 0 ? font(fonts, make, 100 * size / tall, 0.3) : nil;
    if (!right) return NULL;

    CTLineRef lines[10]; double advance = 0;
    for (int i = 0; i < 10; i++)
    {
        NSDictionary *how = @{ @"NSFont": right, @"CTForegroundColorFromContext": @YES };
        NSAttributedString *text = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%d", i] attributes:how] autorelease];
        lines[i] = find_CTLineCreateWithAttributedString((CFAttributedStringRef)text);
        if (!lines[i]) return NULL;
        advance = fmax(advance, find_CTLineGetTypographicBounds(lines[i], NULL, NULL, NULL));
    }
    double points = 100 * size / tall; int pad = (int)ceil(3 * points * fmax(START_BLUR, SHADOW_BLUR)) + 2;
    int w = (int)ceil(advance) + 2 * pad, h = size + 2 * pad, row = w * 10;
    uint8_t *fill = calloc(row, h), *copy = calloc(row, h), *both = calloc(row * 2, h * ROWS);
    CGColorSpaceRef gray = find_CGColorSpaceCreateDeviceGray();
    CGContextRef context = fill && copy && both ? find_CGBitmapContextCreate(fill, row, h, 8, row, gray, (CGBitmapInfo)kCGImageAlphaNone) : NULL;
    if (context)
    {
        find_CGContextSetShouldSmoothFonts(context, false);
        find_CGContextSetGrayFillColor(context, 1, 1);
        for (int i = 0; i < 10; i++) { find_CGContextSetTextPosition(context, i * w + pad, pad); find_CTLineDraw(lines[i], context); }
        find_CGContextRelease(context);
    }
    bool made = context && blurred(fill, copy, row, h, points * SHADOW_BLUR);
    for (int k = 0; k < row * h && made; k++) { both[k * 2] = fill[k]; both[k * 2 + 1] = copy[k]; }
    for (int i = 1; i < ROWS && made; i++)
    {
        made = blurred(fill, copy, row, h, points * START_BLUR * pow(2, i - (ROWS - 1)));
        for (int k = 0; k < row * h; k++) both[(row * h * i + k) * 2] = copy[k];
    }
    find_CGColorSpaceRelease(gray);
    for (int i = 0; i < 10; i++) CFRelease(lines[i]);

    MTLTextureDescriptor *about = [objc_getClass("MTLTextureDescriptor") texture2DDescriptorWithPixelFormat:MTLPixelFormatRG8Unorm width:row height:h * ROWS mipmapped:NO];
    id<MTLTexture> texture = made ? [device newTextureWithDescriptor:about] : nil;
    [texture replaceRegion:MTLRegionMake2D(0, 0, row, h * ROWS) mipmapLevel:0 withBytes:both bytesPerRow:row * 2];
    free(fill); free(copy); free(both);
    if (!texture) return NULL;
    struct atlas *a = malloc(sizeof(*a));
    *a = (struct atlas){ texture, { w, h }, pad, (float)ceil(advance) };
    if (@available(macOS 15.0, *)) { [resident addAllocation:texture]; [resident commit]; }
    return a;
}

/// Returns what went wrong, or NULL.
static const char *prepare(id<CAMetalDrawable> drawable)
{
    device = [drawable.texture.device retain];
    usesPQ = dlsym(RTLD_DEFAULT, "CGColorSpaceUsesITUR_2100TF");
    queue = [device newCommandQueue];
    sums = [device newBufferWithLength:8 options:MTLResourceStorageModeShared];
    if (!queue || !sums) return "no command queue";
    NSError *error = nil;
    id<MTLLibrary> library = [[device newLibraryWithSource:[NSString stringWithUTF8String:shader] options:nil error:&error] autorelease];
    if (!library) return error.localizedDescription.UTF8String;
    bool any = false;
    for (int i = 0; i < FORMATS; i++) for (int k = 0; k < 2; k++)
    {
        MTLRenderPipelineDescriptor *about = [[objc_getClass("MTLRenderPipelineDescriptor") new] autorelease];
        about.vertexFunction = [[library newFunctionWithName:@"counter_vertex"] autorelease];
        about.fragmentFunction = [[library newFunctionWithName:k ? @"counter_measure" : @"counter_fragment"] autorelease];
        about.colorAttachments[0].pixelFormat = formats[i];
        id state = [device newRenderPipelineStateWithDescriptor:about error:&error];
        if (state) any = true;
        if (k) measuring[i] = state; else drawing[i] = state;
    }
    if (!any) return error.localizedDescription.UTF8String;

    Class buffers = object_getClass([queue commandBuffer]), drawables = object_getClass(drawable), queues = nil;
    if (@available(macOS 26.0, *)) if ([device supportsFamily:MTLGPUFamilyMetal4])
    {
        metal4 = prepareMetal4();
        queues = object_getClass([[device newMTL4CommandQueue] autorelease]);
    }
    if (queues) watchMethod(queues, "signalDrawable:", onSignal, &queueSignal);
    watchMethod(buffers, "presentDrawable:", onBufferPresent, &bufferPresent);
    watchMethod(buffers, "presentDrawable:atTime:", onBufferPresentAt, &bufferPresentAt);
    watchMethod(buffers, "presentDrawable:afterMinimumDuration:", onBufferPresentAfter, &bufferPresentAfter);
    watchMethod(drawables, "present", onPresent, &drawablePresent);
    watchMethod(drawables, "presentAtTime:", onPresentAt, &drawablePresentAt);
    watchMethod(drawables, "presentAfterMinimumDuration:", onPresentAfter, &drawablePresentAfter);
    return NULL;
}

static void *serve(void *unused)
{
    sigset_t all; sigfillset(&all); pthread_sigmask(SIG_BLOCK, &all, NULL);   // Wine's signals are for its own threads
    pthread_setname_np("Port frame counter");
    pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0);
    usleep(300000);   // the framework that brought us here is still loading
    @autoreleasepool { watchFrames(); }
    dispatch_semaphore_wait(work, DISPATCH_TIME_FOREVER);   // until the first drawable, which may be never
    @autoreleasepool {
        id<CAMetalDrawable> drawable = (id)atomic_load(&first);
        @try { const char *problem = prepare(drawable); if (problem) giveUp(problem); }
        @catch (id problem) { giveUp([[problem description] UTF8String]); }
        [drawable release];
    }
    if (atomic_load(&broken)) return NULL;
    atomic_store(&ready, true);
    for (;;)
    {
        for (int i = 0; i < SIZES; i++) if (atomic_load(&wanted[i]) && !atomic_load(&atlases[i])) @autoreleasepool
        {
            struct atlas *made = NULL;
            @try { made = makeAtlas(i); } @catch (id problem) {}
            if (!made) { giveUp("the digits couldn't be drawn"); return NULL; }
            atomic_store(&atlases[i], made);
        }
        dispatch_semaphore_wait(work, DISPATCH_TIME_FOREVER);
    }
}

/// Called by recorder.m, once, when the graphics a game draws with come in.
void startCounter(const char *options)
{
    graph = strstr(options, "graph") != NULL; small = strstr(options, "small") != NULL;
    work = dispatch_semaphore_create(0);
    pthread_t thread;
    if (work && !pthread_create(&thread, NULL, serve, NULL)) pthread_detach(thread);
}
