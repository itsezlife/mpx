#include <flutter/runtime_effect.glsl>

// The picture inside a circle or along a band, its blurred copy outside, and a
// soft edge between. In source space.

precision highp float;

uniform vec2 uSize;
uniform vec2 uCenter;
// Across a band; nothing for a circle.
uniform vec2 uAcross;
// Where the blur begins and where it is whole, in source pixels.
uniform vec2 uReach;
uniform sampler2D uPicture;
uniform sampler2D uBlurred;

out vec4 fragColor;

void main() {
  vec2 place = FlutterFragCoord().xy;
  vec2 uv = place / uSize;
  vec2 way = place - uCenter;
  float far = dot(uAcross, uAcross) > 0.0 ? abs(dot(way, uAcross)) : length(way);
  float blur = smoothstep(uReach.x, uReach.y, far);
  fragColor = mix(texture(uPicture, uv), texture(uBlurred, uv), blur);
}
