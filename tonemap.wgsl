override tonemap_operator: u32 = 0u;
override exposure: f32 = 1.70;
override vibrance: f32 = 1.20;
override saturation: f32 = 1.00;
override contrast: f32 = 1.00;
override vignette: bool = false;
override purkinje: bool = false;
override sharpening: bool = false;
override film_grain: bool = false;

// 0: Uchimura (Mellow default TONEMAP_OPERATOR == 6)
fn tm_uchimura(x: vec3<f32>) -> vec3<f32> {
    let P = 1.0;
    let a = 1.0;
    let m = 0.22;
    let l = 0.4;
    let c = 1.33;
    let b = 0.0;

    let l0 = ((P - m) * l) / a;
    let S0 = m + l0;
    let S1 = m + a * l0;
    let C2 = (a * P) / (P - S1);
    let CP = -C2 / P;

    let w0 = vec3<f32>(1.0) - smoothstep(vec3<f32>(0.0), vec3<f32>(m), x);
    let w2 = step(vec3<f32>(m + l0), x);
    let w1 = vec3<f32>(1.0) - w0 - w2;

    let T = m * pow(max(x / m, vec3<f32>(0.0)), vec3<f32>(c)) + b;
    let S = vec3<f32>(P) - (P - S1) * exp(CP * (x - S0));
    let L = m + a * (x - m);

    return T * w0 + L * w1 + S * w2;
}

// 1: ACES Film (TONEMAP_OPERATOR == 1)
fn tm_aces_film(x_in: vec3<f32>) -> vec3<f32> {
    let x = x_in * 0.6;
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

// 2: Reinhard Jodie (TONEMAP_OPERATOR == 2)
fn tm_reinhard_jodie(v: vec3<f32>) -> vec3<f32> {
    let l = get_luminance(v);
    let tv = v / (1.0 + v);
    return mix(v / (1.0 + l), tv, tv);
}

// 3: ACES Fitted (TONEMAP_OPERATOR == 3)
fn tm_aces_slow(color_in: vec3<f32>) -> vec3<f32> {
    let c = max(color_in * 0.72, vec3<f32>(0.0));
    let r_in = vec3<f32>(
        0.59719 * c.r + 0.35458 * c.g + 0.04823 * c.b,
        0.07600 * c.r + 0.90834 * c.g + 0.01566 * c.b,
        0.02840 * c.r + 0.13383 * c.g + 0.83777 * c.b
    );
    let a = r_in * (r_in + 0.0245786) - 0.000090537;
    let b = r_in * (0.983729 * r_in + 0.4329510) + 0.238081;
    let r = a / b;
    return clamp(vec3<f32>(
         1.60475 * r.r - 0.53108 * r.g - 0.07367 * r.b,
        -0.10208 * r.r + 1.10813 * r.g - 0.00605 * r.b,
        -0.00327 * r.r - 0.07276 * r.g + 1.07602 * r.b
    ), vec3<f32>(0.0), vec3<f32>(1.0));
}

// 4: Hejl 2015 (TONEMAP_OPERATOR == 4)
fn tm_hejl2015(hdr_in: vec3<f32>) -> vec3<f32> {
    let vh = vec4<f32>(hdr_in * 0.6, 3.25);
    let va = 1.425 * vh + 0.05;
    let vf = ((vh * va + 0.004) / (vh * (va + 0.55) + 0.0491)) - 0.0813;
    return vf.rgb / vf.www;
}

// 5: Lottes 2016 (TONEMAP_OPERATOR == 5)
fn tm_lottes(x: vec3<f32>) -> vec3<f32> {
    let a = vec3<f32>(1.6);
    let ad = vec3<f32>(1.6 * 0.977);
    let b = (-pow(vec3<f32>(0.18), a) + pow(vec3<f32>(8.0), a) * 0.267) / ((pow(vec3<f32>(8.0), ad) - pow(vec3<f32>(0.18), ad)) * 0.267);
    let c = (pow(vec3<f32>(8.0), ad) * pow(vec3<f32>(0.18), a) - pow(vec3<f32>(8.0), a) * pow(vec3<f32>(0.18), ad) * 0.267) / ((pow(vec3<f32>(8.0), ad) - pow(vec3<f32>(0.18), ad)) * 0.267);
    return pow(x, a) / (pow(x, ad) * b + c);
}

// 6: AgX Punchy (TONEMAP_OPERATOR == 7)
fn tm_agx_punchy(color_in: vec3<f32>) -> vec3<f32> {
    var c = vec3<f32>(
        0.6274 * color_in.r + 0.3293 * color_in.g + 0.0433 * color_in.b,
        0.0691 * color_in.r + 0.9195 * color_in.g + 0.0113 * color_in.b,
        0.0164 * color_in.r + 0.0880 * color_in.g + 0.8956 * color_in.b
    );
    c = vec3<f32>(
        0.85662715 * c.r + 0.09512124 * c.g + 0.04825161 * c.b,
        0.13731897 * c.r + 0.76124199 * c.g + 0.10143904 * c.b,
        0.11189821 * c.r + 0.07679942 * c.g + 0.81130237 * c.b
    );
    c = clamp((clamp(log2(max(c, vec3<f32>(1e-10))), vec3<f32>(-12.47393), vec3<f32>(4.026069)) - (-12.47393)) / (4.026069 - (-12.47393)), vec3<f32>(0.0), vec3<f32>(1.0));
    let x2 = c * c;
    let x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, vec3<f32>(0.0)), vec3<f32>(1.35));
    let luma = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = vec3<f32>(
         1.12710058 * c.r - 0.11060664 * c.g - 0.01649394 * c.b,
        -0.14132976 * c.r + 1.15782370 * c.g - 0.01649394 * c.b,
        -0.14132976 * c.r - 0.11060664 * c.g + 1.25193641 * c.b
    );
    c = pow(max(vec3<f32>(0.0), c), vec3<f32>(2.2));
    return clamp(vec3<f32>(
         1.6605 * c.r - 0.5876 * c.g - 0.0728 * c.b,
        -0.1246 * c.r + 1.1329 * c.g - 0.0083 * c.b,
        -0.0182 * c.r - 0.1006 * c.g + 1.1187 * c.b
    ), vec3<f32>(0.0), vec3<f32>(1.0));
}

