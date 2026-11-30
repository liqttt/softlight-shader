// Mellow Shader v3.5 complete shared math, 6 color schemes, noise textures, sky, clouds, and sun/moon
// (MIT / Apache-2.0, original by TheCMK).

override color_scheme: u32 = 0u;
override min_light_amount: f32 = 0.15;
override moon_phase_influence: f32 = 0.30;
override sun_below_horizon: bool = false;

const PI: f32 = 3.1415926535897;
const TAU: f32 = 6.2831853071794;
const ISOTROPIC_PHASE: f32 = 0.0795774715459; // 1 / (4 * PI)
const SUN_TILT_RAD: f32 = -0.52359878; // -30 degrees (Mellow default SUN_PATH_ROTATION)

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

// Mellow's water color parameters for all 6 Color Schemes (colors.glsl:1-579)
fn mellow_water_scheme() -> WaterScheme {
    if color_scheme == 1u { // Vanilla Plus
        return WaterScheme(vec3<f32>(0.0, 0.35, 0.25), 0.60, 0.70);
    }
    if color_scheme == 2u { // Muted
        return WaterScheme(vec3<f32>(0.0, 0.10, 0.20), 0.60, 0.00);
    }
    if color_scheme == 3u { // Pastel
        return WaterScheme(vec3<f32>(0.20, 0.25, 0.10), 0.70, 0.50);
    }
    if color_scheme == 4u { // Cool
        return WaterScheme(vec3<f32>(0.0, 0.25, 0.25), 0.40, 0.50);
    }
    if color_scheme == 5u { // Warm
        return WaterScheme(vec3<f32>(0.0, 0.32, 0.0), 0.70, 0.50);
    }
    // 0u: Default
    return WaterScheme(vec3<f32>(0.0, 0.35, 0.25), 0.40, 0.50);
}

// Mellow's SKY_TOP and SKY_GROUND across all 6 Color Schemes (colors.glsl + light_colors.vsh)
fn mellow_sky_palette() -> SkyPalette {
    let w = time_weights();
    var top_noon = vec3<f32>(0.17, 0.35, 0.70);
    var top_sunrise = vec3<f32>(0.00, 0.30, 0.50);
    var top_sunset = vec3<f32>(0.00, 0.15, 0.25);
    var top_night = vec3<f32>(0.00, 0.025, 0.075);

    var gnd_noon = vec3<f32>(0.50, 0.55, 0.60);
    var gnd_sunrise = vec3<f32>(0.50, 0.40, 0.38);
    var gnd_sunset = vec3<f32>(0.30, 0.25, 0.25);
    var gnd_night = vec3<f32>(0.15, 0.20, 0.25);
    var biome_sky_contrib = 0.30;

    if color_scheme == 1u { // Vanilla Plus
        top_noon = vec3<f32>(0.25, 0.38, 0.70);
        top_sunrise = vec3<f32>(0.22, 0.37, 0.67);
        top_sunset = vec3<f32>(0.20, 0.25, 0.60);
        gnd_sunrise = vec3<f32>(0.50, 0.52, 0.57);
        gnd_sunset = vec3<f32>(0.52, 0.45, 0.40);
        gnd_night = vec3<f32>(0.07, 0.10, 0.13);
        biome_sky_contrib = 0.80;
    } else if color_scheme == 2u { // Muted
        top_noon = vec3<f32>(0.20, 0.35, 0.55);
        top_sunrise = vec3<f32>(0.10, 0.25, 0.40);
        top_sunset = vec3<f32>(0.10, 0.25, 0.40);
        gnd_noon = vec3<f32>(0.57, 0.60, 0.63);
        gnd_sunrise = vec3<f32>(0.42, 0.38, 0.45);
        gnd_sunset = vec3<f32>(0.42, 0.38, 0.45);
        gnd_night = vec3<f32>(0.17, 0.20, 0.25);
    } else if color_scheme == 3u { // Pastel
        top_noon = vec3<f32>(0.23, 0.46, 0.75);
        top_sunrise = vec3<f32>(0.20, 0.39, 0.66);
        top_sunset = vec3<f32>(0.20, 0.42, 0.73);
        top_night = vec3<f32>(0.00, 0.00, 0.015);
        gnd_noon = vec3<f32>(0.60, 0.63, 0.70);
        gnd_sunrise = vec3<f32>(0.54, 0.60, 0.63);
        gnd_sunset = vec3<f32>(0.50, 0.50, 0.55);
        gnd_night = vec3<f32>(0.09, 0.11, 0.19);
    } else if color_scheme == 4u { // Cool
        top_noon = vec3<f32>(0.11, 0.32, 0.60);
        top_sunrise = vec3<f32>(0.05, 0.25, 0.60);
        top_sunset = vec3<f32>(0.05, 0.25, 0.60);
        top_night = vec3<f32>(0.00, 0.06, 0.17);
        gnd_noon = vec3<f32>(0.56, 0.60, 0.85);
        gnd_sunrise = vec3<f32>(0.50, 0.53, 0.57);
        gnd_sunset = vec3<f32>(0.50, 0.53, 0.57);
        gnd_night = vec3<f32>(0.22, 0.33, 0.45);
    } else if color_scheme == 5u { // Warm
        top_night = vec3<f32>(0.00, 0.025, 0.115);
        gnd_noon = vec3<f32>(0.43, 0.48, 0.58);
        gnd_sunrise = vec3<f32>(0.48, 0.47, 0.42);
        gnd_sunset = vec3<f32>(0.50, 0.50, 0.47);
        gnd_night = vec3<f32>(0.11, 0.16, 0.21);
    }

    var top = to_linear(top_sunrise) * w.x + to_linear(top_noon) * w.y + to_linear(top_sunset) * w.z + to_linear(top_night) * w.w;
    var ground = to_linear(gnd_sunrise) * w.x + to_linear(gnd_noon) * w.y + to_linear(gnd_sunset) * w.z + to_linear(gnd_night) * w.w;

    top = mix_preserve_c1lum(top, frame.sky_color, biome_sky_contrib);

    let desat = (1.0 - frame.rain * 0.5) * (1.0 - frame.thunder * 0.66);
    let darken = (1.0 - frame.rain * 0.33) * (1.0 - frame.thunder * 0.5);
    top = apply_saturation(top, desat) * darken;
    ground = ground * darken;
    return SkyPalette(top, ground);
}

