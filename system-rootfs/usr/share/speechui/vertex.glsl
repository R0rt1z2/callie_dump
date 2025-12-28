attribute vec2 a_position;
attribute vec2 a_texcoord;

varying vec2 v_texcoord;

uniform mat4 u_transform_matrix;

void main(void) {
    v_texcoord = a_texcoord;
    gl_Position = u_transform_matrix * vec4(a_position, 0.0, 1.0);
}
