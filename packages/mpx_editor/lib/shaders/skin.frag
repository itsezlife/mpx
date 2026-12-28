#include <flutter/runtime_effect.glsl>

// Lights the spots of skin up to what is around them, over the picture below
// in source space. What is already lighter than its surroundings stays.

precision highp float;

uniform vec2 uSize;
uniform float uStrength;
uniform sampler2D uPicture;
// Green times blue, blurred.
uniform sampler2D uAround;

out vec4 fragColor;

// A smooth curve through 0, 0.47 to 0.57, and 1: brighter in the middle.
vec3 raised(vec3 c) {
  const float bend = -1.204335;
  vec3 t = c / 0.47;
  vec3 dark = t * 0.57 + 0.47 * 0.47 / 6.0 * bend * (t * t * t - t);
  vec3 a = (1.0 - c) / 0.53;
  vec3 light =
      a * 0.57 + (1.0 - a) + 0.53 * 0.53 / 6.0 * bend * (a * a * a - a);
  return clamp(mix(dark, light, step(0.47, c)), 0.0, 1.0);
}

// How much of a pixel stays, by how it stands out of its surroundings.
float kept(float detail) {
  float hard = clamp(detail, 0.0, 1.0);
  for (int i = 0; i < 3; i++) {
    hard = hard < 0.5 ? 2.0 * hard * hard
                      : 1.0 - 2.0 * (1.0 - hard) * (1.0 - hard);
  }
  return clamp((hard * 255.0 - 75.0) / 89.0, 0.0, 1.0);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 texel = texture(uPicture, uv);
  if (texel.a <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec3 c = clamp(texel.rgb / texel.a, 0.0, 1.0);
  float detail = (c.g * c.b - texture(uAround, uv).r) * 0.5 + 0.5;
  c = mix(c, raised(c), uStrength * (1.0 - kept(detail)));
  fragColor = vec4(c * texel.a, texel.a);
}
