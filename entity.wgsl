override lm_falloff: f32 = 1.60;
override colored_lights: bool = true;

fn entity(input: EntityInput) -> Surface {
    let lm_block = pow(mellow_lightmap(input.light.x), 4.0001 - lm_falloff);
    var lm_sky = mellow_lightmap(input.light.y);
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

    // The End's light comes from straight above (lighting.glsl:80-81)
    let light_dir = select(frame.light_direction, vec3<f32>(0.0, 1.0, 0.0), frame.dimension == 1);
    let ndotl = max(0.0, dot(input.normal, light_dir));
    let static_sh = smoothstep(0.85, 0.96, lm_sky);
    let torch_col = mellow_torch(block_light_color(input.position), colored_lights);
    var light = torch_col * lm_block + mix(get_min_light(), sun_ambient, lm_sky) + sun_direct * ndotl * static_sh + input.colored_light;
    if input.full_light {
        light = vec3<f32>(1.0);
    }

    // Mellow turns vanilla's directional shade off (oldLighting=false) and lights the hurt flash with the surface
    let base = mix(input.albedo.rgb * input.tint.rgb, input.overlay.rgb, input.overlay.a);
    let color = base * light;
    return Surface(vec4<f32>(color, input.albedo.a * input.tint.a));
}
