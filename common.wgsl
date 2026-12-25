// Mellow Shader v3.5 complete shared math, 6 color schemes, noise textures, sky, clouds, and sun/moon
// (MIT / Apache-2.0, original by TheCMK).

override color_scheme: u32 = 0u;
override min_light_amount: f32 = 0.15;
override moon_phase_influence: f32 = 0.30;
override sun_below_horizon: bool = false;
override bright_nights: bool = false;
override celestial_glow: bool = false;

const PI: f32 = 3.1415926535897;
const TAU: f32 = 6.2831853071794;
const ISOTROPIC_PHASE: f32 = 0.0795774715459; // 1 / (4 * PI)
// Mellow's SUN_PATH_ROTATION, -30 degrees; `[sky] sun_path_rotation` in the manifest turns the sun itself.
const SUN_PATH_COS: f32 = 0.8660254;
const SUN_PATH_SIN: f32 = -0.5;

struct SkyPalette {
    top: vec3<f32>,
    ground: vec3<f32>,
}

struct LightColors {
    ambient: vec3<f32>,
    direct: vec3<f32>,
}

struct WaterScheme {
    rgb_srgb: vec3<f32>,
    alpha: f32,
    biome_contrib: f32,
}

fn get_luminance(c: vec3<f32>) -> f32 {
    return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
}

// Mellow's exact cubic sRGB-to-linear polynomial (to_linear macro)
fn to_linear(c: vec3<f32>) -> vec3<f32> {
    let x = max(c, vec3<f32>(0.0));
    return x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878);
}

// Horizon decodes vanilla's colours with a 2.2 power; Mellow with its polynomial, which is brighter in the darks
fn vanilla_color(c: vec3<f32>) -> vec3<f32> {
    return to_linear(pow(max(c, vec3<f32>(0.0)), vec3<f32>(1.0 / 2.2)));
}

fn pow2(x: f32) -> f32 { return x * x; }
fn pow4(x: f32) -> f32 { let x2 = x * x; return x2 * x2; }

fn fogify(x: f32, w: f32) -> f32 {
    return w / (x * x + w);
}

fn linstep(a: f32, b: f32, x: f32) -> f32 {
    return clamp((x - a) / max(b - a, 0.0001), 0.0, 1.0);
}

fn apply_saturation(c: vec3<f32>, sat: f32) -> vec3<f32> {
    return mix(vec3<f32>(get_luminance(c)), c, sat);
}

fn mix_preserve_c1lum(c1: vec3<f32>, c2: vec3<f32>, weight: f32) -> vec3<f32> {
    let l1 = get_luminance(c1);
    let cmixed = mix(c1, c2, weight);
    let l = get_luminance(cmixed) + 1e-9;
    return cmixed * (l1 / l);
}

