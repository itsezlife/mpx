#include <flutter/runtime_effect.glsl>

// Local contrast over the picture below, in source space: each brightness
// becomes what the tiles around it make of it.
//
// The formula is EnhanceReference's (mpx_core, testing.dart) and the table
// EnhanceTable's: a change starts there.

precision highp float;

uniform vec2 uSize;
uniform float uStrength;
uniform sampler2D uPicture;
uniform sampler2D uTable;

out vec4 fragColor;

vec3 toHsv(vec3 c) {
  vec4 p = c.g < c.b ? vec4(c.b, c.g, -1.0, 2.0 / 3.0)
                     : vec4(c.g, c.b, 0.0, -1.0 / 3.0);
  vec4 q = c.r < p.x ? vec4(p.x, p.y, p.w, c.r) : vec4(c.r, p.y, p.z, p.x);
  float range = q.x - min(q.w, q.y);
  if (range <= 0.0) return vec3(0.0, 0.0, q.x);
  return vec3(abs(q.z + (q.w - q.y) / (6.0 * range)), range / q.x, q.x);
}

vec3 toRgb(vec3 c) {
  vec3 away = abs(fract(c.x + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
  return c.z * mix(vec3(1.0), clamp(away - 1.0, 0.0, 1.0), c.y);
}

float tile(float x, vec2 at) {
  return texture(uTable, vec2(x, (at.y * 4.0 + at.x + 0.5) / 16.0)).r;
}

float lit(float value, vec2 uv) {
  float x = (value * 255.0 + 0.5) / 256.0;
  vec2 place = clamp(uv * 4.0 - 0.5, 0.0, 3.0);
  vec2 first = min(floor(place), 2.0);
  vec2 t = place - first;
  float top = mix(tile(x, first), tile(x, first + vec2(1.0, 0.0)), t.x);
  float bottom = mix(tile(x, first + vec2(0.0, 1.0)),
                     tile(x, first + vec2(1.0, 1.0)), t.x);
  return mix(top, bottom, t.y);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 texel = texture(uPicture, uv);
  if (texel.a <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec3 c = toHsv(clamp(texel.rgb / texel.a, 0.0, 1.0));
  vec3 enhanced = vec3(c.x, min(1.0, c.y * 1.2), min(1.0, lit(c.z, uv) * 1.1));
  c = toRgb(mix(c, enhanced, uStrength));
  fragColor = vec4(clamp(c, 0.0, 1.0) * texel.a, texel.a);
}
