#include <flutter/runtime_effect.glsl>

// Moves each pixel away from its four neighbours, over a picture in source
// space.

precision highp float;

uniform vec2 uSize;
// To a neighbour, as a part of the picture.
uniform vec2 uStep;
uniform float uAmount;
uniform sampler2D uPicture;

out vec4 fragColor;

vec3 away(vec3 c, vec2 uv) {
  vec4 near = texture(uPicture, clamp(uv, 0.0, 1.0));
  // What is clear has no colour to move away from.
  return c * near.a - near.rgb;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 texel = texture(uPicture, uv);
  if (texel.a <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec3 c = texel.rgb / texel.a;
  vec2 across = vec2(uStep.x, 0.0);
  vec2 down = vec2(0.0, uStep.y);
  c += (away(c, uv - across) + away(c, uv + across) + away(c, uv - down)
        + away(c, uv + down)) * uAmount;
  fragColor = vec4(clamp(c, 0.0, 1.0) * texel.a, texel.a);
}
