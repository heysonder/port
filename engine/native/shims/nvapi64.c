/* Port: DXMT's nvapi64 leaves out some of what D3DMetal's answers, and Deadlock offers no DLSS with it. This stands in
 * front of DXMT's DLL (kept as nvapi64_dxmt.dll), adds those functions and passes every other question on. Questions DXMT has no answer to are listed once each in the log. */
#include <windows.h>
#include <d3d11.h>
#include <stdio.h>

/* A game has no console, so its stderr goes nowhere; Wine's debug output always reaches the log. */
static void say( const char *format, unsigned int value )
{
    static int (__cdecl *output)( const char *str );
    char line[128];
    if (!output && !(output = (void *)GetProcAddress( GetModuleHandleA( "ntdll.dll" ), "__wine_dbg_output" ))) return;
    snprintf( line, sizeof(line), format, value );
    output( line );
}

typedef void *(__cdecl *query_t)( unsigned int id );
static query_t real_query;

static int __cdecl create_device( IDXGIAdapter *adapter, D3D_DRIVER_TYPE type, HMODULE software, UINT flags,
                                  const D3D_FEATURE_LEVEL *levels, UINT count, UINT sdk, ID3D11Device **device,
                                  D3D_FEATURE_LEVEL *level, ID3D11DeviceContext **context, int *nv_level )
{
    HRESULT hr = D3D11CreateDevice( adapter, type, software, flags, levels, count, sdk, device, level, context );
    say( "port nvapi: D3D11_CreateDevice %08x\n", hr );
    if (FAILED(hr)) return -1;              /* NVAPI_ERROR */
    if (nv_level) *nv_level = 3;            /* NVAPI_DEVICE_FEATURE_LEVEL_11_0 */
    return 0;
}

static int __cdecl succeed( void *arg ) { return 0; }

/* One call that draws many objects, each described by a record in the buffer. Direct3D 11 has no such call of its own,
 * so draw them one at a time. Without it everything Deadlock draws this way, its walls and floors, is missing. */
static int __cdecl multi_draw_indexed( ID3D11DeviceContext *context, UINT count, ID3D11Buffer *args, UINT offset, UINT stride )
{
    UINT i;
    if (!context || !args) return -5;       /* NVAPI_INVALID_ARGUMENT */
    for (i = 0; i < count; i++) context->lpVtbl->DrawIndexedInstancedIndirect( context, args, offset + i * stride );
    return 0;
}

static int __cdecl multi_draw( ID3D11DeviceContext *context, UINT count, ID3D11Buffer *args, UINT offset, UINT stride )
{
    UINT i;
    if (!context || !args) return -5;
    for (i = 0; i < count; i++) context->lpVtbl->DrawInstancedIndirect( context, args, offset + i * stride );
    return 0;
}

__declspec(dllexport) void * __cdecl nvapi_QueryInterface( unsigned int id )
{
    static unsigned int told[64];
    void *func;
    int i;

    if (id == 0x6a16d3a0) return create_device;
    if (!real_query)
    {
        HMODULE real = LoadLibraryA( "nvapi64_dxmt.dll" );
        if (!real || !(real_query = (query_t)GetProcAddress( real, "nvapi_QueryInterface" ))) return NULL;
    }
    switch (id)
    {
    case 0x59e890f9: return multi_draw_indexed;
    case 0xd4e26bbf: return multi_draw;
    case 0xdad9cff8:                    /* DRS_DestroySession: DXMT's says it is not implemented */
    case 0x33c7358c:                    /* asked for by NVIDIA's own NvAPI_Initialize; D3DMetal has all three */
    case 0x593e8644:
    case 0xad298d3f: return succeed;
    }
    if ((func = real_query( id ))) return func;
    for (i = 0; i < 64 && told[i]; i++) if (told[i] == id) return NULL;
    if (i < 64) { told[i] = id; say( "port nvapi: no answer for %08x\n", id ); }
    return NULL;
}