fn rgb_to_hsv(c: vec3<f32>) -> vec3<f32> {
    let K = vec4<f32>(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    let p = mix(vec4<f32>(c.bg, K.wz), vec4<f32>(c.gb, K.xy), step(c.b, c.g));
    let q = mix(vec4<f32>(p.xyw, c.r), vec4<f32>(c.r, p.yzx), step(p.x, c.r));
    let d = q.x - min(q.w, q.y);
    let e = 1.0e-10;
    return vec3<f32>(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

fn hsv_to_rgb(c: vec3<f32>) -> vec3<f32> {
    let K = vec4<f32>(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    let p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, vec3<f32>(0.0), vec3<f32>(1.0)), c.y);
}

fn rotate_2d(v: vec2<f32>, a: f32) -> vec2<f32> {
    let c = cos(a);
    let s = sin(a);
    return vec2<f32>(v.x * c - v.y * s, v.x * s + v.y * c);
}

// Mellow's exact xlf_phase (clrwl_gbuffers.fsh:484-491)
fn xlf_phase(angle: f32, g: f32) -> f32 {
    let g2 = g * g;
    let denom = max(1.0 + g2 - 2.0 * g * angle, 0.001);
    let result = 1.5 * ((1.0 - g2) / (2.0 + g2)) * ((1.0 + angle * angle) / denom) + g * angle;
    return result / (4.0 * PI);
}

// Mellow's exact get_min_light (tonemap.glsl:105-110)
fn get_min_light() -> vec3<f32> {
    let ml = clamp(min_light_amount + frame.brightness * 0.1 - 0.1, 0.0, 0.5);
    var lin = to_linear(vec3<f32>(ml)).x;
    lin += frame.night_vision / 7.0;
    return vec3<f32>(lin);
}

// Interleaved gradient noise (noise.glsl)
fn ign(pos: vec2<f32>) -> f32 {
    return fract(52.9829189 * fract(0.06711056 * pos.x + 0.00583715 * pos.y));
}

fn hash21(p: vec2<f32>) -> f32 {
    let p3 = fract(vec3<f32>(p.x, p.y, p.x) * 0.1031);
    let d = dot(p3, vec3<f32>(p3.y + 33.33, p3.z + 33.33, p3.x + 33.33));
    return fract((p3.x + p3.y) * d);
}

// Mellow's exact cloud noise sampling cloud_noise+normal.png (clrwl_gbuffers.fsh:681-685)
fn mellow_noise(coords: vec2<f32>) -> f32 {
    let base = textureSampleLevel(noisetex, noisetex_sampler, coords / 256.0 * 0.75, 0.0).r;
    let detail = textureSampleLevel(noisetex, noisetex_sampler, coords / 256.0 * 5.0, 0.0).r * 0.1;
    return max(base - detail, 0.0);
}

// Mellow's exact fbm_fast for The End auroras (gbuffers_water.fsh:796-805)
fn fbm_fast_2(x_in: vec2<f32>) -> f32 {
    var x = x_in;
    var v = 0.0;
    var a = 0.5;
    let c = cos(0.5);
    let s = sin(0.5);
    for (var i = 0; i < 2; i++) {
        v += a * textureSampleLevel(noisetex, noisetex_sampler, x / 256.0, 0.0).r;
        x = vec2<f32>(x.x * c - x.y * s, x.x * s + x.y * c) * 2.0 + vec2<f32>(100.0);
        a *= 0.5;
    }
    return v;
}

// Mellow's exact water normal noise sampling cloud_noise+normal.png & water.png (gbuffers_water.fsh:789-795)
fn mellow_noise_water(coords_in: vec2<f32>) -> vec2<f32> {
    var coords = coords_in;
    var n = (textureSampleLevel(noisetex, noisetex_sampler, (coords - frame.time * 0.2) / 12.0, 0.0).gb * 2.0 - 1.0) * 0.1;
    coords.y += sin(coords.x / 10.0) * 4.0;
    n += (textureSampleLevel(watertex, watertex_sampler, (coords + frame.time * 0.6) / 48.0, 0.0).gb * 2.0 - 1.0) * 0.7;
    return n;
}

// Mellow's exact time-of-day weights from shaders.properties:234-237:
// (sunriseStrength, dayStrength, sunsetStrength, nightStrength)
fn time_weights() -> vec4<f32> {
    let time_angle = fract(frame.day_time);
    let is_night_half = select(0.0, 1.0, time_angle >= 0.5);
    let s = min(abs(sin(time_angle * TAU)) * 2.0, 1.0);
    let night = s * is_night_half;
    let day = s * (1.0 - is_night_half);
    let is_sunset_window = select(0.0, 1.0, time_angle >= (1.0 / 3.0) && time_angle < (2.0 / 3.0));
    let sunset = max(1.0 - night - day, 0.0) * is_sunset_window;
    let sunrise = max(1.0 - night - day, 0.0) * (1.0 - is_sunset_window);
    return vec4<f32>(sunrise, day, sunset, night);
}

// Mellow's exact sunAngleAtHome LHeight (shaders.properties:216-219)
fn mellow_lheight() -> f32 {
    let d = fract(frame.day_time) - 0.25;
    let e = 0.5 - cos(d * 3.1415) * 0.5;
    let time_thing = (d * 2.0 + e) / 3.0;
    let sun_angle_home = select(time_thing - 0.75, time_thing + 0.25, time_thing < 0.75);
    return sin(sun_angle_home * TAU);
}

// Mellow's six colour schemes (lib/colors.glsl), sRGB: Default, Vanilla Plus, Muted, Pastel, Cool, Warm.
fn pal_torch() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(1.1, 0.9, 0.7); }
        case 2u: { return vec3<f32>(1.3, 0.9, 0.55); }
        case 3u: { return vec3<f32>(0.8, 0.7, 0.6); }
        case 4u: { return vec3<f32>(1.3, 0.93, 0.55); }
        case 5u: { return vec3<f32>(1.15, 0.77, 0.5); }
        default: { return vec3<f32>(1.0, 0.75, 0.5); }
    }
}
fn pal_noon() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(1.05, 1.0, 1.0); }
        case 2u: { return vec3<f32>(1.2, 1.1, 0.95); }
        case 3u: { return vec3<f32>(0.97, 0.82, 0.77); }
        case 4u: { return vec3<f32>(1.0, 0.95, 1.0); }
        case 5u: { return vec3<f32>(0.85, 0.8, 0.73); }
        default: { return vec3<f32>(1.2, 1.1, 1.0); }
    }
}
fn pal_sunrise() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.9, 0.73, 0.5); }
        case 2u: { return vec3<f32>(0.8, 0.55, 0.35); }
        case 3u: { return vec3<f32>(0.86, 0.76, 0.75); }
        case 4u: { return vec3<f32>(0.7, 0.67, 0.6); }
        case 5u: { return vec3<f32>(1.1, 0.9, 0.7); }
        default: { return vec3<f32>(0.8, 0.6, 0.4); }
    }
}
fn pal_sunset() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.9, 0.73, 0.5); }
        case 2u: { return vec3<f32>(0.8, 0.55, 0.35); }
        case 3u: { return vec3<f32>(0.94, 0.82, 0.93); }
        case 4u: { return vec3<f32>(0.7, 0.67, 0.6); }
        case 5u: { return vec3<f32>(0.97, 0.82, 0.65); }
        default: { return vec3<f32>(0.8, 0.5, 0.2); }
    }
}
fn pal_moon() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.36, 0.36, 0.45); }
        case 2u: { return vec3<f32>(0.2, 0.25, 0.35); }
        case 3u: { return vec3<f32>(0.18, 0.18, 0.36); }
        case 4u: { return vec3<f32>(0.4, 0.45, 0.65); }
        case 5u: { return vec3<f32>(0.13, 0.15, 0.18); }
        default: { return vec3<f32>(0.4, 0.4, 0.5); }
    }
}
fn pal_top_noon() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.25, 0.38, 0.7); }
        case 2u: { return vec3<f32>(0.2, 0.35, 0.55); }
        case 3u: { return vec3<f32>(0.23, 0.46, 0.75); }
        case 4u: { return vec3<f32>(0.11, 0.32, 0.6); }
        case 5u: { return vec3<f32>(0.0, 0.33, 0.25); }
        default: { return vec3<f32>(0.17, 0.35, 0.7); }
    }
}
fn pal_top_sunrise() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.22, 0.37, 0.67); }
        case 2u: { return vec3<f32>(0.1, 0.25, 0.4); }
        case 3u: { return vec3<f32>(0.2, 0.39, 0.66); }
        case 4u: { return vec3<f32>(0.05, 0.25, 0.6); }
        case 5u: { return vec3<f32>(0.16, 0.32, 0.05); }
        default: { return vec3<f32>(0.0, 0.3, 0.5); }
    }
}
fn pal_top_sunset() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.2, 0.25, 0.6); }
        case 2u: { return vec3<f32>(0.1, 0.25, 0.4); }
        case 3u: { return vec3<f32>(0.2, 0.42, 0.73); }
        case 4u: { return vec3<f32>(0.05, 0.25, 0.6); }
        case 5u: { return vec3<f32>(0.0, 0.29, 0.13); }
        default: { return vec3<f32>(0.0, 0.15, 0.25); }
    }
}
fn pal_top_night() -> vec3<f32> {
    switch color_scheme {
        case 3u: { return vec3<f32>(0.0, 0.0, 0.015); }
        case 4u: { return vec3<f32>(0.0, 0.06, 0.17); }
        case 5u: { return vec3<f32>(0.02, 0.095, 0.115); }
        default: { return vec3<f32>(0.0, 0.025, 0.075); }
    }
}
fn pal_gnd_noon() -> vec3<f32> {
    switch color_scheme {
        case 2u: { return vec3<f32>(0.57, 0.6, 0.63); }
        case 3u: { return vec3<f32>(0.6, 0.63, 0.7); }
        case 4u: { return vec3<f32>(0.56, 0.6, 0.85); }
        case 5u: { return vec3<f32>(0.43, 0.48, 0.58); }
        default: { return vec3<f32>(0.5, 0.55, 0.6); }
    }
}
fn pal_gnd_sunrise() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.5, 0.52, 0.57); }
        case 2u: { return vec3<f32>(0.42, 0.38, 0.45); }
        case 3u: { return vec3<f32>(0.54, 0.6, 0.63); }
        case 4u: { return vec3<f32>(0.5, 0.53, 0.57); }
        case 5u: { return vec3<f32>(0.48, 0.47, 0.42); }
        default: { return vec3<f32>(0.5, 0.4, 0.38); }
    }
}
fn pal_gnd_sunset() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.52, 0.45, 0.4); }
        case 2u: { return vec3<f32>(0.42, 0.38, 0.45); }
        case 3u: { return vec3<f32>(0.5, 0.5, 0.55); }
        case 4u: { return vec3<f32>(0.5, 0.53, 0.57); }
        case 5u: { return vec3<f32>(0.5, 0.5, 0.47); }
        default: { return vec3<f32>(0.3, 0.25, 0.25); }
    }
}
fn pal_gnd_night() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.07, 0.1, 0.13); }
        case 2u: { return vec3<f32>(0.17, 0.2, 0.25); }
        case 3u: { return vec3<f32>(0.09, 0.11, 0.19); }
        case 4u: { return vec3<f32>(0.22, 0.33, 0.45); }
        case 5u: { return vec3<f32>(0.11, 0.16, 0.21); }
        default: { return vec3<f32>(0.15, 0.2, 0.25); }
    }
}
fn pal_glare() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.75, 0.5, 0.0); }
        case 2u: { return vec3<f32>(0.7, 0.45, 0.0); }
        case 4u: { return vec3<f32>(0.6, 0.5, 0.0); }
        default: { return vec3<f32>(0.8, 0.45, 0.0); }
    }
}
fn pal_nether_ambient() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.4, 0.32, 0.3); }
        case 2u: { return vec3<f32>(0.25, 0.2, 0.22); }
        case 3u: { return vec3<f32>(0.68, 0.64, 0.78); }
        default: { return vec3<f32>(0.48, 0.24, 0.18); }
    }
}
fn pal_end_ambient() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.3, 0.3, 0.35); }
        case 3u: { return vec3<f32>(0.52, 0.31, 0.7); }
        case 4u: { return vec3<f32>(0.17, 0.2, 0.23); }
        default: { return vec3<f32>(0.2, 0.17, 0.25); }
    }
}
fn pal_end_direct() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.25, 0.3, 0.3); }
        case 2u: { return vec3<f32>(0.12, 0.1, 0.2); }
        case 4u: { return vec3<f32>(0.23, 0.25, 0.45); }
        default: { return vec3<f32>(0.3, 0.23, 0.45); }
    }
}
fn pal_end_sky() -> vec3<f32> {
    switch color_scheme {
        case 1u: { return vec3<f32>(0.12, 0.1, 0.15); }
        case 2u: { return vec3<f32>(0.15, 0.12, 0.17); }
        case 3u: { return vec3<f32>(0.19, 0.06, 0.24); }
        case 4u: { return vec3<f32>(0.0, 0.1, 0.2); }
        default: { return vec3<f32>(0.15, 0.1, 0.2); }
    }
}
fn pal_end_aurora1() -> vec3<f32> {
    switch color_scheme {
        case 3u: { return vec3<f32>(0.4, 0.34, 0.55); }
        case 4u: { return vec3<f32>(0.0, 0.55, 0.35); }
        default: { return vec3<f32>(0.0, 0.45, 0.25); }
    }
}
fn pal_end_aurora2() -> vec3<f32> {
    switch color_scheme {
        case 3u: { return vec3<f32>(0.65, 0.21, 0.7); }
        case 4u: { return vec3<f32>(0.6, 0.45, 0.15); }
        default: { return vec3<f32>(0.45, 0.3, 0.1); }
    }
}
fn pal_water() -> vec3<f32> {
    switch color_scheme {
        case 2u: { return vec3<f32>(0.0, 0.1, 0.2); }
        case 3u: { return vec3<f32>(0.2, 0.25, 0.1); }
        case 4u: { return vec3<f32>(0.0, 0.25, 0.05); }
        case 5u: { return vec3<f32>(0.0, 0.32, 0.0); }
        default: { return vec3<f32>(0.0, 0.35, 0.25); }
    }
}
fn pal_amb_sunrise() -> f32 {
    switch color_scheme {
        case 1u: { return 0.5; }
        case 3u: { return 0.7; }
        default: { return 0.4; }
    }
}
fn pal_amb_noon() -> f32 {
    switch color_scheme {
        case 1u: { return 0.5; }
        case 2u: { return 0.5; }
        case 3u: { return 0.75; }
        case 4u: { return 0.4; }
        case 5u: { return 0.65; }
        default: { return 0.55; }
    }
}
fn pal_amb_sunset() -> f32 {
    switch color_scheme {
        case 1u: { return 0.5; }
        case 2u: { return 0.5; }
        case 3u: { return 0.75; }
        case 4u: { return 0.4; }
        case 5u: { return 0.55; }
        default: { return 0.45; }
    }
}
fn pal_amb_night() -> f32 {
    switch color_scheme {
        case 1u: { return 0.3; }
        case 3u: { return 0.1; }
        default: { return 0.2; }
    }
}
fn pal_water_alpha() -> f32 {
    switch color_scheme {
        case 1u: { return 0.6; }
        case 2u: { return 0.6; }
        case 3u: { return 0.7; }
        case 4u: { return 0.7; }
        case 5u: { return 0.7; }
        default: { return 0.4; }
    }
}
fn pal_water_biome() -> f32 {
    switch color_scheme {
        case 1u: { return 0.7; }
        case 2u: { return 0.0; }
        default: { return 0.5; }
    }
}
fn pal_sky_biome() -> f32 {
    switch color_scheme {
        case 1u: { return 0.8; }
        default: { return 0.3; }
    }
}

