override lm_falloff: f32 = 1.60;

// Mellow's exact gbuffers_weather.fsh: lights rain/snow streaks with tweak_lightmap,
// desaturates to 0.2, and sets opacity to 0.15!
fn weather(input: WeatherInput) -> vec4<f32> {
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
        let sky_gnd = pal.ground + get_sun_glare(0.0);
        sun_ambient = mix(sun_ambient, mix(sky_gnd, pal.top, 0.5), 0.4);
    }

    let static_sh = smoothstep(0.85, 0.96, lm_sky);
    let torch_col = to_linear(vec3<f32>(1.0, 0.75, 0.5)) * lm_block;
    let light = torch_col + mix(get_min_light(), sun_ambient, lm_sky) + sun_direct * 0.5 * static_sh;

    let lit_col = apply_saturation(input.color.rgb * light, 0.2);
    return vec4<f32>(lit_col, 0.15 * step(0.1, input.color.a));
}
