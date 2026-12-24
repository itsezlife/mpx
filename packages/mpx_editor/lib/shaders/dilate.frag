#include <flutter/runtime_effect.glsl>

// One pass of widening a shape, in source space, onto an image of the shape's
// own size: each texel takes the most of its own alpha and that of a ring
// around it. Passes with ever smaller rings fill what a wide one leaves open.

precision highp float;

uniform vec2 uSize;
// The ring's radius as a part of the picture, across and down.
uniform vec2 uRadius;
// The angle the ring starts at: turned from pass to pass, it stays round.
uniform float uTurn;
// How much steeper the edge is made about its middle: each pass softens it a
// little. 1 leaves it.
uniform float uContrast;
uniform sampler2D uShape;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float most = texture(uShape, clamp(uv, 0.0, 1.0)).a;
  for (int i = 0; i < 16; i++) {
    float angle = uTurn + float(i) * 0.39269908;
    vec2 at = uv + vec2(cos(angle), sin(angle)) * uRadius;
    // Beside the picture there is no shape.
    if (at.x >= 0.0 && at.y >= 0.0 && at.x <= 1.0 && at.y <= 1.0) {
      most = max(most, texture(uShape, at).a);
    }
  }
  fragColor = vec4(clamp((most - 0.5) * uContrast + 0.5, 0.0, 1.0));
}
