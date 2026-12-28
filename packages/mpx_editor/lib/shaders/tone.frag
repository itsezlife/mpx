#include <flutter/runtime_effect.glsl>

// The per-pixel adjust tools over the picture below, in source space.
//
// The formulas are ToneReference's (mpx_core, testing.dart), function by
// function: a change starts there, and the pixel tests hold this file to it.
// The uniforms are in the order of ToneValues.toFloats, after the two sizes;
// uCurves tells whether there is a table of curves (ToneCurveTable) to read.

precision highp float;

uniform vec2 uSize;
uniform vec2 uCells;
uniform float uShadows;
uniform float uHighlights;
uniform float uContrast;
uniform float uFade;
uniform float uSaturation;
uniform vec4 uShadowsTint;
uniform vec4 uHighlightsTint;
uniform float uExposure;
uniform float uWarmth;
uniform float uGrain;
uniform float uVignette;
uniform float uCurves;
uniform sampler2D uPicture;
uniform sampler2D uCurveTable;

out vec4 fragColor;

const vec3 kLight = vec3(0.299, 0.587, 0.114);

vec3 curve(float value, float row) {
  return texture(uCurveTable, vec2((value * 255.0 + 0.5) / 256.0, row)).rgb;
}

vec3 curves(vec3 c) {
  float most = max(c.r, max(c.g, c.b));
  float least = min(c.r, min(c.g, c.b));
  float range = most - least;
  float light = (most + least) * 0.5;
  float lit = curve(light, 0.75).r;
  vec3 result = vec3(lit);
  if (range > 0.0) {
    float full = light < 0.5 ? most + least : 2.0 - most - least;
    float saturation = range / full * smoothstep(0.0, 0.1, light)
        * (1.0 - smoothstep(0.8, 1.0, light));
    float reach = (lit < 0.5 ? lit : 1.0 - lit) * saturation;
    result = lit + reach * (2.0 * (c - least) / range - 1.0);
  }
  return vec3(curve(result.r, 0.25).r, curve(result.g, 0.25).g,
              curve(result.b, 0.25).b);
}

vec3 shadowsHighlights(vec3 c) {
  float light = dot(c, vec3(0.3));
  float dark = 1.0 - light;
  float lift = clamp(
      pow(light, 1.0 / uShadows) - 0.76 * pow(light, 2.0 / uShadows) - light,
      0.0, 1.0);
  float lower = clamp(
      1.0 - pow(dark, 1.0 / (2.0 - uHighlights))
          + 0.8 * pow(dark, 2.0 / (2.0 - uHighlights)) - light,
      -1.0, 0.0);
  float scale = light > 0.0 ? (light + lift + lower) / light : 1.0;
  float steep = (light - 0.5) * 1.5 + 0.5;
  float white = steep * steep * steep * max(0.0, uHighlights - 1.0);
  float rest = 1.0 - steep;
  float black = rest * rest * rest * max(0.0, 1.0 - uShadows);
  return mix(mix(c * scale, vec3(1.0), white), vec3(0.0), black);
}

vec3 fade(vec3 c) {
  return c
      + (-0.9772 * c * c * c + 1.708 * c * c - 1.0603 * c + 0.2878) * uFade;
}

vec3 raised(vec3 c) {
  return -0.003671 * c * c * c + 0.3842 * c * c + 0.3764 * c + 0.2515;
}

vec3 shadowsTint(vec3 c) {
  vec3 tinted = mix(c, raised(c), uShadowsTint.rgb);
  return clamp(mix(c, tinted, uShadowsTint.a), 0.0, 1.0);
}

vec3 highlightsTint(vec3 c) {
  vec3 tinted = mix(c, 1.0 - raised(1.0 - c), 1.0 - uHighlightsTint.rgb);
  return clamp(mix(c, tinted, uHighlightsTint.a), 0.0, 1.0);
}

vec3 exposure(vec3 c) {
  float strength = 1.0 + abs(uExposure) * 1.045;
  float power = uExposure > 0.0 ? strength : 1.0 / strength;
  return 1.0 - pow(1.0 - c, vec3(power));
}

