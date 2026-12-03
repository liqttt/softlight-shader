override dynamic_shadows: bool = false;
override colored_lights: bool = true;
override lm_falloff: f32 = 1.60;
override lm_flicker: bool = false;
override puddles: bool = true;
override puddle_coverage: f32 = 0.45;
override water_fog: f32 = 0.30;
override water_mode: u32 = 2u;
override water_waves: bool = true;
override reflect_sun: bool = true;
override round_sun: bool = false;
override pbr_normal: bool = false;
override pbr_specular: bool = false;
override sss_strength: f32 = 0.70;

fn sample_shadow(pos: vec3<f32>, normal: vec3<f32>, sky_light: f32, ndotl_flat: f32, do_sss: bool) -> vec3<f32> {
    if ndotl_flat <= -1e-6 && !do_sss {
        return vec3<f32>(0.0);
    }
    let static_sh = vec3<f32>(smoothstep(0.85, 0.96, sky_light));
    if !dynamic_shadows || frame.has_shadow == 0u || frame.dimension != 0 {
        return static_sh;
    }
    let dist = max(abs(pos.x), max(abs(pos.y), abs(pos.z)));
    let fade = smoothstep(frame.shadow_distance - 32.0, frame.shadow_distance, dist);
    if fade >= 1.0 {
        return static_sh;
    }
    let bias_scale = select(1.5, 0.15, do_sss);
    let bias = max(frame.shadow_center_texel * bias_scale, 0.02);
    let sp = shadow_position(pos + normal * bias);
    if sp.x <= 0.0 || sp.x >= 1.0 || sp.y <= 0.0 || sp.y >= 1.0 || sp.z <= 0.0 || sp.z >= 1.0 {
        return static_sh;
    }
    let lit = textureSampleCompareLevel(shadow_map, shadow_sampler, sp.xy, sp.z);
    let trans_lit = textureSampleCompareLevel(shadow_map_translucent, shadow_sampler, sp.xy, sp.z);
    var col = vec3<f32>(lit);
    if lit > 0.5 && trans_lit < 0.5 {
        let dims = vec2<f32>(textureDimensions(shadow_color));
        let tint = textureLoad(shadow_color, vec2<i32>(sp.xy * dims), 0);
        col = mix(vec3<f32>(1.0), tint.rgb, tint.a * 0.65);
    }
    return mix(col, static_sh, fade);
}

fn world_from_screen(uv: vec2<f32>, depth: f32) -> vec3<f32> {
    let clip = vec4<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, depth, 1.0);
    let view = frame.projection_inverse * clip;
    return (frame.view_inverse * vec4<f32>(view.xyz / view.w, 0.0)).xyz;
}

// Mellow's exact water_fog(ScreenPos) using opaque_depth (water.glsl:2-7)
fn mellow_water_fog(screen_uv: vec2<f32>, water_pos: vec3<f32>) -> f32 {
    let size = vec2<f32>(textureDimensions(opaque_depth));
    let texel = vec2<i32>(clamp(screen_uv * size, vec2<f32>(0.0), size - 1.0));
    let op_d = textureLoad(opaque_depth, texel, 0);
    let terrain_dist = select(frame.far, length(world_from_screen(screen_uv, op_d)), op_d > 0.0);
    let water_dist = length(water_pos);
    return smoothstep(0.0, 48.0, max(terrain_dist - water_dist, 0.0)) * water_fog;
}

fn get_mellow_water_normal(coords_in: vec2<f32>, world_normal: vec3<f32>, tangent: vec4<f32>) -> vec3<f32> {
    if !water_waves {
        return world_normal;
    }
    var coords = coords_in;
    if abs(world_normal.y) < 0.99 {
        let xz_len = max(length(world_normal.xz), 0.001);
        coords -= frame.time * (world_normal.xz / xz_len) * 3.0;
    }
    let n = mellow_noise_water(coords);
    let nz = sqrt(max(1.0 - dot(n, n), 0.01));
    let t = normalize(tangent.xyz);
    let b = cross(world_normal, t) * tangent.w;
    return normalize(t * n.x + b * n.y + world_normal * nz);
}