// 7: Khronos PBR Neutral (TONEMAP_OPERATOR == 8)
fn tm_pbr_neutral(color_in: vec3<f32>) -> vec3<f32> {
    let start_comp = 0.76;
    var c = max(color_in * 0.75, vec3<f32>(0.0));
    let x = min(c.r, min(c.g, c.b));
    let offset = select(0.04, x - 6.25 * x * x, x < 0.08);
    c -= offset;
    let peak = max(c.r, max(c.g, c.b));
    if peak < start_comp {
        return c;
    }
    let d = 1.0 - start_comp;
    let new_peak = 1.0 - d * d / (peak + d - start_comp);
    c *= new_peak / peak;
    let g = 1.0 - 1.0 / (0.15 * (peak - new_peak) + 1.0);
    return mix(c, vec3<f32>(new_peak), g);
}

fn apply_mellow_tonemap(x: vec3<f32>) -> vec3<f32> {
    if tonemap_operator == 1u { return tm_aces_film(x); }
    if tonemap_operator == 2u { return tm_reinhard_jodie(x); }
    if tonemap_operator == 3u { return tm_aces_slow(x); }
    if tonemap_operator == 4u { return tm_hejl2015(x); }
    if tonemap_operator == 5u { return tm_lottes(x); }
    if tonemap_operator == 6u { return tm_agx_punchy(x); }
    if tonemap_operator == 7u { return tm_pbr_neutral(x); }
    return tm_uchimura(x);
}

// Mellow's exact Purkinje effect (tonemap.glsl:60-79, PURKINJE_STRENGTH = 0.5)
fn apply_mellow_purkinje(color: vec3<f32>) -> vec3<f32> {
    if !purkinje {
        return color;
    }
    let xyz = vec3<f32>(
        0.5149 * color.r + 0.3244 * color.g + 0.1607 * color.b,
        0.3654 * color.r + 0.6704 * color.g + 0.0642 * color.b,
        0.0248 * color.r + 0.1248 * color.g + 0.8504 * color.b
    );
    let scotopic = xyz.y * (1.33 * (1.0 + (xyz.y + xyz.z) / (xyz.x + 0.0001)) - 1.68);
    let night_color = scotopic * vec3<f32>(0.6, 0.7, 1.1);
    let w = time_weights();
    let outdoors = smoothstep(0.1, 0.35, frame.eye_light_smooth.y);
    let max_lum = 0.05 + 0.05 * w.w * outdoors + 0.05 * (1.0 - outdoors);
    let blend = 1.0 - smoothstep(0.0, max_lum, scotopic);
    return mix(color, night_color, 0.5 * blend);
}