// Mellow's exact SUN_AMBIENT and SUN_DIRECT across all 6 Color Schemes (light_colors.vsh)
fn mellow_light_colors() -> LightColors {
    if frame.dimension == -1 {
        var nether_amb = vec3<f32>(0.48, 0.24, 0.18);
        if color_scheme == 1u { nether_amb = vec3<f32>(0.40, 0.32, 0.30); }
        else if color_scheme == 2u { nether_amb = vec3<f32>(0.25, 0.20, 0.22); }
        else if color_scheme == 3u { nether_amb = vec3<f32>(0.68, 0.64, 0.78); }
        return LightColors(to_linear(nether_amb), vec3<f32>(0.0));
    }
    if frame.dimension == 1 {
        var end_amb = vec3<f32>(0.20, 0.17, 0.25);
        var end_dir = vec3<f32>(0.30, 0.23, 0.45);
        if color_scheme == 1u {
            end_amb = vec3<f32>(0.30, 0.30, 0.35);
            end_dir = vec3<f32>(0.25, 0.30, 0.30);
        } else if color_scheme == 2u {
            end_dir = vec3<f32>(0.12, 0.10, 0.20);
        } else if color_scheme == 3u {
            end_amb = vec3<f32>(0.52, 0.31, 0.70);
        }
        return LightColors(to_linear(end_amb), to_linear(end_dir));
    }
    if frame.dimension != 0 {
        return LightColors(max(get_min_light(), frame.fog_color), vec3<f32>(0.0));
    }

    let w = time_weights();
    let nv = frame.night_vision * 0.25;
    var amb_rise = 0.40;
    var amb_noon = 0.55;
    var amb_set = 0.45;
    var amb_night = 0.20;

    var s_rise = vec3<f32>(0.80, 0.60, 0.40);
    var s_noon = vec3<f32>(1.20, 1.10, 1.00);
    var s_set = vec3<f32>(0.80, 0.50, 0.20);
    var s_moon = vec3<f32>(0.40, 0.40, 0.50);

    if color_scheme == 1u { // Vanilla Plus
        amb_rise = 0.50; amb_noon = 0.50; amb_set = 0.50; amb_night = 0.30;
        s_rise = vec3<f32>(0.90, 0.73, 0.50);
        s_noon = vec3<f32>(1.05, 1.00, 1.00);
        s_set = vec3<f32>(0.90, 0.73, 0.50);
        s_moon = vec3<f32>(0.36, 0.36, 0.45);
    } else if color_scheme == 2u { // Muted
        amb_noon = 0.50; amb_set = 0.50;
        s_rise = vec3<f32>(0.80, 0.55, 0.35);
        s_noon = vec3<f32>(1.20, 1.10, 0.95);
        s_set = vec3<f32>(0.80, 0.55, 0.35);
        s_moon = vec3<f32>(0.20, 0.25, 0.35);
    } else if color_scheme == 3u { // Pastel
        amb_rise = 0.50; amb_noon = 0.56; amb_set = 0.54; amb_night = 0.12;
        s_rise = vec3<f32>(0.86, 0.76, 0.75);
        s_noon = vec3<f32>(0.97, 0.82, 0.77);
        s_set = vec3<f32>(0.94, 0.82, 0.93);
        s_moon = vec3<f32>(0.18, 0.18, 0.36);
    } else if color_scheme == 4u { // Cool
        s_rise = vec3<f32>(0.70, 0.67, 0.60);
        s_noon = vec3<f32>(1.00, 0.95, 1.00);
        s_set = vec3<f32>(0.70, 0.67, 0.60);
        s_moon = vec3<f32>(0.40, 0.45, 0.65);
    } else if color_scheme == 5u { // Warm
        amb_noon = 0.65; amb_set = 0.55;
    }

    let amb_scalar = amb_rise * w.x + amb_noon * w.y + amb_set * w.z + (amb_night + nv) * w.w;
    let sun_ambient = to_linear(vec3<f32>(amb_scalar));

    let lheight = mellow_lheight();
    var sun_direct = vec3<f32>(0.0);
    if lheight > 0.0 {
        sun_direct = to_linear(s_rise) * w.x + to_linear(s_noon) * w.y + to_linear(s_set) * w.z;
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
    var glare_srgb = vec3<f32>(0.80, 0.45, 0.00);
    if color_scheme == 1u { glare_srgb = vec3<f32>(0.75, 0.50, 0.00); }
    else if color_scheme == 2u { glare_srgb = vec3<f32>(0.70, 0.45, 0.00); }
    let glare_col = to_linear(glare_srgb);
    let darken = (1.0 - frame.rain * 0.33) * (1.0 - frame.thunder * 0.75);
    let vis = pow2(w.x + w.z);
    return glare_col * darken * pow2(dist_dot * 0.5 + 0.5) * vis;
}

// Mellow's exact get_end_sky (sky.glsl:150-176)
fn get_mellow_end_sky(dir: vec3<f32>) -> vec3<f32> {
    let sky_t = to_linear(vec3<f32>(0.22, 0.13, 0.28));
    let sky_g1 = to_linear(vec3<f32>(0.00, 0.58, 0.30));
    let sky_g2 = to_linear(vec3<f32>(0.58, 0.36, 0.10));

    let rot1 = rotate_2d(dir.xz, frame.time * 0.02);
    let rot2 = rotate_2d(dir.xz, -frame.time * 0.007);
    let n1 = fbm_fast_2(rot1 * 160.0);
    let n2 = fbm_fast_2(rot2 * 280.0);
    let vert = 1.0 - abs(dir.y);
    let sky_g = (sky_g1 * n1 + sky_g2 * n2) * vert * 1.45;

    var final_col = sky_t + sky_g * fogify(dir.y + 0.15, 0.06);
    let void_fade = 1.0 - fogify(max(dir.y + 0.26, 0.0), 0.02);
    final_col = mix(sky_t * 0.18, final_col, void_fade);
    return final_col;
}

// Mellow's procedural night & End sky stars (sky.glsl:87-109, deferred1.fsh:39-43)
fn get_mellow_stars_ex(dir: vec3<f32>, enabled: bool) -> vec3<f32> {
    if !enabled || dir.y <= 0.0 || (frame.dimension != 0 && frame.dimension != 1) {
        return vec3<f32>(0.0);
    }
    let w = time_weights();
    let night_vis = select(1.0, w.w * (1.0 - frame.rain), frame.dimension == 0);
    if night_vis <= 0.001 {
        return vec3<f32>(0.0);
    }
    let star_coord = dir / (dir.y + length(dir.xz)) + vec3<f32>(frame.time * 0.001, 0.0, 0.0);
    let star_scale = 512.0;
    let cell = floor(star_coord.xz * star_scale);
    let vis = smoothstep(0.0, 0.1, star_coord.y) * night_vis;
    let n = hash21(cell);
    let s = max(0.0, n - 1.0 + 0.004) * 100.0 * vis * 0.5;
    return vec3<f32>(0.5) * s;
}

// Mellow's exact get_sky_main (sky.glsl:79-85, 178-193)
fn get_mellow_sky(dir: vec3<f32>) -> vec3<f32> {
    if frame.dimension == -1 {
        let f = frame.fog_color + vec3<f32>(1e-6);
        return mix(f, normalize(f), 0.4) / 3.0;
    }
    if frame.dimension == 1 {
        return get_mellow_end_sky(dir);
    }
    if frame.dimension != 0 {
        return frame.fog_color * mix(1.0, fogify(max(dir.y + 0.2, 0.0), 0.02), 0.7);
    }
    var pal = mellow_sky_palette();
    let glare = get_sun_glare(dot(dir, frame.sun_direction));
    let up = max(dir.y + 0.1, 0.0);
    return mix(pal.top, pal.ground + glare, fogify(up, 0.03));
}

fn celestial_local_uv(dir: vec3<f32>, body_dir: vec3<f32>, tilt: f32) -> vec2<f32> {
    let up_ref = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(body_dir.y) > 0.98);
    let right = normalize(cross(up_ref, body_dir));
    let up = cross(body_dir, right);
    let u = dot(dir, right);
    let v = dot(dir, up);
    let c = cos(tilt);
    let s = sin(tilt);
    return vec2<f32>(u * c - v * s, u * s + v * c);
}

