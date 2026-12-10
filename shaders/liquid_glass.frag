// Liquid glass for the floating tab bar, in the manner of Apple's (DESIGN.md
// §5; owner, 2026-12-10: "I want it to look like Apple's liquid glass").
//
// A BackdropFilter runs it over the backdrop (ImageFilter.shader, Impeller
// only), after a blur in the same filter. The engine sets uSize and
// uTexture; places on the backdrop come in pixels.
//
// What makes the look:
//  - The page shows through blurred, more vivid (saturation) and only a
//    little darkened, with a faint white sheen: bright and airy, not a
//    smoked slab.
//  - The middle is flat; only a narrow band at the rim bends the page, as
//    the glass curves away at its edge (Snell's law through a quarter
//    circle profile), red and blue a touch apart.
//  - A thin bright rim, brightest where it faces the top left or the
//    bottom right and fading between them.
//  - The selected tab's capsule (the lens) gets a rim of its own; its
//    frosted sheen is the pill drawn over the glass.

#version 460 core

precision highp float;

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// The bar: left, top, width, height; its corner radius; how wide the
// curved band at its rim is; how thick the glass is there (pixels).
uniform vec4 uRect;
uniform float uRadius;
uniform float uBevel;
uniform float uThickness;
// How much red's and blue's index differ from green's.
uniform float uDispersion;
// A darkening over what shows through (straight alpha), then a white sheen
// (0 to 1).
uniform vec4 uTint;
uniform float uSheen;
// How vivid what shows through becomes (1: as it is).
uniform float uSaturation;
// The bright rim: its width (pixels) and strength (0 to 1).
uniform float uRimWidth;
uniform float uRim;
// The selected tab's capsule: left, top, width, height; its corner radius;
// its rim's strength. Width 0: none.
uniform vec4 uLens;
uniform float uLensRadius;
uniform float uLensRim;

uniform sampler2D uTexture;

out vec4 fragColor;

const float kIndex = 1.5;

vec3 backdrop(vec2 px) {
  return texture(uTexture, clamp(px, vec2(0.5), uSize - 0.5) / uSize).rgb;
}

// Signed distance to a rounded rectangle (negative inside) and its outward
// direction at the nearest edge.
float shape(vec2 px, vec4 rect, float radius, out vec2 n) {
  vec2 half_size = rect.zw * 0.5;
  vec2 p = px - (rect.xy + half_size);
  vec2 q = abs(p) - half_size + radius;
  vec2 corner = max(q, 0.0);
  n = (corner.x > 0.0 || corner.y > 0.0)
          ? normalize(corner)
          : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  n *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  return length(corner) + min(max(q.x, q.y), 0.0) - radius;
}

// Where the eye's ray lands on the backdrop through the rim's curve: flat
// glass (more than uBevel in) doesn't move it.
vec2 landing(float d, vec2 n, float index) {
  float x = 1.0 - clamp(-d / uBevel, 0.0, 1.0);  // 0 flat, 1 at the edge
  float slope = x / sqrt(max(1.0 - x * x, 0.0025));
  vec3 normal = normalize(vec3(n * slope, 1.0));
  vec3 t = refract(vec3(0.0, 0.0, -1.0), normal, 1.0 / index);
  return t.xy / max(-t.z, 0.2) * uThickness;
}

// The bright rim along an edge at distance d facing n: brightest facing
// the top left and the bottom right.
float rim(float d, vec2 n) {
  float diagonal = abs(dot(n, vec2(-0.7071, -0.7071)));
  float light = 0.12 + 0.88 * diagonal * diagonal;
  float line = 1.0 - smoothstep(0.0, uRimWidth, -d);
  // A softer glow just inside the line.
  float glow = 1.0 - smoothstep(0.0, uRimWidth * 4.0, -d);
  return light * (line + 0.25 * glow);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 n;
  float d = shape(px, uRect, uRadius, n);

  vec3 seen;
  seen.r = backdrop(px + landing(d, n, kIndex - uDispersion)).r;
  seen.g = backdrop(px + landing(d, n, kIndex)).g;
  seen.b = backdrop(px + landing(d, n, kIndex + uDispersion)).b;
  float luma = dot(seen, vec3(0.2126, 0.7152, 0.0722));
  vec3 colour = clamp(mix(vec3(luma), seen, uSaturation), 0.0, 1.0);
  colour = mix(colour, uTint.rgb, uTint.a);
  colour += uSheen;
  colour += rim(d, n) * uRim;

  if (uLens.z > 0.0) {
    vec2 n_lens;
    float d_lens = shape(px, uLens, uLensRadius, n_lens);
    if (d_lens < 0.0) colour += rim(d_lens, n_lens) * uLensRim;
  }
  fragColor = vec4(min(colour, 1.0), 1.0);
}
