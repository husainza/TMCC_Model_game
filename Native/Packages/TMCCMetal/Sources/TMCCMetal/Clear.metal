#include <metal_stdlib>
using namespace metal;

/// Full-screen triangle vertex for a clear + tinted backdrop pass.
struct ClearVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex ClearVertexOut clear_vertex(uint vid [[vertex_id]]) {
    // Cover clip space with a single triangle.
    float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    ClearVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = positions[vid] * 0.5 + 0.5;
    return out;
}

fragment float4 clear_fragment(ClearVertexOut in [[stage_in]],
                               constant float4 &clearColor [[buffer(0)]]) {
    // Soft vertical wash — placeholder for realistic micro-environment lighting later.
    float wash = smoothstep(0.0, 1.0, in.uv.y);
    float3 base = clearColor.rgb;
    float3 highlight = base + float3(0.05, 0.08, 0.12) * wash;
    return float4(highlight, clearColor.a);
}
