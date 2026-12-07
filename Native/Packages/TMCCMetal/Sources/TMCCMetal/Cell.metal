#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float2 worldSize;
    float2 viewportSize;
    float tmcc;
    float shake;
    float time;
    float windowLevel;
    float crsLevel;
    float pad;
};

struct SpriteInstance {
    float2 position;
    float radius;
    float kind;
    float4 color;
    float energy;
    float motif; // pad0
    float pad1;
    float pad2;
};

struct CellVertexOut {
    float4 position [[position]];
    float2 local;
    float4 color;
    float kind;
    float energy;
    float motif;
};

struct BackdropOut {
    float4 position [[position]];
    float2 uv;
};

constant float2 kQuad[6] = {
    float2(-1, -1), float2(1, -1), float2(-1, 1),
    float2(-1, 1), float2(1, -1), float2(1, 1)
};

float sdHex(float2 p) {
    float2 q = abs(p);
    return max(q.x * 0.866025 + q.y * 0.5, q.y) - 0.78;
}

float sdDiamond(float2 p) {
    return (abs(p.x) + abs(p.y)) - 0.92;
}

float sdChevron(float2 p) {
    // Pointed shield / CAR chevron silhouette
    float2 q = p;
    q.y += 0.08;
    float body = max(abs(q.x) * 1.15 + q.y * 0.35, -q.y) - 0.55;
    float notch = length(q - float2(0.0, -0.15)) - 0.18;
    return max(body, -notch * 0.35);
}

float sdSpikeOrb(float2 p) {
    float r = length(p);
    float ang = atan2(p.y, p.x);
    float spikes = 0.12 * abs(sin(ang * 5.0));
    return r - (0.72 + spikes);
}

float sdRingDiamond(float2 p) {
    float d = sdDiamond(p * 1.05);
    float inner = sdDiamond(p * 1.55);
    return max(d, -inner);
}

float sdExVivo(float2 p) {
    float outer = length(p) - 0.82;
    float ring = abs(length(p) - 0.62) - 0.08;
    float pip = length(p) - 0.22;
    return min(max(outer, -pip), ring);
}

vertex CellVertexOut cell_vertex(uint vid [[vertex_id]],
                                 uint iid [[instance_id]],
                                 constant SpriteInstance *sprites [[buffer(0)]],
                                 constant FrameUniforms &frame [[buffer(1)]]) {
    SpriteInstance s = sprites[iid];
    float2 local = kQuad[vid];

    float shakeX = sin(frame.time * 38.0 + s.position.y * 0.02) * frame.shake * 6.0;
    float shakeY = cos(frame.time * 33.0 + s.position.x * 0.02) * frame.shake * 6.0;
    float2 world = s.position + local * s.radius * 1.45 + float2(shakeX, shakeY);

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
    out.motif = s.motif;
    return out;
}

fragment float4 cell_fragment(CellVertexOut in [[stage_in]],
                              constant FrameUniforms &frame [[buffer(1)]]) {
    float2 p = in.local;
    float motif = in.motif;
    float d;

    if (motif >= 4.5) {
        d = sdExVivo(p);
    } else if (motif >= 3.5) {
        d = sdRingDiamond(p);
    } else if (motif >= 2.5) {
        d = sdSpikeOrb(p * 0.95) - 0.04; // boss: bigger spikes via scale
    } else if (motif >= 1.75) {
        d = sdSpikeOrb(p);
    } else if (motif >= 1.25) {
        d = sdHex(p * float2(1.0, 1.08)); // targeted pointed
    } else if (motif >= 0.5) {
        d = sdHex(p);
    } else if (motif >= 2.9 && motif < 3.5) {
        d = sdChevron(p);
    } else if (in.kind > 0.5 && in.kind < 1.5) {
        d = sdChevron(p);
    } else if (in.kind > 2.5) {
        // spark flecks
        d = length(p) - 0.55;
    } else {
        d = length(p) - 0.85;
    }

    // Motif 3 = chevron (explicit)
    if (motif >= 2.9 && motif < 3.5) {
        d = sdChevron(p);
    }
    if (motif >= 3.0 && motif < 3.5) {
        d = sdChevron(p);
    }
    // Cleaner branch: motif 3
    if (abs(motif - 3.0) < 0.2) {
        d = sdChevron(p);
    }

    if (d > 0.08) discard_fragment();

    float3 base = in.color.rgb;
    float edge = 1.0 - smoothstep(-0.02, 0.08, d);
    float core = 1.0 - smoothstep(-0.35, 0.02, d);
    float glow = saturate(0.35 + 0.45 * in.energy) * edge;

    float3 lit = base * (0.5 + 0.55 * core) + base * glow * 0.9;
    lit += float3(1.0) * core * 0.18 * in.energy;

    // Receptor ticks on CAR chevrons
    if (abs(motif - 3.0) < 0.2 || abs(motif - 5.0) < 0.2) {
        float tick = smoothstep(0.08, 0.0, abs(p.y - 0.35)) * smoothstep(0.55, 0.2, abs(p.x));
        lit = mix(lit, float3(1.0), tick * 0.45);
    }

    // Target spikes highlight for B cells
    if (motif >= 1.75 && motif < 3.0) {
        float ang = atan2(p.y, p.x);
        float spikeGlow = pow(saturate(sin(ang * 5.0)), 4.0) * 0.35;
        lit += base * spikeGlow;
    }

    lit = mix(lit, lit * float3(1.12, 0.82, 0.78), saturate(frame.tmcc - 0.7) * 0.35);

    float alpha = in.color.a * saturate(edge);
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

    float w = frame.windowLevel;
    float under = saturate((0.35 - w) / 0.35);
    float over = saturate((w - 0.72) / 0.28);
    float edge = smoothstep(0.35, 1.05, length(uv - 0.5));
    wash = mix(wash, wash * float3(0.72, 0.82, 1.05) + float3(0.02, 0.04, 0.08), under * 0.55);
    wash = mix(wash, wash * float3(1.25, 0.55, 0.55) + float3(0.10, 0.01, 0.02) * edge, over * 0.7);

    float crs = saturate(frame.crsLevel / 100.0);
    float crsWarm = saturate((crs - 0.30) / 0.30);
    float crsHot = saturate((crs - 0.60) / 0.40);
    wash = mix(wash, wash + float3(0.12, 0.02, 0.04) * edge, crsWarm * 0.45);
    wash = mix(wash, wash * float3(1.4, 0.4, 0.45) + float3(0.14, 0, 0.02), crsHot * 0.65);

    float danger = saturate((frame.tmcc - 0.65) / 0.5);
    wash = mix(wash, wash * float3(1.2, 0.55, 0.45) + float3(0.06, 0, 0), danger * 0.35);

    return float4(wash, 1.0);
}
