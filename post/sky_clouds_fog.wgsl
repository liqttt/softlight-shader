override border_fog: bool = true;
override atm_fog: f32 = 0.25;
override end_fog: bool = true;
override shader_stars: bool = true;
override rainbows: bool = true;
override ssao: bool = false;
override outline: bool = false;

// Mellow's exact tint_underwater (tonemap.glsl:51-58)
fn mellow_tint_underwater(final_color: vec3<f32>) -> vec3<f32> {
    if frame.eye_in == 1u {
        let ws = mellow_water_scheme();
        var water_col = to_linear(ws.rgb_srgb);
        water_col = mix_preserve_c1lum(water_col, pow(frame.fog_color, vec3<f32>(1.0 / 2.2)), ws.biome_contrib);
        return mix_preserve_c1lum(final_color, water_col, 1.0) * 0.25;
    }
    return final_color;
}

// Mellow's exact get_rainbow (sky.glsl:195-226)
fn get_mellow_rainbow(player_pos: vec3<f32>, dir: vec3<f32>) -> vec3<f32> {
    if !rainbows || frame.dimension != 0 {
        return vec3<f32>(0.0);
    }
    // Smooth after-rain rainbow strength (shaders.properties:255: rainStrength + 0.1 < wetness)
    let rainbow_strength = smoothstep(0.05, 0.25, frame.wetness - frame.rain);
    if rainbow_strength < 0.001 || abs(dir.x) < 0.001 {
        return vec3<f32>(0.0);
    }
    let w = time_weights();
    if w.w >= 0.99 {
        return vec3<f32>(0.0);
    }

    let is_past_noon = w.x <= w.z && fract(frame.day_time) > 0.25;
    let sign_x = select(-1.0, 1.0, is_past_noon);
    let p = 100.0 * sign_x / dir.x;
    if p < 0.0 {
        return vec3<f32>(0.0);
    }

    let rainbow_plane = p * dir;
    let lheight = mellow_lheight();
    let size = 10.0;
    let hue = distance(vec3<f32>(sign_x * 100.0, -100.0 * lheight, 0.0), rainbow_plane) / size;
    if hue < size || hue > size + 1.0 {
        return vec3<f32>(0.0);
    }

    let len = length(player_pos);
    var brightness = pow4(1.0 - clamp((p - len) / 100.0, 0.0, 1.0));
    let lheight45 = max(0.0, sin(fract(frame.day_time * 4.0) / 4.0 * PI * 8.0 - PI * 0.5));
    brightness *= lheight45;
    let edge_fade = smoothstep(0.0, 0.5, 1.0 - abs(hue - size - 0.5) * 2.0);
    brightness *= edge_fade * rainbow_strength;

    let col = hsv_to_rgb(vec3<f32>(1.0 - (hue + 0.15), 1.0, 0.15 * brightness));
    var lc = mellow_light_colors();
    return col * lc.direct * (1.0 - w.w);
}

// Mellow's depth outline (outline.glsl:1-29)
fn apply_mellow_outline(color: vec3<f32>, uv: vec2<f32>, dist: f32) -> vec3<f32> {
    if !outline {
        return color;
    }
    let step_uv = 1.0 / frame.resolution;
    let d0 = length(view_position(uv + vec2<f32>(-step_uv.x, -step_uv.y), depth_at(uv + vec2<f32>(-step_uv.x, -step_uv.y))));
    let d1 = length(view_position(uv + vec2<f32>(-step_uv.x,  step_uv.y), depth_at(uv + vec2<f32>(-step_uv.x,  step_uv.y))));
    let d2 = length(view_position(uv + vec2<f32>( step_uv.x, -step_uv.y), depth_at(uv + vec2<f32>( step_uv.x, -step_uv.y))));
    let d3 = length(view_position(uv + vec2<f32>( step_uv.x,  step_uv.y), depth_at(uv + vec2<f32>( step_uv.x,  step_uv.y))));
    let d_avg = (d0 + d1 + d2 + d3) * 0.25;
    if d_avg - dist > pow2(dist * 0.03) {
        return color * 1.7;
    }
    return color;
}

