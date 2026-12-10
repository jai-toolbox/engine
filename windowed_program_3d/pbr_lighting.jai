// Lighting shared by the five PBR window variants, not the general 3D shell.
#scope_file
Lit_Shader :: #import "tbx/virtual_gpu_rendering/shaders/lit_material";
#scope_export

Windowed_Program_3D_PBR_Lighting :: struct {
    ambient_strength: float32 = 0.03;
    direction: Vector3 = .{-0.35, -0.8, -0.45};
    color: Vector3 = .{1.0, 0.96, 0.90};
    intensity: float32 = 2.25;
}

pbr_directional_light :: (settings: Windowed_Program_3D_PBR_Lighting) -> Lit_Shader.Lit_Material_Directional_Light {
    return .{direction = normalize(settings.direction), color = settings.color, intensity = settings.intensity, enabled = true};
}

#scope_module

// Stage values during init and explicit upload_lighting calls after application edits.
// The generated draw flushes them; use flush_uniforms before native readback.
// Rendering never polls lighting settings or resends this static configuration.
upload_pbr_lighting :: (renderer: *$Renderer, uniforms: *$Uniform_Bindings, settings: Windowed_Program_3D_PBR_Lighting) {
    light := pbr_directional_light(settings);
    set_uniform(renderer, *uniforms.ambient_strength, settings.ambient_strength);
    set_uniform(renderer, *uniforms.lights.directional_count, 1);
    set_uniform(renderer, *uniforms.lights.point_count, 0);
    set_uniform(renderer, *uniforms.lights.spot_count, 0);
    set_uniform(renderer, *uniforms.lights.directional[0].direction, light.direction);
    set_uniform(renderer, *uniforms.lights.directional[0].color, light.color);
    set_uniform(renderer, *uniforms.lights.directional[0].intensity, light.intensity);
    set_uniform(renderer, *uniforms.lights.directional[0].enabled, light.enabled);
}
