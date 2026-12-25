// One picture placed anywhere: a corner is its place on the output, from -1 to
// 1 with y up, then its place in the picture, from 0 at the first row to 1.
attribute vec4 aCorner;
varying vec2 vPlace;

void main() {
  gl_Position = vec4(aCorner.xy, 0.0, 1.0);
  vPlace = aCorner.zw;
}