// Mellow's screen-space ambient occlusion (ssao.glsl:12-42, SSAO_STRENGTH = 0.3)
fn apply_mellow_ssao(color: vec3<f32>, uv: vec2<f32>, dist: f32, pixel: vec2<f32>) -> vec3<f32> {
    if !ssao {
        return color;
    }
    let radius = 4.0 / frame.resolution / max(dist * 0.15, 1.0);
    let dither = ign(pixel) * TAU;
    var occ = 0.0;
    for (var i = 0; i < 6; i++) {
        let a = dither + f32(i) * 1.0471976;
        let sample_uv = clamp(uv + vec2<f32>(cos(a), sin(a)) * radius, vec2<f32>(0.0), vec2<f32>(1.0));
        let sd = depth_at(sample_uv);
        if sd > 0.0 {
            let s_dist = length(view_position(sample_uv, sd));
            let diff = dist - s_dist;
            occ += step(0.08, diff) * clamp(2.0 - diff, 0.0, 1.0);
        }
    }
    return color * (1.0 - (occ / 6.0) * 0.3);
}

// Horizon draws vanilla's sky in the End and only its fog colour in the Nether, not the [sky] stage, so those skies
// are drawn here, over the pixels nothing solid covers. What was blended over vanilla's sky without writing depth
// (particles, beams) is brighter than it: that light is kept. The End flash's own quad is not, as in Mellow.
fn replace_sky(picture: vec3<f32>, sky_col: vec3<f32>, dir: vec3<f32>) -> vec3<f32> {
    let vanilla = max(frame.fog_color, vec3<f32>(0.02));
    var kept = max(picture - vanilla, vec3<f32>(0.0));
    if frame.end_flash > 0.0 {
        kept *= 1.0 - smoothstep(0.70, 0.76, dot(dir, frame.end_flash_direction));
    }
    var out = sky_col + kept;
    if frame.dimension == 1 {
        out += get_mellow_stars(dir, shader_stars);
    }
    return out;
}