fn mellow_water_scheme() -> WaterScheme {
    return WaterScheme(pal_water(), pal_water_alpha(), pal_water_biome());
}

// Mellow reads the lightmap at level * 0.9375 + 0.03125 and then stretches it (util.glsl:158, lighting.glsl:4)
fn mellow_lightmap(level: f32) -> f32 {
    return max((level * 0.9375 + 0.03125) * 1.06667 - 0.0625, 0.0);
}

// Block light colour: Mellow's torch colour, turned toward a nearby coloured source. A plain torch stays exactly
// Mellow's: `[[lights]]` gives it (1.0, 0.75, 0.5), which this divides out.
fn mellow_torch(grid: vec4<f32>, enabled: bool) -> vec3<f32> {
    let torch = to_linear(pal_torch());
    if !enabled || grid.a <= 0.01 {
        return torch;
    }
    let plain = pow(vec3<f32>(1.0, 0.75, 0.5), vec3<f32>(2.2));
    return mix(torch, torch * grid.rgb / plain, clamp(grid.a, 0.0, 1.0));
}

// Mellow's SKY_TOP and SKY_GROUND across all 6 Color Schemes (colors.glsl + light_colors.vsh)
fn mellow_sky_palette() -> SkyPalette {
    let w = time_weights();
    var top = to_linear(pal_top_sunrise()) * w.x + to_linear(pal_top_noon()) * w.y + to_linear(pal_top_sunset()) * w.z + to_linear(pal_top_night()) * w.w;
    var ground = to_linear(pal_gnd_sunrise()) * w.x + to_linear(pal_gnd_noon()) * w.y + to_linear(pal_gnd_sunset()) * w.z + to_linear(pal_gnd_night()) * w.w;

    top = mix_preserve_c1lum(top, vanilla_color(frame.sky_color), pal_sky_biome());

    let desat = (1.0 - frame.rain * 0.5) * (1.0 - frame.thunder * 0.66);
    let darken = (1.0 - frame.rain * 0.33) * (1.0 - frame.thunder * 0.5);
    top = apply_saturation(top, desat) * darken;
    ground = ground * darken;
    return SkyPalette(top, ground);
}

