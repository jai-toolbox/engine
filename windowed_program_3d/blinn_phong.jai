// One Blinn-Phong renderer, its renderables, and the state its shader consumes.
Windowed_Program_3D_Blinn_Phong :: struct {
    using #as base_3d: Windowed_Program_3D_Base;

    renderer: Blinn_Phong_Renderer;
    objects: [..] Pickable_Renderable(Blinn_Phong_Renderable);
    next_object_id: Object_Id = 1;
    material_textures: Windowed_Program_3D_Material_Textures;

    ambient: float32 = 0.16;
    specular_strength: float32 = 0.25;
    light_direction: Vector3 = .{0.35, 0.80, 0.45};
    uploaded_ambient, uploaded_specular_strength: float32;
    uploaded_light_direction: Vector3;
    clear_color: RGBA_Color = .{0.04, 0.04, 0.05, 1.0};
}

init :: (using program: *Windowed_Program_3D_Blinn_Phong) {
    init(*base_3d);
    if !init(*renderer) return;
    set_uniform(*renderer, renderer.uniform_locations.ambient, ambient);
    set_uniform(*renderer, renderer.uniform_locations.specular_strength, specular_strength);
    set_uniform(*renderer, renderer.uniform_locations.fallback_light_direction, normalize(light_direction));
    uploaded_ambient = ambient;
    uploaded_specular_strength = specular_strength;
    uploaded_light_direction = light_direction;
}

deinit :: (using program: *Windowed_Program_3D_Blinn_Phong) {
    for *object: objects deinit(*object.renderable, *renderer);
    array_free(objects);
    deinit(*renderer);
    deinit(*base_3d);
}

add_renderable :: (
    using program: *Windowed_Program_3D_Blinn_Phong,
    geometry: $T/interface Blinn_Phong_Geometry,
    local_to_world: Matrix4 = Matrix4_Identity,
    interaction_perms: Object_Interaction_Perms = .ALL,
) -> (renderable_pointer: *Blinn_Phong_Renderable, object_id: Object_Id) {
    if !next_object_id return null, 0;
    renderable: Blinn_Phong_Renderable;
    if !buffer_renderable_geometry(*renderer, *renderable, geometry, local_to_world) {
        deinit(*renderable);
        return null, 0;
    }
    pick_id := add_pickable(*picker, geometry, local_to_world, interaction_perms);
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID {
        deinit(*renderable, *renderer);
        return null, 0;
    }
    object := register_pickable_renderable(program, renderable, pick_id, local_to_world);
    return *object.renderable, object.object_id;
}

get_selected_renderable :: (using program: *Windowed_Program_3D_Blinn_Phong) -> *Blinn_Phong_Renderable {
    object := find_pickable_renderable_by_pick_id(objects, selected_pick_id);
    if !object return null;
    return *object.renderable;
}

per_frame_update :: (using program: *Windowed_Program_3D_Blinn_Phong) {
    per_frame_update(*base_3d);
    apply_editor_transform(program, *base_3d);
}

render_scene :: (using program: *Windowed_Program_3D_Blinn_Phong) {
    if !begin_3d_window_render(*base_3d, clear_color) return;
    gl_bind_shader_program(renderer.shader_program_gl_handle);
    set_uniform(*renderer, renderer.uniform_locations.world_to_camera, world_to_camera);
    set_uniform(*renderer, renderer.uniform_locations.camera_to_clip, camera_to_clip);
    set_uniform(*renderer, renderer.uniform_locations.camera_position, camera.position);
    if ambient != uploaded_ambient {
        set_uniform(*renderer, renderer.uniform_locations.ambient, ambient);
        uploaded_ambient = ambient;
    }
    if specular_strength != uploaded_specular_strength {
        set_uniform(*renderer, renderer.uniform_locations.specular_strength, specular_strength);
        uploaded_specular_strength = specular_strength;
    }
    if light_direction != uploaded_light_direction {
        set_uniform(*renderer, renderer.uniform_locations.fallback_light_direction, normalize(light_direction));
        uploaded_light_direction = light_direction;
    }
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_locations.packed_material_textures.textures, material_textures.packed_texture_array);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_locations.packed_material_textures.bounding_boxes, material_textures.packed_texture_bounds);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_locations.packed_material_textures.materials, material_textures.material_table);
    gl_unbind_shader_program();
    for object: objects queue_render(*renderer, object.renderable);
    begin_geometry_render(*base_3d);
    render(*renderer);
    end_geometry_render(*base_3d);
    end_3d_window_render(*base_3d);
}

run :: (using program: *Windowed_Program_3D_Blinn_Phong) {
    while !end_program run_3d_window_frame(program, *base_3d);
}