fn post(input: PostInput) -> vec4<f32> {
    let pos = view_position(input.uv, input.depth);
    let dir = normalize(pos);
    let is_sky = input.depth == 0.0;
    // Mellow's `furthest` is the render distance; `frame.far` is Horizon's far plane, well beyond it.
    let furthest = max(frame.render_distance, 16.0);
    let dist = select(length(pos), furthest, is_sky);
    var color = input.color.rgb;

    if !is_sky {
        color = apply_mellow_ssao(color, input.uv, dist, input.pixel);
        color = apply_mellow_outline(color, input.uv, dist);
    }

    let sky_col = get_mellow_sky(dir) + (ign(input.pixel) - 0.5) / 255.0;

    if is_sky && frame.dimension != 0 {
        color = replace_sky(color, sky_col, dir);
    }

    // 1. Mellow get_border_fog (fog.glsl:16-35, BORDER_FOG_FALLOFF = 3, BORDER_FOG_STRENGTH = 1.0)
    if border_fog && !is_sky {
        var fog_end = furthest;
        if frame.dimension == -1 {
            fog_end = min(fog_end, frame.fog_environment.y + 16.0);
        }
        var s = clamp(dist / fog_end, 0.0, 1.0);
        s = s * s; // falloff 1
        if frame.dimension != -1 {
            s = s * s; // falloff 2
            s = s * s; // falloff 3
        }
        let strength = min(1.0, (1.0 - smoothstep(fog_end - 32.0, fog_end - 16.0, dist)) * exp(-3.0 * s));
        color = mix(sky_col, color, strength);
    }

    // 2. Mellow get_atm_fog (fog.glsl:80-142 + shaders.properties:258)
    let do_atm = (frame.dimension == 0 && atm_fog > 0.0) || frame.eye_in == 1u;
    if do_atm {
        let w = time_weights();
        let outdoors = select(smoothstep(0.1, 0.35, frame.eye_light_smooth.y), 1.0, frame.eye_in == 1u);
        let eye_water_term = select(0.0, 30.0, frame.eye_in == 1u);
        let fog_amount = (w.x + w.w + 1.0 + frame.rain + eye_water_term) * outdoors;

        if fog_amount > 1e-5 {
            let height = select(
                pos.y * min(furthest, dist) / max(dist, 0.001) + frame.camera_position.y,
                (dir.y + 1.7) * 50.0,
                is_sky
            );
            let height_falloff = select(1.0 - linstep(60.0, 100.0, height), 1.0, frame.eye_in == 1u);
            var density = 0.12 + height_falloff * 0.15;

            let fog_boost = select(0.0, max(0.0, furthest - frame.fog_render.y) / furthest * 10.0, frame.eye_in == 0u);

            density *= fog_amount + fog_boost;
            density *= select(atm_fog, 0.25, frame.eye_in == 1u);

            let fog_scattering = 0.02;
            let fog_extinction = 0.0225;

            let fms = fog_scattering * (1.0 - exp(-100.0 * density * fog_extinction)) / fog_extinction;
            let ms = ISOTROPIC_PHASE * fms / max(1.0 - fms, 0.001) * select(0.0, 1.0, frame.eye_in == 0u);
            let vdotl = dot(dir, frame.sun_direction);
            let g_phase = select(0.6, 0.25, frame.eye_in == 1u);
            let underwater_dir_atten = select(1.0, 0.15, frame.eye_in == 1u);
            let sun_above = select(1.0, smoothstep(-0.02, 0.15, frame.sun_direction.y), frame.eye_in == 1u);
            let moon_above = select(1.0, smoothstep(-0.02, 0.15, frame.moon_direction.y), frame.eye_in == 1u);

            var pal = mellow_sky_palette();
            var lc = mellow_light_colors();

            var scattering = vec3<f32>(0.0);
            if w.w < 0.99 {
                let sun_glare = to_linear(vec3<f32>(0.7, 0.45, 0.0));
                let sun_col = lc.direct * w.y + sun_glare * (w.z + w.x) * (1.0 - 0.33 * (frame.rain + frame.thunder)) * 4.0;
                let phase_sun = xlf_phase(vdotl, g_phase);
                scattering += mellow_tint_underwater(sun_col) * (0.5 * (phase_sun + ms)) * underwater_dir_atten * sun_above;
            }
            if w.y < 0.01 {
                let moon_col = lc.direct * w.w;
                let phase_moon = xlf_phase(-vdotl, g_phase);
                scattering += mellow_tint_underwater(moon_col) * (0.5 * (phase_moon + ms)) * underwater_dir_atten * moon_above;
            }
            scattering += mellow_tint_underwater(pal.ground / PI);

            let transmittance = exp(-fog_extinction * min(dist, 128.0) * density);
            color = color * transmittance + scattering * (1.0 - transmittance) * (fog_scattering / fog_extinction);
        }
    }

    // 3. Mellow get_end_fog (fog.glsl:42-55, END_FOG_START_HEIGHT = 30)
    if end_fog && frame.dimension == 1 {
        let d_end = min(dist / 32.0, 1.0);
        let d_curve = 1.0 - exp(-3.0 * d_end) + 0.0497;
        let world_h = select(pos.y, dir.y * furthest, is_sky) + frame.camera_position.y;
        let h_lower = 30.0 + max(0.0, -world_h);
        let h_falloff = 1.0 - smoothstep(h_lower, h_lower + 10.0, world_h);
        color *= 1.0 - clamp(d_curve * h_falloff, 0.0, 1.0);
    }

    // 4. Mellow get_lava_fog & get_blindness_fog (fog.glsl:1-14, 37-40)
    if frame.eye_in == 2u {
        color = mix(color, to_linear(vec3<f32>(0.65, 0.35, 0.125)), clamp(dist * 0.5, 0.0, 1.0));
    } else if frame.eye_in == 3u {
        color = mix(color, to_linear(vec3<f32>(0.5, 0.6, 0.8)), clamp(dist * 0.5, 0.0, 1.0));
    }
    let blind = max(frame.darkness, frame.blindness);
    if blind > 0.0 {
        let b_dist = clamp(1.0 - exp(-3.0 * dist / 10.0), 0.0, 1.0) * blind;
        color *= 1.0 - b_dist;
    }

    // 5. Mellow get_rainbow (deferred1.fsh:69)
    let player_pos = select(pos, dir * furthest, is_sky);
    color += get_mellow_rainbow(player_pos, dir);

    return vec4<f32>(color, 1.0);
}
