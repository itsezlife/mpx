// The whole frame; aPlace holds its four corners from -1 to 1.
attribute vec4 aPlace;
varying vec2 vPlace;

void main() {
  gl_Position = aPlace;
  vPlace = aPlace.xy * 0.5 + 0.5;
}
