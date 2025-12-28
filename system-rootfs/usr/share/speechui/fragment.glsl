precision mediump float;

#define PI 3.1415926535897932384626433832795
#define TWO_PI (2.0*PI)

varying vec2 v_texcoord;

uniform sampler2D u_image;
uniform float u_pos[2]; // Center position of the beam (0,1)
uniform float u_scale[2]; // Size of the beam in screen circumferences
uniform float u_alpha[2];
uniform vec4  u_barColor;
uniform float u_beamHeight;
uniform float u_barHeight;
uniform float u_barOffset;
#ifdef CIRCULAR_MODE
uniform float u_barFadeOutsideHeight;
uniform float u_barFadeInsideHeight;
#endif
#ifdef ROUNDED_CORNERS
uniform vec2  u_cornerRadius;
uniform float u_cornerStrokeWidth; // Stroke width of the corner, relative to u_cornerRadius
#endif
uniform float u_vignetteAlpha;

void main(void) {
    // Absolute position, <(-0.5, 0.5), (-0.5, 0.5)>
    vec2 delta = v_texcoord - vec2(0.5, 0.5);

#ifdef CIRCULAR_MODE
    // Distance from the edge (positive going inwards), (0, 0.5)
    float height = 0.5 - length(delta);
#else
    // Distance from the bottom edge (positive going up)
    float height = 1.0 - v_texcoord.y;
#endif

#ifdef CIRCULAR_MODE
    if (height < 0.0) {
        // Crop the outside of the circle.  Don't need this on round screen
        gl_FragColor = vec4(0,0,0,1);
        return;
    }
#endif

    // Draw the vignette
    vec4 color = vec4(0, 0, 0, 0.6 * u_vignetteAlpha);
#ifdef ENABLE_SCRIM
    if (v_texcoord.y > 0.9) {
        // everything in bottom 10% of small window should be 97% opacity
        color.a = 0.97 * u_vignetteAlpha;
    } else {
        // smooth blending from 97% opacity to 0% opacity
        color.a = min(smoothstep(0.0, 0.9, v_texcoord.y), 0.97 * u_vignetteAlpha);
    }
#endif

    // Draw the bar
    float barHeight = height - u_barOffset;
    float aboveBottom = step(0.0, barHeight);
    float belowTop = 1.0 - step(u_barHeight, barHeight);;
    vec4 c = u_barColor * aboveBottom * belowTop;

#ifdef CIRCULAR_MODE
    // Fade to transparent when we get close to the inner edge of the bar
    if (barHeight > u_barFadeInsideHeight) {
        // From u_barFadeInsideHeight to u_barHeight, interpolate to transparent
        float a = (barHeight - u_barFadeInsideHeight) / (u_barHeight - u_barFadeInsideHeight);
        c *= (1.0 - a);
    }
#endif
    color = color * (1.0 - c.a) + c;

    // Draw each beam
    float y = 1.0 - (barHeight / u_beamHeight);
    y *= aboveBottom;

#ifdef CIRCULAR_MODE
    float angle = atan(delta.x, delta.y);       // Angle from straight down, positive is CCW
    float tx = (angle / TWO_PI) + 0.5;          // Convert to horizontal equivalent
#else
    float tx = v_texcoord.x;                    // Offset from center, positive is right
#endif
    for (int i = 0 ; i < 2 ; i++) {
        float pos   = u_pos[i];                 // Target position of the beam
        float scale = u_scale[i];               // Width of the beam
        float x = (tx - pos) / scale + 0.5;     // Beam X-coordinate, centered on pos
        vec4 c = texture2D(u_image, vec2(x,y)); // Sample the beam image
        c *= u_alpha[i];                        // Apply beam alpha
        c *= step(0.0, y);                      // Ensure beam is not applied above u_beamHeight
        color = color * (1.0 - c.a) + c;        // Overlay c on color
    }

#ifdef CIRCULAR_MODE
    // Fade to black when we get close to the edge of the screen
    if (height < u_barFadeOutsideHeight) {
        float brightness = height / u_barFadeOutsideHeight;
        color.rgb *= vec3(brightness);
        color.a = mix(1.0, color.a, brightness);
    }
#endif

#ifdef ROUNDED_CORNERS
    // Vector pointing from origin to the pixel, in radius units. The corner pixels are vec2(1.0)
    vec2 origin = (abs(delta) - vec2(0.5)) / u_cornerRadius + vec2(1.0);
    float d = length(max(origin, 0.0));  // Distance from origin, 1.0 is the screen edge
    float o = length(min(origin, 0.0));  // Positive values mean we're not near the corner

    // Get dark near the corner, if d is positive
    float brightness = 1.0 - smoothstep(1.0 - u_cornerStrokeWidth / 2.0,
                                        1.0 + u_cornerStrokeWidth / 2.0, d);

    // The sides of the screen are on the edge, so they get a brightness of 0.5.
    // Counteract this effect by increasing brightness when the origin vector is negative.
    float fadeout = smoothstep(0.0, u_cornerStrokeWidth, o);
    brightness = mix(brightness, 1.0, fadeout);

    // Apply brightness
    color.rgb *= vec3(brightness);
    color.a = mix(1.0, color.a, brightness);
#endif

    gl_FragColor = clamp(color, vec4(0), vec4(1));
}

