#version 460 core

// Liquid Glass: a pane with a rounded rim that bends what lies behind it.
//
// The middle of the pane is flat and only softens the picture a little. Towards
// the edge the surface curves down like the side of a drop, so light entering
// there comes from further inside, slightly split into colours. Two highlights
// sit on the rim, facing the light and opposite to it.

#include <flutter/runtime_effect.glsl>

precision highp float;

// Set by the engine: the size of the picture behind, in pixels.
uniform vec2 uSize;

// Everything else is in the same pixels.
uniform vec4 uPane;    // left, top, width, height
uniform float uRadius; // of the corners
uniform float uRim;    // width of the curved edge
uniform float uBend;   // how far the edge displaces the picture
uniform float uBlur;
uniform vec4 uTint;    // colour of the glass, and how much of it
uniform vec2 uLight;   // direction the light comes from
uniform float uGloss;
uniform float uVivid;  // colour of the picture: 1 leaves it as it is

uniform sampler2D uBehind;

out vec4 fragColor;

const int TAPS = 14;

float pane(vec2 p) {
  vec2 q = abs(p) - uPane.zw * 0.5 + uRadius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - uRadius;
}

vec3 behind(vec2 at) {
  // Up to Flutter 3.44 the picture was upside down on OpenGL and had to be
  // flipped here, as the documentation of ImageFilter.shader still says.
  return texture(uBehind, clamp(at / uSize, vec2(0.001), vec2(0.999))).rgb;
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  vec2 p = at - uPane.xy - uPane.zw * 0.5;

  float edge = pane(p);
  vec2 slope = vec2(
    pane(p + vec2(1.0, 0.0)) - pane(p - vec2(1.0, 0.0)),
    pane(p + vec2(0.0, 1.0)) - pane(p - vec2(0.0, 1.0)));
  vec2 outward = slope / max(length(slope), 0.0001);

  // 0 on the flat middle, 1 at the very edge, along a quarter circle.
  float rim = clamp(1.0 + edge / uRim, 0.0, 1.0);
  float curve = 1.0 - sqrt(max(0.0, 1.0 - rim * rim));
  vec2 shift = -outward * curve * uBend;

  // A spiral of samples blurs evenly without a visible pattern.
  vec3 color = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < TAPS; i++) {
    float t = (float(i) + 0.5) / float(TAPS);
    float turn = float(i) * 2.39996;
    float weight = 1.0 - t * 0.6;
    color += behind(at + shift + vec2(cos(turn), sin(turn)) * sqrt(t) * uBlur) * weight;
    total += weight;
  }
  color /= total;

  // Red bends less than blue, which shows only where the glass is steep.
  float split = curve * 0.8;
  color.r = mix(color.r, behind(at + shift * 0.84).r, split);
  color.b = mix(color.b, behind(at + shift * 1.16).b, split);

  float grey = dot(color, vec3(0.299, 0.587, 0.114));
  color = clamp(mix(vec3(grey), color, uVivid), 0.0, 1.0);
  color = mix(color, uTint.rgb, uTint.a);

  float facing = dot(outward, uLight);
  float line = smoothstep(-uRim * 0.16, -0.5, edge) * (1.0 - smoothstep(-0.5, 0.8, edge));
  float glow = pow(rim, 3.0);
  float bright = pow(max(facing, 0.0), 2.0) + 0.55 * pow(max(-facing, 0.0), 2.5);
  color += uGloss * (line * (0.16 + 0.84 * bright) + glow * 0.16 * bright);
  color -= 0.10 * uGloss * glow * (1.0 - bright);

  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
