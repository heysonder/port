/* Sends Direct3D 12 one request that Windows refuses with an error, and says what came back. A crash instead of an
 * answer is a place where a game can fall over on Port and not on Windows. One request a run, since a crash ends it.
 *   d3dbad <number>     run that request        d3dbad     say how many there are
 */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <d3d12.h>
#include <stdio.h>

static ID3D12Device *device;
static unsigned char junk[256];

#define CASE(name) static HRESULT name(void)
CASE(compute_no_shader) { D3D12_COMPUTE_PIPELINE_STATE_DESC d = {0}; void *p = NULL; return ID3D12Device_CreateComputePipelineState(device, &d, &IID_ID3D12PipelineState, &p); }
CASE(compute_junk_shader) { D3D12_COMPUTE_PIPELINE_STATE_DESC d = {0}; void *p = NULL; d.CS.pShaderBytecode = junk; d.CS.BytecodeLength = sizeof(junk); return ID3D12Device_CreateComputePipelineState(device, &d, &IID_ID3D12PipelineState, &p); }
CASE(compute_shader_zero_length) { D3D12_COMPUTE_PIPELINE_STATE_DESC d = {0}; void *p = NULL; d.CS.pShaderBytecode = junk; return ID3D12Device_CreateComputePipelineState(device, &d, &IID_ID3D12PipelineState, &p); }
CASE(graphics_empty) { D3D12_GRAPHICS_PIPELINE_STATE_DESC d = {0}; void *p = NULL; return ID3D12Device_CreateGraphicsPipelineState(device, &d, &IID_ID3D12PipelineState, &p); }
CASE(graphics_junk_shaders) { D3D12_GRAPHICS_PIPELINE_STATE_DESC d = {0}; void *p = NULL; d.VS.pShaderBytecode = junk; d.VS.BytecodeLength = sizeof(junk); d.PS = d.VS; d.SampleMask = ~0u; d.SampleDesc.Count = 1; d.NumRenderTargets = 1; d.RTVFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM; d.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE; return ID3D12Device_CreateGraphicsPipelineState(device, &d, &IID_ID3D12PipelineState, &p); }
CASE(root_signature_junk) { void *p = NULL; return ID3D12Device_CreateRootSignature(device, 0, junk, sizeof(junk), &IID_ID3D12RootSignature, &p); }
CASE(root_signature_empty) { void *p = NULL; return ID3D12Device_CreateRootSignature(device, 0, junk, 0, &IID_ID3D12RootSignature, &p); }
CASE(queue_bad_type) { D3D12_COMMAND_QUEUE_DESC d = {0}; void *p = NULL; d.Type = 99; return ID3D12Device_CreateCommandQueue(device, &d, &IID_ID3D12CommandQueue, &p); }
CASE(allocator_bad_type) { void *p = NULL; return ID3D12Device_CreateCommandAllocator(device, 99, &IID_ID3D12CommandAllocator, &p); }
CASE(list_no_allocator) { void *p = NULL; return ID3D12Device_CreateCommandList(device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, NULL, NULL, &IID_ID3D12GraphicsCommandList, &p); }
CASE(descriptor_heap_none) { D3D12_DESCRIPTOR_HEAP_DESC d = {0}; void *p = NULL; return ID3D12Device_CreateDescriptorHeap(device, &d, &IID_ID3D12DescriptorHeap, &p); }
CASE(descriptor_heap_bad_type) { D3D12_DESCRIPTOR_HEAP_DESC d = {0}; void *p = NULL; d.Type = 99; d.NumDescriptors = 4; return ID3D12Device_CreateDescriptorHeap(device, &d, &IID_ID3D12DescriptorHeap, &p); }
CASE(heap_no_size) { D3D12_HEAP_DESC d = {0}; void *p = NULL; d.Properties.Type = D3D12_HEAP_TYPE_DEFAULT; return ID3D12Device_CreateHeap(device, &d, &IID_ID3D12Heap, &p); }
CASE(resource_empty) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = {0}; void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(buffer_no_size) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = {0}; void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER; d.Height = 1; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(texture_no_size) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = {0}; void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D; d.Format = DXGI_FORMAT_R8G8B8A8_UNORM; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(texture_bad_format) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = {0}; void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D; d.Format = 9999; d.Width = 64; d.Height = 64; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(placed_no_heap) { D3D12_RESOURCE_DESC d = {0}; void *p = NULL; d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER; d.Width = 4096; d.Height = 1; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR; return ID3D12Device_CreatePlacedResource(device, NULL, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(query_heap_none) { D3D12_QUERY_HEAP_DESC d = {0}; void *p = NULL; return ID3D12Device_CreateQueryHeap(device, &d, &IID_ID3D12QueryHeap, &p); }
CASE(feature_bad_size) { D3D12_FEATURE_DATA_D3D12_OPTIONS d; return ID3D12Device_CheckFeatureSupport(device, D3D12_FEATURE_D3D12_OPTIONS, &d, 3); }
CASE(feature_unknown) { char d[64] = {0}; return ID3D12Device_CheckFeatureSupport(device, 9999, d, sizeof(d)); }
CASE(command_signature_empty) { D3D12_COMMAND_SIGNATURE_DESC d = {0}; void *p = NULL; return ID3D12Device_CreateCommandSignature(device, &d, NULL, &IID_ID3D12CommandSignature, &p); }
CASE(shared_handle_bad) { void *p = NULL; return ID3D12Device_OpenSharedHandle(device, (HANDLE)0x1234, &IID_ID3D12Resource, &p); }

static D3D12_RESOURCE_DESC bad_texture(void) { D3D12_RESOURCE_DESC d = {0}; d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D; d.Format = 9999; d.Width = 64; d.Height = 64; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; return d; }
struct stream_shader { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE type; D3D12_SHADER_BYTECODE code; };
static HRESULT stream(void *at, SIZE_T size) { ID3D12Device2 *d2; D3D12_PIPELINE_STATE_STREAM_DESC d = { size, at }; void *p = NULL; HRESULT hr = ID3D12Device_QueryInterface(device, &IID_ID3D12Device2, (void **)&d2); if (FAILED(hr)) return hr; return ID3D12Device2_CreatePipelineState(d2, &d, &IID_ID3D12PipelineState, &p); }
CASE(stream_compute_no_shader) { struct stream_shader s = { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_CS, { NULL, 0 } }; return stream(&s, sizeof(s)); }
CASE(stream_compute_junk_shader) { struct stream_shader s = { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_CS, { junk, sizeof(junk) } }; return stream(&s, sizeof(s)); }
CASE(stream_vertex_junk_shader) { struct stream_shader s = { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_VS, { junk, sizeof(junk) } }; return stream(&s, sizeof(s)); }
CASE(stream_empty) { return stream(NULL, 0); }
CASE(placed_bad_format) { D3D12_HEAP_DESC h = {0}; ID3D12Heap *heap = NULL; D3D12_RESOURCE_DESC d = bad_texture(); void *p = NULL; HRESULT hr; h.SizeInBytes = 1 << 20; h.Properties.Type = D3D12_HEAP_TYPE_DEFAULT; hr = ID3D12Device_CreateHeap(device, &h, &IID_ID3D12Heap, (void **)&heap); if (FAILED(hr)) return 0x1; return ID3D12Device_CreatePlacedResource(device, heap, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(reserved_bad_format) { D3D12_RESOURCE_DESC d = bad_texture(); void *p = NULL; d.Layout = D3D12_TEXTURE_LAYOUT_64KB_UNDEFINED_SWIZZLE; return ID3D12Device_CreateReservedResource(device, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(committed1_bad_format) { ID3D12Device4 *d4; D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = bad_texture(); void *p = NULL; HRESULT hr = ID3D12Device_QueryInterface(device, &IID_ID3D12Device4, (void **)&d4); if (FAILED(hr)) return hr; h.Type = D3D12_HEAP_TYPE_DEFAULT; return ID3D12Device4_CreateCommittedResource1(d4, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, NULL, &IID_ID3D12Resource, &p); }

/* Requests that are fine, to see that Port's guard lets them through: each should be accepted. */
static D3D12_RESOURCE_DESC good_buffer(void) { D3D12_RESOURCE_DESC d = {0}; d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER; d.Width = 65536; d.Height = 1; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR; return d; }
CASE(fine_root_signature) { D3D12_ROOT_SIGNATURE_DESC d = {0}; ID3DBlob *blob = NULL, *error = NULL; void *p = NULL; HRESULT hr = D3D12SerializeRootSignature(&d, D3D_ROOT_SIGNATURE_VERSION_1, &blob, &error); if (FAILED(hr)) return hr; return ID3D12Device_CreateRootSignature(device, 0, ID3D10Blob_GetBufferPointer(blob), ID3D10Blob_GetBufferSize(blob), &IID_ID3D12RootSignature, &p); }
CASE(fine_buffer) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = good_buffer(); void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(fine_texture) { D3D12_HEAP_PROPERTIES h = {0}; D3D12_RESOURCE_DESC d = bad_texture(); void *p = NULL; h.Type = D3D12_HEAP_TYPE_DEFAULT; d.Format = DXGI_FORMAT_R8G8B8A8_UNORM; return ID3D12Device_CreateCommittedResource(device, &h, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(fine_placed_buffer) { D3D12_HEAP_DESC h = {0}; ID3D12Heap *heap = NULL; D3D12_RESOURCE_DESC d = good_buffer(); void *p = NULL; HRESULT hr; h.SizeInBytes = 1 << 20; h.Properties.Type = D3D12_HEAP_TYPE_DEFAULT; h.Flags = D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS; hr = ID3D12Device_CreateHeap(device, &h, &IID_ID3D12Heap, (void **)&heap); if (FAILED(hr)) return hr; return ID3D12Device_CreatePlacedResource(device, heap, 0, &d, D3D12_RESOURCE_STATE_COMMON, NULL, &IID_ID3D12Resource, &p); }
CASE(stream_no_shaders) { struct { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE type; UINT mask; } s = { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_MASK, ~0u }; return stream(&s, sizeof(s)); }

static struct { const char *name; HRESULT (*run)(void); } cases[] = {
#define C(n) { #n, n }
    C(compute_no_shader), C(compute_junk_shader), C(compute_shader_zero_length), C(graphics_empty), C(graphics_junk_shaders),
    C(root_signature_junk), C(root_signature_empty), C(queue_bad_type), C(allocator_bad_type), C(list_no_allocator),
    C(descriptor_heap_none), C(descriptor_heap_bad_type), C(heap_no_size), C(resource_empty), C(buffer_no_size),
    C(texture_no_size), C(texture_bad_format), C(placed_no_heap), C(query_heap_none), C(feature_bad_size), C(feature_unknown),
    C(command_signature_empty), C(shared_handle_bad),
    C(stream_compute_no_shader), C(stream_compute_junk_shader), C(stream_vertex_junk_shader), C(stream_empty),
    C(placed_bad_format), C(reserved_bad_format), C(committed1_bad_format),
    C(fine_root_signature), C(fine_buffer), C(fine_texture), C(fine_placed_buffer), C(stream_no_shaders),
};

int main(int argc, char **argv)
{
    int count = sizeof(cases) / sizeof(cases[0]), n, i;
    HRESULT hr;
    if (argc < 2) { printf("%d\n", count); return 0; }
    n = atoi(argv[1]);
    if (n < 0 || n >= count) return 2;
    for (i = 0; i < (int)sizeof(junk); i++) junk[i] = (unsigned char)(i * 37 + 11);
    hr = D3D12CreateDevice(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&device);
    if (FAILED(hr)) { printf("%d %s: no device %08lx\n", n, cases[n].name, (unsigned long)hr); return 3; }
    Sleep(500);   /* Port's guard goes in a moment after Direct3D is loaded */
    printf("%d %s: asking\n", n, cases[n].name); fflush(stdout);
    hr = cases[n].run();
    printf("%d %s: answered %08lx%s\n", n, cases[n].name, (unsigned long)hr, FAILED(hr) ? " (refused)" : " (accepted)"); fflush(stdout);
    return 0;
}
