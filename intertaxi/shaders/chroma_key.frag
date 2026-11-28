#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform sampler2D uImage;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 color = texture(uImage, uv);

  float strongestOtherChannel = max(color.r, color.b);
  float greenScreen = color.g - strongestOtherChannel;
  float alpha = 1.0 - smoothstep(0.10, 0.26, greenScreen);

  // Reduce green spill in the partially transparent edge pixels.
  float spill = clamp((greenScreen - 0.02) * 4.0, 0.0, 1.0);
  color.g -= spill * max(greenScreen, 0.0);

  float outputAlpha = color.a * alpha;
  fragColor = vec4(color.rgb * outputAlpha, outputAlpha);
}
