override bloom: f32 = 0.40;

// The narrowest of Mellow's three blurs, at a quarter of the size: about 0.5% of the picture's height
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return vec4<f32>(0.0);
    }
    let step_uv = max(frame.resolution.y / 1080.0, 1.0) / vec2<f32>(textureDimensions(bloom_half));
    return vec4<f32>(bloom_shrink(bloom_half, linear_sampler, input.uv, step_uv), 1.0);
}
