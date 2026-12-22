// Core Image Metal kernels for Halvi's physically-modeled spectral film emulsion pipeline:
// 1. Extended-range 16-bit linear HDR sensitometric shoulder rolloff (ProRAW / Bayer RAW +2 EV highlight recovery)
// 2. Linear HDR specular extraction for 3-stage optical halation scatter & Pro-Mist bloom
// 3. Luminance-weighted dual-frequency organic dye-cloud / silver-halide grain
#include <CoreImage/CoreImage.h>
using namespace metal;

namespace film {

extern "C" {

/// Highlight- and skin-protected filmic Exposure & Warmth taste adjustment in 16-bit linear light.
/// - Negative EV pulls linearly across the full range to genuinely recover highlight detail.
/// - Positive EV lifts shadows and midtones smoothly while protecting bright highlights (white shirts, skies,
///   forehead speculars) so fold shading and highlight texture never blow flat.
/// - Warmth shifts neutral ambient light cleanly along the Planckian axis while damping gain on already-warm
///   skin tones (r >> b) and bright neutral highlights so portraits never turn hot orange or flat cream.
float4 taste(coreimage::sample_t s, float ev, float warmth) {
    float3 c = max(s.rgb, 0.0);
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    if (ev < -0.001) {
        c *= exp2(ev);
    } else if (ev > 0.001) {
        // Protect bright highlights (l > 0.30 linear) so white shirts and forehead highlights hold micro-contrast
        float hiProtect = 1.0 - smoothstep(0.24, 0.78, l) * 0.84;
        float gain = exp2(ev * 0.68 * hiProtect);
        c *= gain;
    }
    if (abs(warmth) > 0.001) {
        float l2 = dot(c, float3(0.2126, 0.7152, 0.0722));
        float peak = max(c.r, max(c.g, c.b));
        // Detect already-warm chroma (r > b, e.g. golden-lit skin) and bright neutral highlights
        float warmRatio = max(c.r - c.b, 0.0) / max(peak, 0.001);
        float skinDamp = warmth > 0.0 ? (1.0 - smoothstep(0.24, 0.62, warmRatio) * 0.76) : 1.0;
        float whiteDamp = 1.0 - smoothstep(0.45, 0.88, l2) * 0.60;
        float w = warmth * skinDamp * whiteDamp;
        float3 wb = float3(1.0 + w * 0.14, 1.0 + w * 0.01, 1.0 - w * 0.16);
        // Preserve perceptual luminance under white-balance shift so +Warmth never over-brightens faces
        float3 shifted = c * wb;
        float lShift = max(dot(shifted, float3(0.2126, 0.7152, 0.0722)), 1e-5);
        c = shifted * (l2 / lShift);
    }
    return float4(max(c, 0.0), s.a);
}

/// Sensitometric H&D film shoulder rolloff operating in 16-bit linear light.
/// Compresses extended-range HDR speculars (up to ~4.0 linear from ProRAW / 12-bit Bayer RAW) gracefully without
/// hard digital clipping, while gently desaturating extreme overexposures so skies and skin hold natural texture.
float4 rolloff(coreimage::sample_t s) {
    float3 c = max(s.rgb, 0.0);
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    // C1-smooth sensitometric film shoulder starting at 0.66 linear with exact unit slope at the knee:
    // Preserves white-shirt/forehead highlight micro-contrast even under +EV tuning, keeps luminous SDR whites,
    // and smoothly compresses +2 EV HDR speculars without hard digital clipping or yellow-orange hue drift.
    const float knee = 0.66;
    const float head = 1.0 - knee;
    float3 u = max(c - knee, 0.0) / head;
    float3 shoulder = knee + head * (u / pow(1.0 + pow(u, 1.55), 1.0 / 1.55));
    float3 rolled = select(c, shoulder, c > knee);
    float peak = max(c.r, max(c.g, c.b));
    float over = smoothstep(0.86, 2.0, max(l, peak * 0.92));
    float rl = dot(rolled, float3(0.2126, 0.7152, 0.0722));
    rolled = mix(rolled, float3(rl), over * 0.42);
    return float4(clamp(rolled, 0.0, 1.0), s.a);
}

/// Organic silver-halide / dye-cloud grain laid on in perceptual gamma space.
/// Peaks across Zone IV-VI midtones (bell curve), tapers cleanly to zero in deep Zone I shadows (zero muddy static)
/// and pure specular highlights, with subtle filmic chroma variance for colour emulsions (0.0 for B&W).
float4 grain(coreimage::sample_t s, coreimage::sample_t fine, coreimage::sample_t coarse, float amount, float color, float tilt) {
    float3 n = (fine.rgb * 0.42 + coarse.rgb * 0.58) * 2.0 - 1.0;
    float mono = dot(n, float3(0.299, 0.587, 0.114));
    float3 g = mix(float3(mono), n, color);
    float3 v = pow(max(s.rgb, 0.0), 1.0 / 2.2);
    float l = dot(v, float3(0.2126, 0.7152, 0.0722));
    float bell = pow(clamp(4.0 * l * (1.0 - l), 0.0, 1.0), 0.75);
    float w = mix(bell, bell * (1.25 - 0.55 * l), tilt) * smoothstep(0.02, 0.14, l);
    float3 a = min(float3(amount * 0.36 * w), min(v * 0.45, 1.0 - v));
    return float4(pow(clamp(v + g * a, 0.0, 1.0), 2.2), s.a);
}

/// Linear HDR specular extraction above `level` for physical film-base red-layer halation & Pro-Mist bloom.
/// Preserves physical HDR intensity above 1.0 (from 16-bit ProRAW / Bayer RAW) using logarithmic energy scaling so
/// true bright tungsten lamps and neon signs scatter vividly while ordinary daytime skies and skin stay crisp.
float4 highlights(coreimage::sample_t s, float level) {
    float3 c = max(s.rgb, 0.0);
    float l = max(max(c.r, c.g), c.b);
    float k = smoothstep(level, max(level + 0.08, 1.0), l);
    k = k * k;
    float hdrBoost = 1.0 + 0.75 * log2(1.0 + max(0.0, l - 1.0));
    return float4(min(c, float3(2.5)) * k * hdrBoost, 1.0);
}

/// Soft optical recombination: `screen > 0.5` uses Pro-Mist screen blend; otherwise uses highlight-protected soft-add
/// so multi-stage crimson halation glows naturally into adjacent dark areas without clipping specular cores.
float4 lay(coreimage::sample_t s, coreimage::sample_t g, float screen) {
    float3 sc = 1.0 - (1.0 - s.rgb) * (1.0 - g.rgb);
    float3 softAdd = s.rgb + g.rgb * (1.0 - s.rgb * 0.62);
    float3 c = screen > 0.5 ? sc : softAdd;
    return float4(clamp(c, 0.0, 1.0), s.a);
}

}
}
