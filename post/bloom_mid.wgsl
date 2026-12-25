override bloom: f32 = 0.40;

// The middle blur, 1.1% of the height with the one it starts from: down
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return vec4<f32>(0.0);
    }
    return vec4<f32>(bloom_blur(bloom_mid_x, linear_sampler, input.uv, vec2<f32>(0.0, 0.0099)), 1.0);
}