// Mellow's exact SUN_AMBIENT and SUN_DIRECT across all 6 Color Schemes (light_colors.vsh)
fn mellow_light_colors() -> LightColors {
    if frame.dimension == -1 {
        return LightColors(to_linear(pal_nether_ambient()), vec3<f32>(0.0));
    }
    if frame.dimension == 1 {
        return LightColors(to_linear(pal_end_ambient()), to_linear(pal_end_direct()));
    }
    if frame.dimension != 0 {
        return LightColors(max(get_min_light(), vanilla_color(frame.fog_color)), vec3<f32>(0.0));
    }

    let w = time_weights();
    let nv = frame.night_vision * 0.25;
    // "Bright Nights" is Softlight's own: a stronger, bluer moon than Mellow's.
    let amb_night = pal_amb_night() + select(0.0, 0.09, bright_nights);
    let s_moon = pal_moon() * select(vec3<f32>(1.0), vec3<f32>(1.375, 1.55, 1.64), bright_nights);

    let amb_scalar = pal_amb_sunrise() * w.x + pal_amb_noon() * w.y + pal_amb_sunset() * w.z + (amb_night + nv) * w.w;
    let sun_ambient = to_linear(vec3<f32>(amb_scalar));

    let lheight = mellow_lheight();
    var sun_direct = vec3<f32>(0.0);
    if lheight > 0.0 {
        sun_direct = to_linear(pal_sunrise()) * w.x + to_linear(pal_noon()) * w.y + to_linear(pal_sunset()) * w.z;
    } else {
        sun_direct = to_linear(s_moon);
        // Exact MoonPhaseFactor from light_colors.vsh:76-78 using Horizon's frame.moon_phase
        let mpi_div2 = moon_phase_influence * 0.5;
        let moon_phase_factor = cos(f32(frame.moon_phase) / 8.0 * TAU) * mpi_div2 + (1.0 - mpi_div2);
        sun_direct *= moon_phase_factor;
    }
    sun_direct *= smoothstep(0.0, 0.2, abs(lheight));

    let desat = (1.0 - frame.rain * 0.5) * (1.0 - frame.thunder * 0.5);
    let darken = (1.0 - frame.rain * 0.5) * (1.0 - frame.thunder * 0.75);
    sun_direct = apply_saturation(sun_direct, desat) * darken;
    return LightColors(sun_ambient, sun_direct);
}

