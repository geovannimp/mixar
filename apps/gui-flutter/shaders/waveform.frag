#version 320 es

// Spectral DJ waveform. One texel per bucket: R low, G mid, B high.
// One bar per pixel column, 0.46 x height scale, anti-aliased top/bottom
// edges, opaque lane fill so recorded strip pictures stay opaque.

precision highp float;

#include <flutter/runtime_effect.glsl>

uniform sampler2D uPeaks;

uniform vec2 uSize;        // picture size in px
uniform float uPeakCount;  // uPeaks width, >= 1
uniform float uTexelsPerPixel; // peak texels covered by one device pixel along x
uniform float uDevicePixelWidth; // quad width in physical pixels along x
uniform float uDevicePixelPhase; // fractional physical-pixel x of the quad's left edge
uniform float uMode;       // 0.0 RGB, 1.0 Filtered
uniform vec4 uBackground;  // lane fill (opaque)
uniform vec4 uLowColor;
uniform vec4 uMidColor;
uniform vec4 uHighColor;
// Live amplitude shaping: the deck's channel gain and per-band EQ gains.
// 1.0 is flat, so an untouched channel renders the recorded amplitudes.
uniform float uGain;
uniform vec3 uBandGain;

out vec4 fragColor;

// Share of the row [center - 0.5, center + 0.5] that falls inside
// [mid - halfH, mid + halfH].
float coverage(float center, float mid, float halfH) {
  return clamp(
    min(center + 0.5, mid + halfH) - max(center - 0.5, mid - halfH),
    0.0,
    1.0
  );
}

void main() {
  vec2 p = FlutterFragCoord();
  float frac = clamp(p.x / uSize.x, 0.0, 1.0);
  float s = frac * (uPeakCount - 1.0);
  vec4 peak;
  if (uTexelsPerPixel <= 1.0) {
    float texel = (s + 0.5) / uPeakCount;
    peak = texture(uPeaks, vec2(texel, 0.5));
  } else {
    // Derive both footprint bounds from the same physical pixel coordinate so
    // adjacent columns round their shared seam split identically, avoiding a
    // rounding mismatch between a column's right bound and the next one's left.
    float pixelScale = uDevicePixelWidth / uSize.x;
    float pixel = p.x * pixelScale;
    // Device-pixel coordinate since the quad's left edge. Fragment centers sit
    // on half integers here, so floor() is the shared device-pixel boundary
    // index for this column. Adjacent columns evaluate the same boundary
    // expression with the same integer and phase, so their shared seam split
    // is bit-identical instead of rounding to either side independently.
    float deviceX = uDevicePixelPhase + pixel;
    float boundary = floor(deviceX);
    float left = (boundary - uDevicePixelPhase) * uTexelsPerPixel;
    float right = (boundary + 1.0 - uDevicePixelPhase) * uTexelsPerPixel;
    int first = int(clamp(ceil(left), 0.0, uPeakCount - 1.0));
    int last = int(clamp(ceil(right) - 1.0, 0.0, uPeakCount - 1.0));
    // The first and last drawn columns absorb endpoint texels the half-open
    // footprint or an undrawn edge sliver would otherwise drop. The rasterizer
    // owns the left edge exclusively and the right edge inclusively.
    if (pixel <= 1.0) {
      first = 0;
    }
    if (pixel > uDevicePixelWidth - 1.0) {
      last = int(uPeakCount - 1.0);
    }
    peak = vec4(0.0);
    // SkSL requires constant loop bounds; uPeakCount is capped at 4096.
    for (int j = 0; j < 4096; j++) {
      int i = first + j;
      if (i > last) {
        break;
      }
      float texel = (float(i) + 0.5) / uPeakCount;
      peak = max(peak, texture(uPeaks, vec2(texel, 0.5)));
    }
  }
  // Gain and EQ shape the bars live, so the cached peak texture stays valid
  // while a knob moves.
  peak.rgb = clamp(peak.rgb * (uBandGain * uGain), 0.0, 1.0);

  float midY = uSize.y * 0.5;
  float maxAmp = uSize.y * 0.46;
  vec3 outRgb = uBackground.rgb;

  if (uMode > 0.5) {
    // Mixxx "Filtered": low (widest) under mid under high, drawn in order.
    float lowH = peak.r * maxAmp;
    float midH = peak.g * maxAmp;
    float highH = peak.b * maxAmp;
    if (lowH > 0.1) {
      outRgb = mix(outRgb, uLowColor.rgb, coverage(p.y, midY, lowH));
    }
    if (midH > 0.1) {
      outRgb = mix(outRgb, uMidColor.rgb, coverage(p.y, midY, midH));
    }
    if (highH > 0.1) {
      outRgb = mix(outRgb, uHighColor.rgb, coverage(p.y, midY, highH));
    }
  } else {
    float amp = max(max(peak.r, peak.g), peak.b);
    float halfH = amp * maxAmp;
    if (amp > 0.001 && halfH > 0.1) {
      float total = peak.r + peak.g + peak.b + 1e-6;
      vec3 rgb =
        (peak.r * uLowColor.rgb +
         peak.g * uMidColor.rgb +
         peak.b * uHighColor.rgb) / total;
      float alpha = (0.65 + amp * 0.35) * coverage(p.y, midY, halfH);
      outRgb = mix(outRgb, rgb, alpha);
    }
  }

  fragColor = vec4(outRgb, 1.0);
}
