override lm_falloff: f32 = 1.60;
override colored_lights: bool = true;

fn entity(input: EntityInput) -> Surface {
    let lm_block = pow(max(input.light.x * 1.06667 - 0.0625, 0.0), 4.0001 - lm_falloff);
    var lm_sky = max(input.light.y * 1.06667 - 0.0625, 0.0);
    if frame.dimension != 0 {
        lm_sky = 1.0;
    }

    var lc = mellow_light_colors();
    var sun_ambient = lc.ambient;
    let sun_direct = lc.direct;

    if frame.dimension == 0 {
        var pal = mellow_sky_palette();
        let ndotu = clamp(input.normal.y, -1.0, 1.0);
        let sky_gnd = pal.ground + get_sun_glare(clamp(dot(input.normal, frame.sun_direction), -1.0, 1.0));
        sun_ambient = mix(sun_ambient, mix(sky_gnd, pal.top, ndotu * 0.5 + 0.5), 0.4);
    }

    let ndotl = max(0.0, dot(input.normal, frame.light_direction));
    let static_sh = smoothstep(0.85, 0.96, lm_sky);
    var torch_col = to_linear(vec3<f32>(1.0, 0.75, 0.5));
    if colored_lights {
        let grid_col = block_light_color(input.position);
        if grid_col.a > 0.01 {
            torch_col = mix(torch_col, grid_col.rgb, clamp(grid_col.a, 0.0, 1.0));
        }
    }
    var light = torch_col * lm_block + mix(get_min_light(), sun_ambient, lm_sky) + sun_direct * ndotl * static_sh + input.colored_light;
    if input.full_light {
        light = vec3<f32>(1.0);
    }

    var color = input.albedo.rgb * input.tint.rgb * input.shade * light;
    color = mix(color, input.overlay.rgb, input.overlay.a);
    return Surface(vec4<f32>(color, input.albedo.a * input.tint.a));
}