fn get_sun_glare(dist_dot: f32) -> vec3<f32> {
    let w = time_weights();
    let glare_col = to_linear(pal_glare());
    let darken = (1.0 - frame.rain * 0.33) * (1.0 - frame.thunder * 0.75);
    let vis = pow2(w.x + w.z);
    return glare_col * darken * pow2(dist_dot * 0.5 + 0.5) * vis;
}

// Mellow's exact get_end_sky (sky.glsl:150-176)
fn get_mellow_end_sky(dir: vec3<f32>) -> vec3<f32> {
    let sky_t = to_linear(pal_end_sky());
    let sky_g1 = to_linear(pal_end_aurora1());
    let sky_g2 = to_linear(pal_end_aurora2());

    let rot1 = rotate_2d(dir.xz, frame.time * 0.02);
    let rot2 = rotate_2d(dir.xz, -frame.time * 0.007);
    let n1 = fbm_fast_2(rot1 * 160.0);
    let n2 = fbm_fast_2(rot2 * 280.0);
    let vert = 1.0 - abs(dir.y);
    var sky_g = (sky_g1 * n1 + sky_g2 * n2) * vert;

    // The End flash lights the curtains on its side of the sky (sky.glsl:165-169)
    if frame.end_flash > 0.0 {
        let flash_dist = distance(dir.xz, frame.end_flash_direction.xz);
        sky_g *= 1.0 + max(0.0, 5.0 - flash_dist * 8.0) * frame.end_flash;
    }

    var final_col = sky_t + sky_g * fogify(dir.y + 0.2, 0.05);
    final_col *= 1.0 - fogify(max(dir.y + 0.2, 0.0), 0.02);
    return final_col;
}