fn screen_occludes_dir(origin: vec3<f32>, dir: vec3<f32>) -> bool {
    if dir.y <= -0.02 {
        return true;
    }
    let sample_world = origin + dir * max(frame.far * 0.45, 64.0);
    let view_pos = frame.view * vec4<f32>(sample_world, 1.0);
    let clip = frame.projection * view_pos;
    if clip.w <= 0.0 {
        return false;
    }
    let ndc = clip.xyz / clip.w;
    let suv = vec2<f32>(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0 || ndc.z <= 0.0 {
        return false;
    }
    let d_size = vec2<f32>(textureDimensions(opaque_depth));
    let d_texel = vec2<i32>(clamp(suv * d_size, vec2<f32>(0.0), d_size - 1.0));
    let real_depth = textureLoad(opaque_depth, d_texel, 0);
    if real_depth > 0.0 {
        let real_pos = world_from_screen(suv, real_depth);
        return dot(real_pos, real_pos) > dot(origin, origin) + 4.0;
    }
    return false;
}

fn mellow_sky_reflection(refl_dir: vec3<f32>, wny: f32, fresnel: f32, skylight: f32, do_reflect_sun: bool, sun_vis: f32, moon_vis: f32) -> vec3<f32> {
    if skylight < 0.0001 {
        return vec3<f32>(0.0);
    }
    if frame.dimension != 0 {
        return frame.fog_color * skylight;
    }
    var pal = mellow_sky_palette();
    let sun_glare = get_sun_glare(dot(refl_dir, frame.sun_direction)) * sun_vis;
    let up = max(refl_dir.y + 0.1, 0.0);
    var refl = mix(pal.top, pal.ground + sun_glare, fogify(up, 0.03));

    let outdoors = smoothstep(0.1, 0.35, frame.eye_light_smooth.y) * select(1.0, 0.0, frame.eye_in == 1u);
    if wny > 0.01 && do_reflect_sun && reflect_sun {
        let sun_moon = get_mellow_sun_moon(refl_dir, round_sun);
        let cel_vis = select(moon_vis, sun_vis, frame.sun_direction.y >= frame.moon_direction.y);
        refl += sun_moon * outdoors * cel_vis / max(fresnel, 0.02);
        // Subtle silver-blue moonlight shimmer on water at night
        if frame.moon_direction.y > -0.02 && moon_vis > 0.01 {
            let m_dot = max(dot(refl_dir, frame.moon_direction), 0.0);
            let m_shimmer = pow(m_dot, 48.0) * 0.35 * (1.0 - frame.rain) * smoothstep(-0.02, 0.15, frame.moon_direction.y);
            refl += vec3<f32>(0.45, 0.60, 1.0) * m_shimmer * outdoors * moon_vis;
        }
    }
    return refl * skylight;
}

// Mellow's exact get_reflection with multi-step screen-space occlusion (water.glsl + horizon occlusion)
fn mellow_get_reflection(pos: vec3<f32>, view_dir: vec3<f32>, water_normal: vec3<f32>, fresnel: f32, wny: f32, skylight: f32, do_reflect_sun: bool, sun_shadow: f32) -> vec3<f32> {
    let refl_dir = reflect(view_dir, water_normal);
    var hit = 0.0;
    var final_color = vec3<f32>(0.0);
    let pos_len2 = dot(pos, pos);
    let d_size = vec2<f32>(textureDimensions(opaque_depth));
    let c_size = vec2<f32>(textureDimensions(opaque_color));

    let step_dists = array<f32, 6>(8.0, 18.0, 36.0, 65.0, 110.0, max(frame.far * 0.35, 140.0));
    for (var i = 0; i < 6; i++) {
        let sample_world = pos + refl_dir * step_dists[i];
        let view_pos = frame.view * vec4<f32>(sample_world, 1.0);
        let clip = frame.projection * view_pos;
        if clip.w > 0.0 {
            let ndc = clip.xyz / clip.w;
            let sample_uv = vec2<f32>(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
            if sample_uv.x >= -0.15 && sample_uv.x <= 1.15 && sample_uv.y >= 0.0 && sample_uv.y <= 1.0 && ndc.z > 0.0 && ndc.z < 0.85 {
                let clamped_uv = clamp(sample_uv, vec2<f32>(0.0), vec2<f32>(1.0));
                let d_texel = vec2<i32>(clamp(clamped_uv * d_size, vec2<f32>(0.0), d_size - 1.0));
                let real_depth = textureLoad(opaque_depth, d_texel, 0);
                if real_depth > 0.0 {
                    let real_pos = world_from_screen(clamped_uv, real_depth);
                    if dot(real_pos, real_pos) + 9.0 > pos_len2 {
                        hit = 1.0 - linstep(0.55, 0.8, abs(sample_uv.x - 0.5));
                        let c_texel = vec2<i32>(clamp(clamped_uv * c_size, vec2<f32>(0.0), c_size - 1.0));
                        final_color = textureLoad(opaque_color, c_texel, 0).rgb * hit;
                        break;
                    }
                }
            }
        }
    }

    if hit < 1.0 {
        let sky_vis = smoothstep(0.75, 0.96, skylight);
        let sun_blocked = screen_occludes_dir(pos, frame.sun_direction);
        let moon_blocked = screen_occludes_dir(pos, frame.moon_direction);
        let sun_vis = select(sky_vis * sun_shadow, 0.0, sun_blocked) * smoothstep(-0.02, 0.12, frame.sun_direction.y);
        let moon_vis = select(sky_vis, 0.0, moon_blocked) * smoothstep(-0.02, 0.12, frame.moon_direction.y);
        final_color += (1.0 - hit) * mellow_sky_reflection(refl_dir, wny, fresnel, skylight, do_reflect_sun, sun_vis, moon_vis);
    }
    return final_color;
}

// Mellow's Cook-Torrance GGX specular (pbr.glsl:35-74)
fn schlick(n: vec3<f32>, v: vec3<f32>, f0: f32) -> f32 {
    let cos_theta = clamp(dot(n, v), 0.0, 1.0);
    return f0 + (1.0 - f0) * pow(1.0 - cos_theta, 5.0);
}

fn cook_torrance(v: vec3<f32>, l: vec3<f32>, n: vec3<f32>, roughness: f32, h: vec3<f32>, f: f32) -> f32 {
    let a = roughness * roughness;
    let a2 = a * a;
    let ndoth = max(dot(n, h), 0.0);
    let denom_d = ndoth * ndoth * (a2 - 1.0) + 1.0;
    let d = a2 / max(PI * denom_d * denom_d, 0.0001);

    let r = roughness + 1.0;
    let k = (r * r) / 8.0;
    let ndotv = max(dot(n, v), 0.0);
    let ndotl = max(dot(n, l), 0.0);
    let g1 = ndotl / max(ndotl * (1.0 - k) + k, 0.0001);
    let g2 = ndotv / max(ndotv * (1.0 - k) + k, 0.0001);
    let g = g1 * g2;

    return min((d * f * g) / (4.0 * ndotv * ndotl + 0.001), 10.0);
}

// Mellow's 6-layer parallax End Portal shader (gbuffers_terrain.fsh:1-25, material == 10007 -> id 7)
fn mellow_end_portal(world_pos: vec3<f32>, view_dir: vec3<f32>, normal: vec3<f32>) -> vec3<f32> {
    var pos = world_pos.xz - world_pos.y;
    var dir = view_dir.xz * (1.0 - abs(normal.y)) * 0.2;
    var star_color = to_linear(vec3<f32>(0.5, 0.7, 0.5) * 2.0);
    let star_change = to_linear(vec3<f32>(0.6, 0.55, 0.8));
    var wind = vec2<f32>(1.0, 1.0);

    for (var i = 1; i <= 6; i++) {
        dir *= 1.75;
        pos += dir;
        star_color *= star_change;
        let star_pos = floor(pos * 15.0 + wind * (frame.time + 100.0)) / 10000.0;
        if hash21(star_pos) > 0.97 {
            return star_color;
        }
        wind.y *= wind.x;
        wind.x *= -1.0;
    }
    return vec3<f32>(0.0);
}

fn material(input: MaterialInput) -> Surface {
    // 10007 -> id 7: End Portal / End Gateway
    if input.material == 7u {
        let portal_col = mellow_end_portal(input.position + frame.camera_position, normalize(input.position), input.normal);
        return Surface(vec4<f32>(portal_col, 1.0));
    }

    var lm_block = pow(max(input.light.x * 1.06667 - 0.0625, 0.0), 4.0001 - lm_falloff);
    if lm_flicker {
        let flicker = textureSampleLevel(noisetex, noisetex_sampler, vec2<f32>(frame.time / 6.0, 0.0), 0.0).r;
        lm_block *= (1.0 - 0.33) + flicker * 0.33;
    }
    var lm_sky = max(input.light.y * 1.06667 - 0.0625, 0.0);
    if frame.dimension != 0 {
        lm_sky = 1.0;
    }

    // Mellow CHECK_GRASS_NORMALS (gbuffers.vsh:39-44): materials 10003..10006 (ids 2, 3, 4, 5) use UP normal,
    // and 10004/10005 (ids 2, 4) darken Normal by 0.5 on the bottom half!
    var flat_normal = input.normal;
    var normal_scale = 1.0;
    let is_foliage_quad = input.material >= 2u && input.material <= 5u;
    if is_foliage_quad {
        flat_normal = vec3<f32>(0.0, 1.0, 0.0);
        if input.material == 2u || input.material == 4u {
            let frac_y = fract(input.position.y + frame.camera_position.y);
            normal_scale = select(1.0, 0.5, frac_y < 0.5);
        }
    }

    var lc = mellow_light_colors();
    var sun_ambient = lc.ambient;
    var sun_direct = lc.direct;

    if frame.dimension == 0 {
        var pal = mellow_sky_palette();
        let ndotu = clamp(flat_normal.y * normal_scale, -1.0, 1.0);
        let sky_gnd = pal.ground + get_sun_glare(clamp(dot(flat_normal * normal_scale, frame.sun_direction), -1.0, 1.0));
        sun_ambient = mix(sun_ambient, mix(sky_gnd, pal.top, ndotu * 0.5 + 0.5), 0.4);
        if dynamic_shadows && frame.has_shadow != 0u {
            sun_direct *= 1.2;
            sun_ambient *= 0.85;
        }
    }

    // Optional LabPBR normal & specular decoding (lighting.glsl:61-72)
    var pack_normal = flat_normal * normal_scale;
    var pack_ao = 1.0;
    let has_pbr = block_pbr_maps();
    if pbr_normal && has_pbr && !is_foliage_quad {
        let nm = block_normal_map(input.uv);
        let n_xy = nm.xy * 2.0 - 1.0;
        let n_z = sqrt(max(0.0, 1.0 - dot(n_xy, n_xy)));
        let t = normalize(input.tangent.xyz);
        let b = cross(input.normal, t) * input.tangent.w;
        pack_normal = normalize(t * n_xy.x + b * n_xy.y + input.normal * n_z);
        pack_ao = nm.z;
    }

    var smoothness = 0.0;
    var f0 = 0.0;
    var pack_sss = 0.0;
    var porosity = 0.0;
    var emissiveness = 0.0;
    if pbr_specular && has_pbr {
        let sm = block_specular_map(input.uv);
        smoothness = sm.r;
        f0 = sm.g;
        if sm.b > (64.0 / 255.0) {
            pack_sss = sm.b;
        } else {
            porosity = sm.b * (255.0 / 64.0);
        }
        emissiveness = select(sm.a, 0.0, sm.a >= 0.999);
    }

    let view_dir = normalize(input.position);
    let ndotl_flat = dot(flat_normal * normal_scale, frame.light_direction);
    var ndotl = dot(pack_normal, frame.light_direction);
    if frame.dimension == 1 {
        ndotl = max(0.0, flat_normal.y * normal_scale);
    }

    let is_sss_block = input.material == 1u || is_foliage_quad;
    let total_sss = max(select(0.0, sss_strength, is_sss_block), pack_sss);
    let do_sss = dynamic_shadows && frame.has_shadow != 0u && total_sss > 0.0;

    var shadow = vec3<f32>(1.0);
    if frame.dimension == 0 {
        if dynamic_shadows && frame.has_shadow != 0u {
            ndotl *= pow4(lm_sky);
        }
        shadow = sample_shadow(input.position, flat_normal, lm_sky, ndotl_flat, do_sss);
        // Subsurface scattering (lighting.glsl:107-109)
        if do_sss {
            let dist = max(abs(input.position.x), max(abs(input.position.y), abs(input.position.z)));
            let fade = smoothstep(frame.shadow_distance - 32.0, frame.shadow_distance, dist);
            let sss_phase = max(ISOTROPIC_PHASE, xlf_phase(dot(view_dir, frame.light_direction), 0.6));
            sun_ambient += sun_direct * shadow * exp(-(1.0 - total_sss) * 5.0 * abs(ndotl)) * sss_phase * 4.0 * (1.0 - fade);
        }
    }
    ndotl = max(0.0, ndotl);

    // Mellow TorchColor & Colored Block Lights (soul_torch, redstone, sea_lantern, etc.)
    var torch_col = to_linear(vec3<f32>(1.0, 0.75, 0.5));
    if colored_lights {
        let grid_col = block_light_color(input.position);
        if grid_col.a > 0.01 {
            torch_col = mix(torch_col, grid_col.rgb, clamp(grid_col.a, 0.0, 1.0));
        }
    }
    var light_final = torch_col * lm_block + mix(get_min_light(), sun_ambient * pack_ao, lm_sky) + input.colored_light;
    if pbr_specular && emissiveness > 0.0 {
        light_final += vec3<f32>(emissiveness);
    } else if input.emission > 0.0 {
        light_final += vec3<f32>(input.emission * 0.85);
    }
    if frame.dimension == 0 || frame.dimension == 1 {
        light_final += sun_direct * ndotl * shadow;
    }
    light_final *= 1.0 - frame.darkness;
    if pbr_specular && porosity > 0.0 {
        light_final *= 1.0 - porosity * frame.wetness * 0.66 * lm_sky;
    }

    // Mellow Water (gbuffers_water.vsh:48-63 + gbuffers_water.fsh:2115-2131 + water.glsl:138-169)
    if input.translucent && input.fluid == 1u {
        let world_xz = input.position.xz + frame.camera_position.xz;
        let wn = get_mellow_water_normal(world_xz, input.normal, input.tangent);
        let ndotv = clamp(dot(-view_dir, wn), 0.0, 1.0);
        let fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

        let ws = mellow_water_scheme();
        var glcolor_rgb = input.tint.rgb;
        var glcolor_a = input.albedo.a;
        if water_mode >= 1u {
            let biome_srgb = pow(max(input.tint.rgb, vec3<f32>(0.0)), vec3<f32>(1.0 / 2.2));
            glcolor_rgb = to_linear(mix_preserve_c1lum(ws.rgb_srgb, biome_srgb, ws.biome_contrib));
            glcolor_a = ws.alpha;
        }
        if dynamic_shadows && frame.has_shadow != 0u {
            glcolor_rgb *= 0.66;
            glcolor_a *= 1.33;
        }

        var water_albedo = input.albedo.rgb * glcolor_rgb;
        if water_mode == 1u {
            water_albedo = (input.albedo.rgb + vec3<f32>(0.5)) * glcolor_rgb;
        } else if water_mode == 2u {
            water_albedo = glcolor_rgb;
        }
        var water_col = light_final * water_albedo;

        if frame.eye_in == 0u {
            glcolor_a = min(glcolor_a + mellow_water_fog(input.screen, input.position), 1.0);
        }

        if input.normal.y > -0.01 {
            let sun_shadow = select(1.0, shadow.r, dynamic_shadows && frame.has_shadow != 0u);
            let refl = mellow_get_reflection(input.position, view_dir, wn, fresnel, input.normal.y, lm_sky, true, sun_shadow);
            water_col += refl * fresnel;
        }

        return Surface(vec4<f32>(water_col, glcolor_a));
    }

    let albedo = input.albedo.rgb * input.tint.rgb * input.ao;
    var lit_color = light_final * albedo;

    // LabPBR metallic & specular reflections (lighting.glsl:143-170)
    if pbr_specular && has_pbr && !is_foliage_quad {
        let is_metal = f0 >= (230.0 / 255.0);
        if is_metal {
            let metalness = lm_sky * linstep(0.3, 0.75, smoothness);
            lit_color *= mix(vec3<f32>(1.0), albedo * 0.1, metalness);
        }
        if frame.dimension == 0 && ndotl > 0.0 {
            let h = normalize(frame.light_direction - view_dir);
            let f = schlick(h, -view_dir, f0);
            let spec_val = cook_torrance(-view_dir, frame.light_direction, pack_normal, pow2(1.0 - smoothness), h, f);
            let spec_tint = select(vec3<f32>(1.0), albedo, is_metal);
            lit_color += sun_direct * spec_val * spec_tint * ndotl * shadow;
        }
        if smoothness > 0.3 {
            let f = schlick(pack_normal, -view_dir, f0);
            let sun_shadow = select(1.0, shadow.r, dynamic_shadows && frame.has_shadow != 0u);
            let refl = mellow_get_reflection(input.position, view_dir, pack_normal, f, 1.0, lm_sky, false, sun_shadow);
            let refl_tint = select(vec3<f32>(1.0), albedo, is_metal);
            lit_color += smoothness * f * refl * refl_tint;
        }
    }

    // Mellow's exact get_puddles (gbuffers.fsh:57-75 + water.glsl:171-188)
    if puddles && frame.dimension == 0 && frame.wetness > 0.01 && !input.translucent && (input.material == 0u || input.material == 1u) && input.normal.y > 0.99 && lm_sky > 0.9 {
        let world_xz = input.position.xz + frame.camera_position.xz;
        var puddle_str = frame.wetness * linstep(0.9, 0.95, lm_sky);
        puddle_str *= textureSampleLevel(noisetex, noisetex_sampler, world_xz / 50.0, 0.0).r;
        let darkening = pow2(puddle_str);
        puddle_str = smoothstep(1.0 - puddle_coverage, 1.0 - puddle_coverage + 0.03, puddle_str);
        if puddle_str > 0.01 {
            let wn = get_mellow_water_normal(world_xz * 6.0, vec3<f32>(0.0, 1.0, 0.0), input.tangent);
            let ndotv = clamp(dot(-view_dir, wn), 0.0, 1.0);
            let fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);
            let sun_shadow = select(1.0, shadow.r, dynamic_shadows && frame.has_shadow != 0u);
            let puddle_refl = mellow_get_reflection(input.position, view_dir, wn, fresnel, 1.0, lm_sky, true, sun_shadow) * fresnel;
            let ws = mellow_water_scheme();
            // blend_vl(Color.rgb, vec4(WaterColor.rgb * PuddleStrength, 1 - WaterColor.a * Darkening))
            lit_color = lit_color * (1.0 - ws.alpha * darkening) + puddle_refl * puddle_str;
        }
    }

    return Surface(vec4<f32>(lit_color, input.albedo.a));
}
