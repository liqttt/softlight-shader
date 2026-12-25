override bloom: f32 = 0.40;

// The picture at half size
fn post(input: PostInput) -> vec4<f32> {
    if bloom <= 0.0 {
        return vec4<f32>(0.0);
    }
    return vec4<f32>(bloom_shrink(previous, linear_sampler, input.uv, 1.0 / vec2<f32>(textureDimensions(previous))), 1.0);
}