// Mellow's procedural night & End sky stars (sky.glsl:87-109, deferred1.fsh:39-43)
fn get_mellow_stars(dir: vec3<f32>, enabled: bool) -> vec3<f32> {
    if !enabled || dir.y <= 0.0 || (frame.dimension != 0 && frame.dimension != 1) {
        return vec3<f32>(0.0);
    }
    let w = time_weights();
    let night_vis = select(1.0, w.w, frame.dimension == 0);
    if night_vis <= 0.001 {
        return vec3<f32>(0.0);
    }
    let star_coord = dir / (dir.y + length(dir.xz)) + vec3<f32>(frame.time * 0.001, 0.0, 0.0);
    let star_scale = 512.0;
    let cell = floor(star_coord.xz * star_scale);
    let vis = smoothstep(0.0, 0.1, star_coord.y) * night_vis;
    // Mellow's own random(), so the same stars come out (util.glsl:1-3)
    let n = fract(sin(dot(cell / star_scale, vec2<f32>(12.9898, 78.233))) * 43758.5453);
    let s = max(0.0, n - 1.0 + 0.004) * 100.0 * vis * 0.5;
    return vec3<f32>(0.5) * s;
}

// Mellow's exact get_sky_main (sky.glsl:79-85, 178-193)
fn get_mellow_sky(dir: vec3<f32>) -> vec3<f32> {
    if frame.dimension == -1 {
        let f = vanilla_color(frame.fog_color) + vec3<f32>(1e-6);
        return mix(f, normalize(f), 0.4) / 3.0;
    }
    if frame.dimension == 1 {
        return get_mellow_end_sky(dir);
    }
    if frame.dimension != 0 {
        return vanilla_color(frame.fog_color) * mix(1.0, fogify(max(dir.y + 0.2, 0.0), 0.02), 0.7);
    }
    var pal = mellow_sky_palette();
    let glare = get_sun_glare(dot(dir, frame.sun_direction));
    let up = max(dir.y + 0.1, 0.0);
    return mix(pal.top, pal.ground + glare, fogify(up, 0.03));
}

