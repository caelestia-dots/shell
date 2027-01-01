#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
};

layout(binding = 1) uniform sampler2D from;
layout(binding = 2) uniform sampler2D to;

const float dots = 20.0;

void main() {
    vec2 uv = qt_TexCoord0;
    bool nextImage = progress >= 1.0
        || distance(fract(uv * dots), vec2(0.5)) < progress / distance(uv, vec2(0.0));
    fragColor = (nextImage ? texture(to, uv) : texture(from, uv)) * qt_Opacity;
}
