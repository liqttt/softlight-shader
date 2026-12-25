override bloom: f32 = 0.40;

// The widest blur, 2.3% of the height with the one it starts from: across
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return vec4<f32>(0.0);
    }
    return vec4<f32>(bloom_blur(bloom_mid, linear_sampler, input.uv, vec2<f32>(frame.resolution.y / frame.resolution.x, 0.0) * 0.0202), 1.0);
}