// Into the frame of the sun's tilted path, where Mellow's square sun and moon are axis-aligned (sky.glsl:42-52)
fn sun_path_space(v: vec3<f32>) -> vec3<f32> {
    return vec3<f32>(v.x, v.y * SUN_PATH_COS - v.z * SUN_PATH_SIN, v.y * SUN_PATH_SIN + v.z * SUN_PATH_COS);
}

// How far `dir` is from a square body's centre, along and across its path. Mellow compares x, y and z apart, which
// is this at noon and at the horizon but stretches the square by up to 1.4 between them: here its size holds all day.
fn square_distance(dir: vec3<f32>, body: vec3<f32>) -> f32 {
    if dot(dir, body) <= 0.0 {
        return 2.0;
    }
    let d = sun_path_space(dir);
    let b = sun_path_space(body);
    return max(abs(d.x * b.y - d.y * b.x), abs(d.z - b.z));
}

fn get_mellow_sun_moon(dir: vec3<f32>, use_round: bool) -> vec3<f32> {
    if frame.dimension != 0 {
        return vec3<f32>(0.0);
    }
    let sun_color = vec3<f32>(5.0, 3.5, 0.8);
    let moon_color = vec3<f32>(1.0, 1.5, 2.5);
    let sun_horizon = select(smoothstep(-0.02, 0.12, frame.sun_direction.y), 1.0, sun_below_horizon);
    let moon_horizon = select(smoothstep(-0.02, 0.12, frame.moon_direction.y), 1.0, sun_below_horizon);
    var sun_col = vec3<f32>(0.0);
    var moon_col = vec3<f32>(0.0);

    // Softlight's own soft glow around the bodies, off by default: Mellow has none
    if celestial_glow {
        sun_col += vec3<f32>(0.55, 0.34, 0.14) * pow(max(dot(dir, frame.sun_direction), 0.0), 48.0);
        moon_col += vec3<f32>(0.10, 0.16, 0.30) * pow(max(dot(dir, frame.moon_direction), 0.0), 64.0);
    }

    if use_round {
        let d_sun = dot(dir, frame.sun_direction) * 0.5 + 0.5;
        sun_col += sun_color * (1.0 - smoothstep(0.0, 0.0015, 1.0 - d_sun));
        moon_col += moon_color * smoothstep(0.9995, 1.0, 1.0 - d_sun);
    } else {
        sun_col += sun_color * (1.0 - linstep(0.05, 0.07, square_distance(dir, frame.sun_direction)));
        moon_col += moon_color * (1.0 - linstep(0.04, 0.05, square_distance(dir, frame.moon_direction)));
    }

    var col = sun_col * sun_horizon + moon_col * moon_horizon;
    col *= 1.0 - frame.rain;
    if !sun_below_horizon {
        col *= smoothstep(-0.03, 0.2, dir.y);
    }
    return col;
}

