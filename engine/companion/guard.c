// Keeps a game from crashing Direct3D with a request that Windows would simply refuse.
//
// Black Myth: Wukong's benchmark asks for a compute pipeline that has no shader. Direct3D on Windows answers that
// with E_INVALIDARG and the game carries on; D3DMetal 4.0 beta 4 looks the missing shader up, gets nothing, and reads
// through it. scripts/dev/d3dbad.c sends thirty requests of that kind and ten of them end the program the same way:
// a shader that is missing or isn't one, a root signature that isn't one, a texture in a format that doesn't exist.
// Those are answered here the way Windows answers them, before D3DMetal sees them.
//
// The functions are inside D3DMetal, where nothing calls them by name, so the first four instructions of each are
// swapped for a jump to this file. That is only done to a function whose four are the ones written here: a D3DMetal
// that differs is left alone. Apple silicon's own code only, which is what Iridium 27 runs.
#if defined(__arm64__)
#include <dlfcn.h>
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define REFUSED ((long)(int)0x80070057)   // E_INVALIDARG

// What a guarded function began with, and the rest of it. `name##Whole` runs the four instructions and goes on.
#define GUARDED(name, a, b, c, d) \
    __attribute__((visibility("hidden"))) void *name##Rest; \
    static const uint32_t name##Start[4] = { a, b, c, d }; \
    __attribute__((naked)) static void name##Whole(void) { \
        __asm__(".long " #a "\n .long " #b "\n .long " #c "\n .long " #d "\n" \
                "adrp x16, _" #name "Rest@PAGE\n ldr x16, [x16, _" #name "Rest@PAGEOFF]\n br x16\n"); }

GUARDED(compute,    0xd10203ff, 0xf9001bf2, 0xa9045ff8, 0xa90557f6)
GUARDED(graphics,   0xf81a0ff2, 0xa9016ffc, 0xa9025ff8, 0xa90357f6)
GUARDED(stream,     0xf81b0ff2, 0xa9015ff8, 0xa90257f6, 0xa9034ff4)
GUARDED(signature,  0xf81b0ff2, 0xa9015ff8, 0xa90257f6, 0xa9034ff4)
GUARDED(committed,  0xd10203ff, 0xa9026ffc, 0xa90367fa, 0xa9045ff8)
GUARDED(placed,     0xd10303ff, 0xa9066ffc, 0xa90767fa, 0xa9085ff8)

/// Whether these bytes can't be a shader or a root signature: both come in a "DXBC" container that says how long it is.
static int notAContainer(const void *bytes, uint64_t length)
{
    uint32_t said;
    if (!bytes || length < 32 || memcmp(bytes, "DXBC", 4)) return 1;
    memcpy(&said, (const char *)bytes + 24, sizeof(said));
    return said > length;
}

/// A D3D12_SHADER_BYTECODE that is filled in with something that isn't a shader. One left empty means "no such stage".
static int badShader(const uint64_t *code) { return (code[0] || code[1]) && notAContainer((const void *)code[0], code[1]); }

// D3D12_COMPUTE_PIPELINE_STATE_DESC starts with the root signature, then the shader. A compute pipeline must have one.
static long createCompute(void *device, const uint64_t *request, const void *kind, void **made)
{
    if (request && notAContainer((const void *)request[1], request[2])) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, const void *, const void *, void **))computeWhole)(device, request, kind, made);
}

// D3D12_GRAPHICS_PIPELINE_STATE_DESC starts with the root signature, then five shaders.
static long createGraphics(void *device, const uint64_t *request, const void *kind, void **made)
{
    for (int stage = 0; request && stage < 5; stage++)
        if (badShader(request + 1 + 2 * stage)) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, const void *, const void *, void **))graphicsWhole)(device, request, kind, made);
}

// A pipeline given as a stream: one part after another, each a number saying what it is and then the thing itself,
// every part starting on a multiple of eight bytes. The table has the length of each part that Direct3D defines;
// at a part it doesn't know, the looking stops and D3DMetal gets the request as it is.
//                                   root  six shaders             output blend mask raster depth layout cut topology targets
static const uint16_t partLength[] = { 16, 24, 24, 24, 24, 24, 24, 40,    336,  8,   48,    56,   24,    8,  8,       40,
//                                   depth format  samples nodes cached flags depth1 views  -  two more shaders
                                       8,            16,     8,    24,    8,    64,    32,  0, 24, 24 };
static long createFromStream(void *device, const uint64_t *request, const void *kind, void **made)
{
    const char *parts = request ? (const char *)request[1] : NULL; uint64_t length = request ? request[0] : 0, at = 0;
    int bad = request && (!parts || !length);
    while (!bad && parts && at + 8 <= length)
    {
        uint32_t part; memcpy(&part, parts + at, sizeof(part));
        if (part >= sizeof(partLength) / sizeof(partLength[0]) || !partLength[part] || at + partLength[part] > length) break;
        if (partLength[part] == 24 && part != 12 && part != 19)   // a shader: 12 is the input layout, 19 a cached pipeline
        {
            uint64_t code[2]; memcpy(code, parts + at + 8, sizeof(code));
            bad = badShader(code);
        }
        at += partLength[part];
    }
    if (bad) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, const void *, const void *, void **))streamWhole)(device, request, kind, made);
}

static long createSignature(void *device, unsigned nodes, const void *bytes, uint64_t length, const void *kind, void **made)
{
    if (notAContainer(bytes, length)) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, unsigned, const void *, uint64_t, const void *, void **))signatureWhole)(device, nodes, bytes, length, kind, made);
}

