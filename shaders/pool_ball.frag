#version 460 core
#include <flutter/runtime_effect.glsl>

// One pool ball seen from straight above. Lengths are in ball radii and
// directions are (right, down, towards the viewer).

precision highp float;

uniform vec2 uCenter;
uniform float uRadius;
// Where the ball lies, in table units from the middle of the table. It decides
// which part of the ball mirrors the lamps.
uniform vec2 uPlace;
// The ball's own axes: across its number, down its number, out through it.
uniform vec3 uAcross;
uniform vec3 uDown;
uniform vec3 uOut;
uniform vec3 uColor;
uniform float uNumber;
uniform sampler2D uNumbers;

out vec4 fragColor;

// Keep these in step with tool/art/ball_textures.py.
const float STRIPE = 0.56;
const float SPOT = 0.50;
const vec3 IVORY = vec3(0.898, 0.843, 0.685);
const vec3 INK = vec3(0.005, 0.005, 0.006);

const vec3 CLOTH = vec3(0.02, 0.17, 0.33);
const float LAMP_HEIGHT = 13.0;
const vec2 LAMP_HALF_SIZE = vec2(3.4, 4.0);
const vec2 LAMP_OFFSET = vec2(9.0, 11.0);

float inkAt(vec2 spot) {
  vec2 cell = clamp(spot * 0.5 + 0.5, 0.02, 0.98);
  vec2 origin = vec2(mod(uNumber, 4.0), floor(uNumber / 4.0));
  return texture(uNumbers, (origin + cell) / 4.0).a;
}

vec3 paintOn(vec3 normal, float pixel) {
  vec3 own = vec3(dot(normal, uAcross), dot(normal, uDown), dot(normal, uOut));
  if (uNumber < 0.5) return IVORY;
  float soft = pixel * 0.6;
  float band = 1.0 - smoothstep(STRIPE - soft, STRIPE + soft, abs(own.y));
  vec3 paint = uNumber > 8.5 ? mix(IVORY, uColor, band) : uColor;
  float spot = 1.0 - smoothstep(SPOT - soft, SPOT + soft, length(own.xy));
  if (spot <= 0.0) return paint;
  // The number reads the right way round on both sides of the ball. It is
  // sampled nine times because the sheet is far finer than the screen.
  vec2 at = vec2(own.z < 0.0 ? -own.x : own.x, own.y) / SPOT;
  float ink = 0.0;
  for (int i = -1; i <= 1; i++) {
    for (int j = -1; j <= 1; j++) {
      ink += inkAt(at + vec2(float(i), float(j)) * pixel * 0.33 / SPOT);
    }
  }
  return mix(paint, mix(IVORY, INK, ink / 9.0), spot);
}

float lamp(vec3 mirrored) {
  // One soft light, well off to a side so that it does not hide a number that
  // faces straight up. It slides over the ball as the ball crosses the table.
  vec2 hit = uPlace * 0.4 + LAMP_OFFSET + mirrored.xy / max(mirrored.z, 0.001) * LAMP_HEIGHT;
  float off = length(hit / LAMP_HALF_SIZE);
  return (1.0 - smoothstep(0.75, 1.15, off)) * step(0.0, mirrored.z);
}

void main() {
  vec2 p = (FlutterFragCoord().xy - uCenter) / uRadius;
  float reach = length(p);
  // About one device pixel on a phone.
  float pixel = 0.36 / uRadius;
  float cover = 1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, reach);
  if (cover <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec2 rim = reach > 0.999 ? p / reach * 0.999 : p;
  vec3 normal = vec3(rim, sqrt(1.0 - dot(rim, rim)));

  vec3 toLight = normalize(vec3(-0.34, -0.40, 1.0));
  float lit = 0.20 + 0.86 * max(dot(normal, toLight), 0.0);
  float low = 1.0 - normal.z;
  vec3 light = vec3(lit) + CLOTH * low * 0.5;
  vec3 color = paintOn(normal, pixel) * light;

  float fresnel = 0.04 + 0.96 * pow(1.0 - normal.z, 5.0);
  vec3 mirrored = 2.0 * normal.z * normal - vec3(0.0, 0.0, 1.0);
  vec3 room = mix(CLOTH * 0.55, vec3(0.16, 0.13, 0.11), smoothstep(-0.05, 0.1, mirrored.z));
  color = mix(color, room, fresnel) + vec3(1.0, 0.96, 0.9) * lamp(mirrored) * 0.8;

  fragColor = vec4(pow(clamp(color, 0.0, 1.0), vec3(1.0 / 2.2)) * cover, cover);
}