vec3 warmth(vec3 c) {
  float light = dot(c, kLight);
  float amount = 0.375 * uWarmth * sin(light * 3.14159265);
  vec3 way = uWarmth > 0.0 ? vec3(0.1765, -0.1255, 0.0902)
                           : vec3(-0.0588, -0.1569, 0.1255);
  float luma = light + amount * way.x;
  float blue = (c.b - light) / 1.772 + amount * way.y;
  float red = (c.r - light) / 1.402 + amount * way.z;
  return clamp(
      vec3(luma + 1.402 * red,
           luma - 0.299 * 1.402 / 0.587 * red - 0.114 * 1.772 / 0.587 * blue,
           luma + 1.772 * blue),
      0.0, 1.0);
}

float blockOf(float cell) { return floor((cell + 0.5) / 289.0); }

float rest289(float x) {
  float rest = x - 289.0 * floor(x / 289.0);
  if (rest < 0.0) return rest + 289.0;
  return rest >= 289.0 ? rest - 289.0 : rest;
}

float shuffle(float x) { return rest289((34.0 * x + 1.0) * x); }

float slope(vec2 cell, vec2 way) {
  float block = blockOf(cell.x) + 17.0 * blockOf(cell.y);
  float column = shuffle(rest289(shuffle(rest289(block)) + rest289(cell.x)));
  float hash = shuffle(rest289(column + rest289(cell.y)));
  vec2 gradient = vec2(hash, shuffle(hash)) / 289.0 * 8.0 - 5.0;
  return dot(gradient, way);
}

float noiseAt(vec2 uv) {
  // The cosine and the sine of 1.425.
  const float c = 0.14528035;
  const float s = 0.98939053;
  vec2 p = uv - 0.5;
  p = (vec2(p.x * c - p.y * s, p.y * c + p.x * s) + 0.5) * uCells;
  vec2 cell = floor(p);
  vec2 f = p - cell;
  vec2 t = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float top = mix(slope(cell, f),
                  slope(cell + vec2(1.0, 0.0), f - vec2(1.0, 0.0)), t.x);
  float bottom = mix(slope(cell + vec2(0.0, 1.0), f - vec2(0.0, 1.0)),
                     slope(cell + vec2(1.0, 1.0), f - vec2(1.0, 1.0)), t.x);
  return mix(top, bottom, t.y);
}

vec3 grain(vec3 c, vec2 uv) {
  float light = dot(c, kLight);
  float t = clamp(light / 0.2, 0.0, 1.0);
  float cover = light + 1.0 - t * t * (3.0 - 2.0 * t);
  cover *= cover;
  cover *= cover;
  return clamp(c + noiseAt(uv) * (1.0 - cover) * uGrain, 0.0, 1.0);
}

vec3 vignette(vec3 c, vec2 uv) {
  float far = length(uv - 0.5) * 1.41421356 * 0.7;
  const float power = 1.0 / (1.0 - 0.62);
  float curve = far > 0.5 ? 1.0 - pow(max(0.0, 2.0 - 2.0 * far), power) * 0.5
                          : pow(2.0 * far, power) * 0.5;
  float amount = curve * uVignette * 0.645;
  return pow(c, vec3(1.0 / (1.0 - amount))) * (1.0 - amount * amount);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 texel = texture(uPicture, uv);
  if (texel.a <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec3 c = clamp(texel.rgb / texel.a, 0.0, 1.0);
  if (uCurves > 0.0) c = curves(c);
  if (uShadows != 1.0 || uHighlights != 1.0) c = shadowsHighlights(c);
  c = clamp((c - 0.5) * uContrast + 0.5, 0.0, 1.0);
  c = fade(c);
  c = clamp(mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, uSaturation),
            0.0, 1.0);
  if (uShadowsTint.a > 0.0) c = shadowsTint(c);
  if (uHighlightsTint.a > 0.0) c = highlightsTint(c);
  if (uExposure != 0.0) c = exposure(c);
  if (uWarmth != 0.0) c = warmth(c);
  if (uGrain > 0.0) c = grain(c, uv);
  if (uVignette > 0.0) c = vignette(c, uv);
  fragColor = vec4(clamp(c, 0.0, 1.0) * texel.a, texel.a);
}
