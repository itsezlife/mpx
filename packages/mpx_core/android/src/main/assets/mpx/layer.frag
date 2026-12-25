// A premultiplied picture under any turn and scale, for blending as it is.
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

varying vec2 vPlace;

uniform sampler2D uPicture;
// The picture's size as drawn, in output pixels.
uniform vec2 uSize;
// How far the place in the picture moves over one output pixel, right (xy) and
// down (zw).
uniform vec4 uStep;
// Samples across one output pixel, 1 to 16: a reduction averages what lies
// under the pixel instead of skipping.
uniform float uTaps;

void main() {
  vec4 sum = vec4(0.0);
  for (int row = 0; row < 16; row++) {
    if (float(row) >= uTaps) break;
    for (int column = 0; column < 16; column++) {
      if (float(column) >= uTaps) break;
      vec2 at = (vec2(float(column), float(row)) + 0.5) / uTaps - 0.5;
      sum += texture2D(uPicture, vPlace + at.x * uStep.xy + at.y * uStep.zw);
    }
  }
  // The part of the pixel the picture covers, so a turned edge is smooth.
  vec2 inside = min(vPlace, 1.0 - vPlace) * uSize;
  vec2 covered = clamp(inside + 0.5, 0.0, 1.0);
  gl_FragColor = sum / (uTaps * uTaps) * covered.x * covered.y;
}
