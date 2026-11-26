#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut quadVertex(uint vid [[vertex_id]], constant float4x4 &mvp [[buffer(0)]], constant float4 &uvRect [[buffer(1)]]) {
    float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 p = corners[vid];
    VertexOut out;
    out.position = mvp * float4(p, 0, 1);
    out.uv = uvRect.xy + float2((p.x + 1) * 0.5, (1 - p.y) * 0.5) * uvRect.zw;
    return out;
}

fragment float4 quadFragment(VertexOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return tex.sample(s, in.uv);
}