/// A D3D12_RESOURCE_DESC whose format is past the last one Direct3D has, DXGI_FORMAT_A4B4G4R4_UNORM.
/// The format comes after the kind, the alignment, the width, the height, the depth and the number of mip levels.
static int badFormat(const void *resource)
{
    uint32_t format;
    if (!resource) return 0;
    memcpy(&format, (const char *)resource + 32, sizeof(format));
    return format > 191;
}

// Every way of making a committed or a placed resource ends in one of these two, which take the request and two
// things of D3DMetal's own.
static long createCommitted(void *device, const void *heap, int flags, const void *resource, int state, const void *clear, const void *kind, void **made, unsigned count, const void *formats)
{
    if (badFormat(resource)) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, const void *, int, const void *, int, const void *, const void *, void **, unsigned, const void *))committedWhole)(device, heap, flags, resource, state, clear, kind, made, count, formats);
}

static long createPlaced(void *device, void *heap, uint64_t offset, const void *resource, int state, const void *clear, const void *kind, void **made, unsigned count, const void *formats)
{
    if (badFormat(resource)) { if (made) *made = NULL; return REFUSED; }
    return ((long (*)(void *, void *, uint64_t, const void *, int, const void *, const void *, void **, unsigned, const void *))placedWhole)(device, heap, offset, resource, state, clear, kind, made, count, formats);
}

#define DEVICE "_ZN11D3D12Device"
static const struct { const char *name; const uint32_t *start; void **rest; void *guard; } guards[] = {
    { DEVICE "26CreateComputePipelineStateEPK33D3D12_COMPUTE_PIPELINE_STATE_DESCRK5_GUIDPPv", computeStart, &computeRest, createCompute },
    { DEVICE "27CreateGraphicsPipelineStateEPK34D3D12_GRAPHICS_PIPELINE_STATE_DESCRK5_GUIDPPv", graphicsStart, &graphicsRest, createGraphics },
    { DEVICE "19CreatePipelineStateEPK32D3D12_PIPELINE_STATE_STREAM_DESCRK5_GUIDPPv", streamStart, &streamRest, createFromStream },
    { DEVICE "19CreateRootSignatureEjPKvmRK5_GUIDPPv", signatureStart, &signatureRest, createSignature },
    { DEVICE "27CreateCommittedResourceCoreEPK21D3D12_HEAP_PROPERTIES16D3D12_HEAP_FLAGSPK19D3D12_RESOURCE_DESC21D3D12_RESOURCE_STATESPK17D3D12_CLEAR_VALUERK5_GUIDPPvjPK11DXGI_FORMAT", committedStart, &committedRest, createCommitted },
    { DEVICE "24CreatePlacedResourceCoreEP10ID3D12HeapyPK19D3D12_RESOURCE_DESC21D3D12_RESOURCE_STATESPK17D3D12_CLEAR_VALUERK5_GUIDPPvjPK11DXGI_FORMAT", placedStart, &placedRest, createPlaced },
};

/// Puts a jump to `guard` where the function at `at` begins. A changed copy of its page takes the page's place in one
/// step, so no thread ever finds the page unreadable.
static void guardFunction(uint32_t *at, void *guard)
{
    uint32_t jump[4] = { 0x58000050, 0xd61f0200 };   // ldr x16, the address that follows; br x16
    vm_address_t page = (vm_address_t)at & ~(vm_address_t)0x3fff, copy = 0; vm_size_t size = 0x8000;
    vm_prot_t now, most;
    memcpy(jump + 2, &guard, sizeof(guard));
    if (vm_allocate(mach_task_self(), &copy, size, VM_FLAGS_ANYWHERE)) return;
    memcpy((void *)copy, (void *)page, size);
    memcpy((char *)copy + ((vm_address_t)at - page), jump, sizeof(jump));
    if (!vm_protect(mach_task_self(), copy, size, 0, VM_PROT_READ | VM_PROT_EXECUTE))
        vm_remap(mach_task_self(), &page, size, 0, VM_FLAGS_FIXED | VM_FLAGS_OVERWRITE, mach_task_self(), copy, 1, &now, &most, VM_INHERIT_COPY);
    vm_deallocate(mach_task_self(), copy, size);
    sys_icache_invalidate(at, sizeof(jump));
}

// D3DMetal is loaded when the game first asks for Direct3D, which can be a while after it starts.
static void *waitForD3DMetal(void *unused)
{
    for (int i = 0; i < 3000; i++, usleep(20000))
    {
        // The framework's folder holds other libraries too; the one wanted is the one that has the functions.
        int found = 0;
        for (uint32_t k = 0, count = _dyld_image_count(); k < count && !found; k++)
        {
            const char *name = _dyld_get_image_name(k); void *library;
            if (!name || !strstr(name, "D3DMetal.framework/") || !(library = dlopen(name, RTLD_NOLOAD | RTLD_LAZY))) continue;
            for (int g = 0; g < (int)(sizeof(guards) / sizeof(guards[0])); g++)
            {
                uint32_t *at = dlsym(library, guards[g].name);
                if (!at) continue;
                found = 1;
                if (memcmp(at, guards[g].start, 16)) continue;
                *guards[g].rest = at + 4;
                guardFunction(at, guards[g].guard);
            }
        }
        if (!found) continue;
        return NULL;
    }
    return NULL;
}

__attribute__((constructor)) static void start(void)
{
    pthread_t thread;
    if (getenv("PORT_NO_D3D_GUARD") || !getenv("WINEPREFIX")) return;
    if (!pthread_create(&thread, NULL, waitForD3DMetal, NULL)) pthread_detach(thread);
}
#endif