fn get_mellow_sun_moon(dir: vec3<f32>, use_round: bool) -> vec3<f32> {
    if frame.dimension != 0 {
        return vec3<f32>(0.0);
    }
    let sun_color = vec3<f32>(3.4, 2.4, 0.75);
    let moon_color = vec3<f32>(1.0, 1.5, 2.5);
    var col = vec3<f32>(0.0);

    // Smooth radial circular halo around the sun (prevents boxy bloom artifact)
    let sun_dot = max(dot(dir, frame.sun_direction), 0.0);
    col += vec3<f32>(0.55, 0.34, 0.14) * pow(sun_dot, 48.0);

    if use_round {
        let d_sun = dot(dir, frame.sun_direction) * 0.5 + 0.5;
        col += sun_color * (1.0 - smoothstep(0.0, 0.0015, 1.0 - d_sun));
        col += moon_color * smoothstep(0.9995, 1.0, 1.0 - d_sun);
    } else {
        if dot(dir, frame.sun_direction) > 0.85 {
            let uv_s = celestial_local_uv(dir, frame.sun_direction, SUN_TILT_RAD);
            let box_s = max(abs(uv_s.x), abs(uv_s.y));
            col += sun_color * (1.0 - linstep(0.044, 0.047, box_s));
        }
        if dot(dir, frame.moon_direction) > 0.85 {
            let uv_m = celestial_local_uv(dir, frame.moon_direction, SUN_TILT_RAD);
            let box_m = max(abs(uv_m.x), abs(uv_m.y));
            let fill = 1.0 - linstep(0.038, 0.046, box_m);
            let rim = (1.0 - linstep(0.038, 0.046, box_m)) - (1.0 - linstep(0.029, 0.035, box_m));
            col += moon_color * (fill * 0.32 + max(rim, 0.0) * 0.30);
        }
    }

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
