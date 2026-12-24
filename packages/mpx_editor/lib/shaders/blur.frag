#include <flutter/runtime_effect.glsl>

// One pass of a Gaussian over a whole picture, in source space, onto an image
// of the picture's own size: each texel is read at its middle. Colours stay
// premultiplied, so what is clear adds no colour.

precision highp float;

uniform vec2 uSize;
// From one texel to the next, as a part of the picture: across or down.
uniform vec2 uStep;
// In texels; 4 at most, or the kernel is cut short.
uniform float uSigma;
uniform sampler2D uPicture;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 sum = texture(uPicture, clamp(uv, 0.0, 1.0));
  float weights = 1.0;
  for (int i = 1; i <= 12; i++) {
    float far = float(i);
    float weight =
        far <= 3.0 * uSigma ? exp(-far * far / (2.0 * uSigma * uSigma)) : 0.0;
    sum += (texture(uPicture, clamp(uv - uStep * far, 0.0, 1.0))
            + texture(uPicture, clamp(uv + uStep * far, 0.0, 1.0))) * weight;
    weights += 2.0 * weight;
  }
  fragColor = sum / weights;
}
