override wavy_blocks: bool = true;

// Mellow's exact WAVY_PLANTS formula (gbuffers_terrain.vsh & gbuffers_water.vsh:
// WAVE_SIZE = 1.5, WAVE_SPEED = 0.75, WAVE_AMPLITUDE = 0.1)
fn vertex(input: VertexInput) -> vec3<f32> {
    if !wavy_blocks {
        return input.position;
    }

    let dist_sq = dot(input.position, input.position);
    if dist_sq > 4096.0 { // ViewPos.z > -64
        return input.position;
    }
    let dist_fade = 1.0 - smoothstep(44.0, 64.0, sqrt(dist_sq));

    var world_pos = input.position + frame.camera_position;
    let wave_pos = sin(world_pos / 1.5 + vec3<f32>(frame.time * 0.75));
    let base_noise = wave_pos.x * wave_pos.y * wave_pos.z;

    // Water waves: only smoothly displace top horizontal water surfaces with XZ wave
    if input.fluid == 1u {
        let fy = fract(world_pos.y + 0.005);
        if fy > 0.75 && fy < 0.96 {
            let w_xz = sin(world_pos.x / 1.6 + frame.time * 0.75) * cos(world_pos.z / 1.6 + frame.time * 0.75);
            let amp = (0.045 + frame.rain * 0.035) * dist_fade;
            world_pos.y += w_xz * amp;
        }
        return world_pos - frame.camera_position;
    }

    let height_boost = linstep(100.0, 150.0, world_pos.y) * 0.1;
    let noise = base_noise * (0.1 + frame.rain * 0.1 + height_boost) * dist_fade;

    // 10002 -> id 1: Leaves, vines, hanging moss
    if input.material == 1u {
        world_pos.x += noise * 0.5;
        world_pos.y -= noise * 0.5;
        world_pos.z -= noise * 0.5;
        return world_pos - frame.camera_position;
    }

    // 10004 -> id 2: 1-block tall plants (top vertices wave by Noise)
    if input.material == 2u {
        if fract(world_pos.y + 0.005) > 0.15 {
            world_pos += vec3<f32>(noise);
        }
        return world_pos - frame.camera_position;
    }

    // 10005 -> id 4: 2-block tall plants lower half (top vertices wave by Noise / 2)
    if input.material == 4u {
        if fract(world_pos.y + 0.005) > 0.15 {
            world_pos += vec3<f32>(noise * 0.5);
        }
        return world_pos - frame.camera_position;
    }

    // 10006 -> id 5: 2-block tall plants upper half (bottom vertices wave by Noise / 2, top by Noise)
    if input.material == 5u {
        let factor = select(0.5, 1.0, fract(world_pos.y + 0.005) > 0.15);
        world_pos += vec3<f32>(noise * factor);
        return world_pos - frame.camera_position;
    }

    return input.position;
}
