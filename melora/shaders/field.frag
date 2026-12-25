#version 460 core

// The background: soft pools of colour, or the cover of what is on show,
// blurred and slowly swirling. Everything happens in a single pass.
//
// Dark, wide gradients show rings in 8 bits per colour. A little noise, less
// than one step of brightness, breaks those up.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec4 uCanvas; // colour of the page, and how grainy it is
uniform vec4 uPool0;  // centre, reach and strength of each pool
uniform vec4 uPool1;
uniform vec4 uPool2;
uniform vec4 uPool3;
uniform vec4 uInk0;
uniform vec4 uInk1;
uniform vec4 uInk2;
uniform vec4 uInk3;
uniform vec4 uPhoto;  // share of the old picture and of the new one, how far the
                      // change is, and how far they have turned
uniform vec4 uScreen; // width, height, how much of all this covers what is
                      // behind the window, and 1 on a dark theme

uniform sampler2D uOld;
uniform sampler2D uNew;

out vec4 fragColor;

const vec3 kLight = vec3(0.299, 0.587, 0.114);

vec3 pour(vec3 below, vec2 at, vec4 pool, vec4 ink) {
  float far = length(at - pool.xy) / pool.z;
  return mix(below, ink.rgb, pool.w * exp(-far * far * 3.4));
}

vec2 turned(vec2 p, float angle) {
  float s = sin(angle);
  float c = cos(angle);
  return vec2(p.x * c - p.y * s, p.x * s + p.y * c) + 0.5;
}

// Squeezes brightness into the lowest [most], keeping more of the difference
// between dark parts than between bright ones.
vec3 squeeze(vec3 color, float most) {
  float grey = dot(color, kLight);
  return color * (most * 1.5 / (grey + 0.5));
}

// Makes the picture dark enough, or light enough, for text to be read on it.
vec3 tame(vec3 photo) {
  photo = clamp(mix(vec3(dot(photo, kLight)), photo, 1.5), 0.0, 1.0);
  vec3 dark = squeeze(photo, 0.27);
  vec3 light = 1.0 - squeeze(1.0 - photo, 0.2);
  return mix(light, dark, uScreen.w);
}

float noise(vec2 at) {
  return fract(52.9829189 * fract(dot(at, vec2(0.06711056, 0.00583715))));
}

float speckle(vec2 at) {
  vec3 p = fract(vec3(at.xyx) * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  vec3 color = uCanvas.rgb;
  color = pour(color, at, uPool0, uInk0);
  color = pour(color, at, uPool1, uInk1);
  color = pour(color, at, uPool2, uInk2);
  color = pour(color, at, uPool3, uInk3);

  float leaving = uPhoto.x * (1.0 - uPhoto.z);
  float coming = uPhoto.y * uPhoto.z;
  float share = leaving + coming;
  // Two copies of the picture turn against each other.
  vec2 p = (at - uScreen.xy * 0.5) / max(uScreen.x, uScreen.y);
  vec2 a = turned(p * 0.86, uPhoto.w);
  vec2 b = turned(p * 1.1 + vec2(0.12, -0.08), 2.2 - uPhoto.w * 0.7);
  vec3 before = texture(uOld, a).rgb * 0.62 + texture(uOld, b).rgb * 0.38;
  vec3 after = texture(uNew, a).rgb * 0.62 + texture(uNew, b).rgb * 0.38;
  vec3 photo = (before * leaving + after * coming) / max(share, 0.001);
  // Calmer towards the bottom, where the lists are.
  float height = clamp(at.y / uScreen.y, 0.0, 1.0);
  color = mix(color, tame(photo), share * mix(0.9, 0.62, height));

  color += (noise(floor(at)) - 0.5) / 170.0;
  color += (speckle(floor(at)) - 0.5) * uCanvas.a;
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0) * uScreen.z;
}
