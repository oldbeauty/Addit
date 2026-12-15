#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

// The wave that carries Find Music's first page into its list, after
// libraries.dev's "Distortion waves" as the user recorded it (2026-12-13):
// the screen leans toward the button, then a dome of colour rises from it,
// stretching and splitting the old screen into colour as it comes; the new
// screen arrives under it blurred and sharpens, and the light stays on the
// screen's edges a moment. Our own drawing of that.
//
// The old screen is a snapshot (`ScreenSnapshot`), not the live page: a layer
// effect can't draw Liquid Glass or a scroll view (the first cut ran it on the
// live list, which came out black). The new screen is the live list under
// it, blurred by Core Animation, which can; the edge light is SwiftUI
// (`WaveEdgeGlow`).
//
// Its colours are the shelf's covers, brightened: the art is the colour.

static half3 waveHue(float t) {
    const half3 hues[5] = {
        half3(1.00, 0.48, 0.64),   // Night Bloom's pink
        half3(1.00, 0.55, 0.30),   // Tidewater's orange
        half3(0.96, 0.82, 0.48),   // Night Swim's sun
        half3(0.32, 0.74, 0.72),   // Night Swim's water, lit
        half3(0.62, 0.46, 1.00),   // Night Bloom's violet, lit
    };
    float f = fract(t) * 5.0;
    int i = int(f);
    half k = half(smoothstep(0.0, 1.0, f - float(i)));
    return mix(hues[i % 5], hues[(i + 1) % 5], k);
}

/// - size: the snapshot's size, in points.
/// - anchor: the button's centre: where the lean goes and the dome is centred.
/// - progress: 0 at the tap, 1 with the front past the top and the colour gone.
[[ stitchable ]] half4 albumWaveOld(float2 position, SwiftUI::Layer layer,
                                    float2 size, float2 anchor, float progress) {
    float onset = smoothstep(0.0, 0.12, progress);
    // The lean toward the button, at the start, let go as the wave leaves.
    float pull = onset * (1.0 - smoothstep(0.30, 0.55, progress));
    // The front, a dome higher in the middle, from below the bottom edge to
    // past the top.
    float travel = smoothstep(0.10, 0.92, progress);
    float arch = size.y * 0.14;
    float u = (position.x - anchor.x) / (size.x * 0.5);
    float base = mix(size.y + arch + 30.0, -260.0, travel);
    float front = base - arch * (1.0 - min(u * u, 1.5));
    float dy = front - position.y;               // > 0 not reached yet, < 0 passed

    half3 hue = waveHue(u * 0.35 + 0.15 + progress * 0.6);
    half3 hue2 = waveHue(u * 0.35 + 0.55 + progress * 0.6);
    float fade = 1.0 - smoothstep(0.82, 1.0, progress);

    if (dy < 0.0) {
        // Passed: the old screen is gone. A dark violet wash trails the front
        // over the new screen beneath, with the rim's colour along its top.
        float trail = exp(dy / 170.0);
        float rim = exp(-pow(dy / 14.0, 2.0));
        half3 wash = mix(half3(0.18h, 0.10h, 0.32h), hue2, 0.35h);
        half a = half((trail * 0.62 + rim * 0.6) * fade);
        half3 colour = mix(wash, hue, half(rim));
        return half4(colour * a, a);
    }

    // Not reached: the old screen, leaning toward the button, pushed toward
    // the front, and blurring and splitting into colour as it nears.
    float near = exp(-dy / 110.0) * onset;
    float s = 1.0 - 0.04 * pull;
    float2 p = anchor + (position - anchor) / s;
    p.y -= 34.0 * near;
    float split = 2.0 * pull + 10.0 * near;
    float2 splitBy = float2(split * 0.35, split);
    float blur = 16.0 * near * near;
    half4 sum = half4(0.0h);
    for (int i = -2; i <= 2; i++) {
        float2 q = p + float2(0.0, float(i) * blur * 0.5);
        half4 mid = layer.sample(q);
        sum.r += layer.sample(q + splitBy).r;
        sum.g += mid.g;
        sum.b += layer.sample(q - splitBy).b;
        sum.a += mid.a;
    }
    sum /= 5.0h;

    // The front's rim, bright and nearly white at its edge, and its glow.
    float rim = exp(-pow(dy / 7.0, 2.0));
    float glow = exp(-pow(dy / 46.0, 2.0)) * 0.55;
    half g = half((rim * 0.85 + glow) * smoothstep(0.08, 0.18, progress) * fade);
    half3 light = mix(hue, half3(1.0h), half(rim * 0.35));
    return sum * (1.0h - g) + half4(light * g, g);
}
