#include <flutter/runtime_effect.glsl>

// Green times blue of a picture in source space: where skin shows its spots
// and shades. Opaque, so that a blur of it stays a blur of one number.

precision highp float;

uniform vec2 uSize;
uniform sampler2D uPicture;

out vec4 fragColor;

void main() {
  vec4 texel = texture(uPicture, FlutterFragCoord().xy / uSize);
  vec3 c = texel.a > 0.0 ? clamp(texel.rgb / texel.a, 0.0, 1.0) : vec3(0.0);
  fragColor = vec4(vec3(c.g * c.b), 1.0);
}
