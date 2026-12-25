override bloom: f32 = 0.40;

// The widest blur, 2.3% of the height with the one it starts from: down
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return vec4<f32>(0.0);
    }
    return vec4<f32>(bloom_blur(bloom_wide_x, linear_sampler, input.uv, vec2<f32>(0.0, 0.0202)), 1.0);
}
