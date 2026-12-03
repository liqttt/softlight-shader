override bloom: f32 = 0.40;

// Smooth 24-tap Vogel-disk multi-scale bloom with IGN rotation (eliminates 4-tap square ghosting around sun/moon)
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return input.color;
    }

    let texel = frame.resolution.y / 720.0 / frame.resolution;
    let base_angle = ign(input.pixel) * 6.2831853;
    let golden_angle = 2.39996323;

    var acc = input.color.rgb * 0.12;
    var w_sum = 0.12;

    for (var i = 0; i < 24; i++) {
        let t = (f32(i) + 0.5) / 24.0;
        let r = mix(1.5, 24.0, t * t);
        let ang = base_angle + f32(i) * golden_angle;
        let offset = vec2<f32>(cos(ang), sin(ang)) * texel * r;
        let w = exp(-t * t * 2.5);
        let s = textureSampleLevel(previous, linear_sampler, input.uv + offset, 0.0).rgb;
        acc += s * w;
        w_sum += w;
    }

    let final_bloom = acc / w_sum;

    let outdoors = smoothstep(0.1, 0.35, frame.eye_light_smooth.y);
    var bloom_factor = get_luminance(final_bloom) * 0.5 + 0.5;
    bloom_factor += 0.2 * frame.rain * outdoors;
    bloom_factor /= 1.667;

    let mixed = mix(input.color.rgb, final_bloom, clamp(bloom_factor * bloom, 0.0, 0.85));
    return vec4<f32>(mixed, 1.0);
}