// Mellow's exact AMD CAS (final.fsh:382-437, SHARPENING = 0.2)
fn sample_cas_source(uv: vec2<f32>, fallback: vec3<f32>) -> vec3<f32> {
    if !sharpening {
        return fallback;
    }
    let step_uv = 1.0 / frame.resolution;
    let e = fallback;
    let b = textureSampleLevel(previous, nearest_sampler, uv + vec2<f32>( 0.0, -step_uv.y), 0.0).rgb;
    let d = textureSampleLevel(previous, nearest_sampler, uv + vec2<f32>(-step_uv.x,  0.0), 0.0).rgb;
    let f = textureSampleLevel(previous, nearest_sampler, uv + vec2<f32>( step_uv.x,  0.0), 0.0).rgb;
    let h = textureSampleLevel(previous, nearest_sampler, uv + vec2<f32>( 0.0,  step_uv.y), 0.0).rgb;

    let mn = min(min(min(d, e), min(f, b)), h) * 2.0;
    let mx = max(max(max(d, e), max(f, b)), h) * 2.0;
    let amp = inverseSqrt(clamp(min(mn, 2.0 - mx) / max(mx, vec3<f32>(0.0001)), vec3<f32>(0.0001), vec3<f32>(1.0)));
    let peak = 8.0 - 3.0 * 0.2;
    let w = -vec3<f32>(1.0) / (amp * peak);
    let rcp_w = vec3<f32>(1.0) / (1.0 + 4.0 * w);
    let out_col = clamp(((b + d + f + h) * w + e) * rcp_w, vec3<f32>(0.0), vec3<f32>(10.0));
    let vel = min(1.0, dot(frame.camera_motion, frame.camera_motion) * 5000.0) * 0.5 + 0.5;
    return mix(e, out_col, vel);
}

// Mellow's exact apply_vibrance (final.fsh:353-360)
fn apply_mellow_vibrance(color: vec3<f32>, intensity: f32) -> vec3<f32> {
    let mn = min(color.r, min(color.g, color.b));
    let mx = max(color.r, max(color.g, color.b));
    let sat = (1.0 - clamp(mx - mn, 0.0, 1.0)) * clamp(1.0 - mx, 0.0, 1.0) * get_luminance(color) * 5.0;
    let lightness = vec3<f32>((mn + mx) * 0.5);
    return mix(color, mix(lightness, color, intensity), sat);
}

fn tonemap(input: TonemapInput) -> vec3<f32> {
    let base_hdr = sample_cas_source(input.uv, max(input.color, vec3<f32>(0.0)));

    // 1. composite8.fsh: Color.rgb *= EXPOSURE; Purkinje; apply_tonemap
    var exposed = base_hdr * exposure;
    exposed = apply_mellow_purkinje(exposed);
    let mapped = clamp(apply_mellow_tonemap(exposed), vec3<f32>(0.0), vec3<f32>(1.0));

    // 2. final.fsh: gamma 1/2.2 -> film_grain -> vignette -> vibrance -> saturation -> contrast -> dither
    var g = pow(mapped, vec3<f32>(1.0 / 2.2));

    if film_grain {
        let gp = input.pixel + vec2<f32>(fract(f32(frame.frame_index) / 4.14159) * 234.0, 0.0);
        let grain = textureSampleLevel(noisetex, noisetex_sampler, gp / 256.0, 0.0).r;
        g += (grain * 2.0 - 1.0) * 0.05 * (1.0 - g);
    }

    if vignette {
        let p = (input.uv - 0.5) * 0.7;
        let strength = min(pow(dot(p, p), 1.25), 1.0);
        g *= 1.0 - strength;
    }

    g = apply_mellow_vibrance(g, vibrance);
    g = apply_saturation(g, saturation);
    g = (g - 0.5) * contrast + 0.5;
    g += (ign(input.pixel) - 0.5) / 128.0;

    return pow(clamp(g, vec3<f32>(0.0), vec3<f32>(1.0)), vec3<f32>(2.2));
}
