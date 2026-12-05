#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float2 worldSize;
    float2 viewportSize;
    float tmcc;
    float shake;
    float time;
    float pad;
};

struct SpriteInstance {
    float2 position;
    float radius;
    float kind;
    float4 color;
    float energy;
    float pad0;
    float pad1;
    float pad2;
};

struct CellVertexOut {
    float4 position [[position]];
    float2 local;
    float4 color;
    float kind;
    float energy;
};

struct BackdropOut {
    float4 position [[position]];
    float2 uv;
};

constant float2 kQuad[6] = {
    float2(-1, -1), float2(1, -1), float2(-1, 1),
    float2(-1, 1), float2(1, -1), float2(1, 1)
};

vertex CellVertexOut cell_vertex(uint vid [[vertex_id]],
                                 uint iid [[instance_id]],
                                 constant SpriteInstance *sprites [[buffer(0)]],
                                 constant FrameUniforms &frame [[buffer(1)]]) {
    SpriteInstance s = sprites[iid];
    float2 local = kQuad[vid];

    float shakeX = sin(frame.time * 38.0 + s.position.y * 0.02) * frame.shake * 6.0;
    float shakeY = cos(frame.time * 33.0 + s.position.x * 0.02) * frame.shake * 6.0;
    float2 world = s.position + local * s.radius * 1.35 + float2(shakeX, shakeY);

    // Letterbox / pillarbox so cells stay circular on portrait phones.
    float worldAspect = frame.worldSize.x / max(frame.worldSize.y, 1.0);
    float viewAspect = frame.viewportSize.x / max(frame.viewportSize.y, 1.0);
    float2 fit = viewAspect > worldAspect
        ? float2(worldAspect / viewAspect, 1.0)
        : float2(1.0, viewAspect / worldAspect);

    float2 ndc;
    ndc.x = ((world.x / frame.worldSize.x) * 2.0 - 1.0) * fit.x;
    ndc.y = (1.0 - (world.y / frame.worldSize.y) * 2.0) * fit.y;

    CellVertexOut out;
    out.position = float4(ndc, 0, 1);
    out.local = local;
    out.color = s.color;
    out.kind = s.kind;
    out.energy = s.energy;
    return out;
}

fragment float4 cell_fragment(CellVertexOut in [[stage_in]],
                              constant FrameUniforms &frame [[buffer(1)]]) {
    float r = length(in.local);
    if (r > 1.0) discard_fragment();

    float body = smoothstep(1.0, 0.55, r);
    float rim = smoothstep(0.95, 0.72, r) * (1.0 - smoothstep(0.78, 0.55, r));
    float nucleus = smoothstep(0.45, 0.0, r);

    float3 lightDir = normalize(float3(-0.35, -0.55, 0.85));
    float3 normal = normalize(float3(in.local, sqrt(max(0.001, 1.0 - r * r))));
    float ndl = saturate(dot(normal, lightDir));
    float spec = pow(saturate(dot(normalize(lightDir + float3(0, 0, 1)), normal)), 28.0);

    float3 base = in.color.rgb;
    float3 lit = base * (0.28 + 0.72 * ndl) + spec * 0.55;
    lit += base * nucleus * 0.35;
    lit += float3(1.0, 1.0, 1.0) * rim * 0.25 * in.energy;

    if (in.kind > 2.5) {
        lit = mix(lit, float3(1.0, 0.9, 0.5), 0.45);
        body *= smoothstep(1.0, 0.2, r);
    } else if (in.kind > 1.5) {
        lit = mix(lit, float3(0.7, 0.05, 0.15), nucleus * 0.35);
    } else if (in.kind > 0.5) {
        lit += float3(0.15, 0.45, 0.55) * (1.0 - r) * in.energy;
    }

    lit = mix(lit, lit * float3(1.15, 0.75, 0.7), saturate(frame.tmcc - 0.55) * 0.55);

    float alpha = in.color.a * body;
    return float4(lit, alpha);
}

vertex BackdropOut backdrop_vertex(uint vid [[vertex_id]]) {
    float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    BackdropOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = positions[vid] * 0.5 + 0.5;
    return out;
}

fragment float4 backdrop_fragment(BackdropOut in [[stage_in]],
                                  constant FrameUniforms &frame [[buffer(1)]]) {
    float2 uv = in.uv;
    float3 deep = float3(0.03, 0.05, 0.09);
    float3 mid = float3(0.06, 0.12, 0.18);
    float3 wash = mix(deep, mid, smoothstep(0.0, 1.0, uv.y));

    float vignette = smoothstep(1.2, 0.35, length(uv - 0.5));
    float grain = fract(sin(dot(uv * frame.viewportSize, float2(12.9898, 78.233)) + frame.time) * 43758.5453);
    wash += (grain - 0.5) * 0.015;
    wash *= vignette;

    float danger = saturate((frame.tmcc - 0.65) / 0.5);
    wash = mix(wash, wash * float3(1.35, 0.45, 0.4) + float3(0.08, 0, 0), danger * 0.55);

    return float4(wash, 1.0);
}
