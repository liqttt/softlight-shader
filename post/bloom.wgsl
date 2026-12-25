override bloom: f32 = 0.40;

// Mellow's bloom (composite7): three blurred copies of the picture, equally weighted, mixed over it
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return input.color;
    }

    let blurred = textureSampleLevel(bloom_small, linear_sampler, input.uv, 0.0).rgb
        + textureSampleLevel(bloom_mid, linear_sampler, input.uv, 0.0).rgb
        + textureSampleLevel(bloom_wide, linear_sampler, input.uv, 0.0).rgb;
    let final_bloom = blurred / 3.0;

    let outdoors = smoothstep(0.1, 0.35, frame.eye_light_smooth.y);
    var bloom_factor = get_luminance(final_bloom) * 0.5 + 0.5;
    bloom_factor += 0.2 * frame.rain * outdoors;
    bloom_factor /= 1.667;

    let mixed = mix(input.color.rgb, final_bloom, clamp(bloom_factor * bloom, 0.0, 0.85));
    return vec4<f32>(mixed, 1.0);
}