// Mellow's exact get_clouds_wispy (clouds.glsl:39-55)
fn get_mellow_clouds_wispy_layer(dir: vec3<f32>) -> vec4<f32> {
    if dir.y <= 0.005 || frame.dimension != 0 {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    let wind = vec2<f32>(0.1, 0.05) * frame.time;
    let proj = dir.xz / dir.y;
    let disp = textureSampleLevel(noisetex, noisetex_sampler, (proj + wind) * 0.01, 0.0).r;
    let d = disp * 2.56; // noiseTextureResolution (256) * 0.01
    var n = textureSampleLevel(noisetex, noisetex_sampler, (proj + d) / 256.0 * 10.0, 0.0).b;
    n = pow(n, 6.0);
    n -= textureSampleLevel(noisetex, noisetex_sampler, (proj - d * 0.5) / 256.0 * 80.0, 0.0).g * 0.05;
    n = max(0.0, n);

    let transmittance = exp(-n * 2.5);
    var pal = mellow_sky_palette();
    var lc = mellow_light_colors();
    let glare = get_sun_glare(dot(dir, frame.sun_direction));
    let vdotl = dot(dir, frame.light_direction);
    let mie = max(xlf_phase(vdotl, 0.7), 1.0 / PI);
    let scattering = (mie * lc.direct + pal.ground * 4.0 * ISOTROPIC_PHASE + glare) * (1.0 - transmittance) * 2.0;
    return vec4<f32>(scattering, transmittance);
}

// Mellow's exact get_clouds_flat (clouds.glsl:5-37)
fn get_mellow_clouds_flat_layer(dir: vec3<f32>) -> vec4<f32> {
    if dir.y <= 0.0 || frame.dimension != 0 {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    var cloud_pos = dir.xz / (dir.y + length(dir.xz) / 6.0);
    cloud_pos += frame.camera_position.xz / 512.0;
    cloud_pos = cloud_pos * 32.0;

    var n = mellow_noise(cloud_pos);
    let cloud_amount = 0.22 + (frame.rain + frame.thunder) / 5.0;
    n *= smoothstep(0.0, 0.4 - 0.24, n - 0.6 + cloud_amount);
    if n < 0.01 {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }

    let absorption = mellow_noise(cloud_pos + frame.light_direction.xz * 8.0);
    let density = 1.5;

    var pal = mellow_sky_palette();
    var lc = mellow_light_colors();
    let glare = get_sun_glare(dot(dir, frame.sun_direction));

    let cloud_color_raw = pal.ground * 2.0 + glare;
    var cloud_color = cloud_color_raw * 0.25 / PI;

    let vdotl = dot(dir, frame.light_direction);
    let mie_phase = max(xlf_phase(vdotl, 0.7) * 1.5, 1.0 / PI);
    cloud_color += lc.direct * mie_phase * exp(-absorption * 1.5 * density);

    let transmittance = exp(-n * density);
    return vec4<f32>(cloud_color * n * density, transmittance);
}

// Mellow's exact get_clouds (clouds.glsl:211-237)
fn get_mellow_clouds(dir: vec3<f32>, sky_col_in: vec3<f32>, style: u32, double_layer: bool) -> vec3<f32> {
    if style == 2u || dir.y <= 0.0 || frame.dimension != 0 {
        return sky_col_in;
    }
    let og_color = sky_col_in;
    var sky_col = sky_col_in;

    if double_layer {
        let w_layer = get_mellow_clouds_wispy_layer(dir);
        sky_col = sky_col * w_layer.a + w_layer.rgb;
    }

    var c_layer = vec4<f32>(0.0, 0.0, 0.0, 1.0);
    if style == 0u {
        c_layer = get_mellow_clouds_flat_layer(dir);
    } else if style == 1u {
        c_layer = get_mellow_clouds_wispy_layer(dir);
    }
    sky_col = sky_col * c_layer.a + c_layer.rgb;

    return mix(og_color, sky_col, linstep(0.0, 0.2, dir.y) * (0.24 + 0.5));
}

// Bloom's shrinking step: 13 taps with fixed weights, so bright edges neither flicker nor show a dot pattern
// (Mellow's blur6x6, bloom.glsl). `texel` is one texel of `t`.
fn bloom_shrink(t: texture_2d<f32>, s: sampler, uv: vec2<f32>, texel: vec2<f32>) -> vec3<f32> {
    var c = textureSampleLevel(t, s, uv, 0.0).rgb;
    for (var i = 0; i < 4; i++) {
        let corner = vec2<f32>(f32(i & 1) * 2.0 - 1.0, f32(i >> 1u) * 2.0 - 1.0);
        let side = select(vec2<f32>(corner.x, 0.0), vec2<f32>(0.0, corner.x), i > 1);
        c += textureSampleLevel(t, s, uv + corner * texel, 0.0).rgb * 0.5;
        c += textureSampleLevel(t, s, uv + corner * texel * 2.0, 0.0).rgb * 0.125;
        c += textureSampleLevel(t, s, uv + side * texel * 2.0, 0.0).rgb * 0.25;
    }
    return c / 4.5;
}

// One direction of a Gaussian blur; `sigma` is a vector in uv units.
fn bloom_blur(t: texture_2d<f32>, s: sampler, uv: vec2<f32>, sigma: vec2<f32>) -> vec3<f32> {
    var c = textureSampleLevel(t, s, uv, 0.0).rgb;
    var total = 1.0;
    for (var i = 1; i <= 8; i++) {
        let x = f32(i) * 0.32;
        let w = exp(-0.5 * x * x);
        c += (textureSampleLevel(t, s, uv + sigma * x, 0.0).rgb + textureSampleLevel(t, s, uv - sigma * x, 0.0).rgb) * w;
        total += 2.0 * w;
    }
    return c / total;
}
