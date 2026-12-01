override cloud_style: u32 = 0u;
override double_clouds: bool = false;
override aurora: bool = true;
override shader_stars: bool = true;
override round_sun: bool = false;

// Mellow's procedural night & End sky stars (sky.glsl:87-109, deferred1.fsh:39-43)
fn get_mellow_stars(dir: vec3<f32>) -> vec3<f32> {
    if !shader_stars || dir.y <= 0.0 || (frame.dimension != 0 && frame.dimension != 1) {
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

// Mellow's exact get_aurora using water.png (sky.glsl:111-148)
fn get_mellow_aurora(dir: vec3<f32>) -> vec3<f32> {
    if !aurora || dir.y <= 0.01 || frame.dimension != 0 {
        return vec3<f32>(0.0);
    }
    let w = time_weights();
    let cold_biome = clamp((0.25 - frame.temperature) * 4.0, 0.0, 1.0);
    let aurora_strength = 0.2 * w.w * cold_biome * (1.0 - frame.rain);
    if aurora_strength <= 0.01 {
        return vec3<f32>(0.0);
    }

    let color_top = pow(vec3<f32>(28.0, 255.0, 218.0) / 255.0, vec3<f32>(2.2));
    let color_bottom = pow(vec3<f32>(122.0, 255.0, 28.0) / 255.0, vec3<f32>(2.2));

    let plane_bottom = 10.0;
    let plane_top = 50.0;
    let start_pos = (plane_bottom / dir.y) * dir;
    let end_pos = (plane_top / dir.y) * dir;
    let step_vec = (end_pos - start_pos) * 0.5;
    var pos = start_pos + step_vec * 0.5;
    let wind = frame.time * vec2<f32>(0.25, 0.33);

    var aurora_col = vec3<f32>(0.0);
    for (var i = 1; i <= 2; i++) {
        pos.x += sin((pos.z + frame.time) * 0.5) * 0.5;
        var n = textureSampleLevel(watertex, watertex_sampler, (pos.xz - wind) / vec2<f32>(100.0, 75.0), 0.0).r;
        n = pow2(pow4(n)) * 10.0 * smoothstep(0.0, 0.2, dir.y);
        let t = smoothstep(0.0, 1.0, (f32(i) - 0.5) * 0.5);
        aurora_col += n * mix(color_bottom, color_top, t);
        pos += step_vec;
    }
    return aurora_col * aurora_strength;
}

fn sky(input: SkyInput) -> vec4<f32> {
    let dir = normalize(input.direction);
    var col = get_mellow_sky(dir);

    if frame.dimension == 1 {
        if dir.y > 0.0 {
            col += get_mellow_stars(dir);
        }
        return vec4<f32>(col, 1.0);
    }
    if frame.dimension != 0 {
        return vec4<f32>(col, 1.0);
    }

    // Underwater: hide sharp sun/moon disk and clouds; water scattering handles underwater ambience
    if frame.eye_in == 1u {
        return vec4<f32>(col * 0.25, 1.0);
    }

    col += get_mellow_sun_moon(dir, round_sun);

    if dir.y > 0.0 {
        col += get_mellow_stars(dir);
        col = get_mellow_clouds(dir, col, cloud_style, double_clouds);
        col += get_mellow_aurora(dir);
    }

    return vec4<f32>(col, 1.0);
}
