// Skeletal PBR keeps animation evaluation outside the window shell. Write the
// current skinning matrices into bone_buffer.matrices before the draw pass.
Windowed_Program_3D_PBR_Skeletal_Animation :: struct {
    using #as base_3d: Windowed_Program_3D_Base;

    renderer: Pbr_Skeletal_Animation_Renderer;
    objects: [..] Pickable_Renderable(Pbr_Skeletal_Animation_Renderable);
    next_object_id: Object_Id = 1;
    bone_buffer: Windowed_Program_3D_Bone_Buffer;
    material_textures: Windowed_Program_3D_Material_Textures;
    lighting: Windowed_Program_3D_PBR_Lighting;
    clear_color: RGBA_Color = .{0.04, 0.04, 0.05, 1.0};
}

init :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    init(*base_3d);
    if !init(*renderer) return;
    upload_lighting(program);
    init(*bone_buffer);
    bind(*bone_buffer,renderer.shader_program_gl_handle);
}

// Call after changing lighting at runtime; init uploads the initial values.
upload_lighting :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    upload_pbr_lighting(*renderer, renderer.uniform_bindings.fragment_uniforms, lighting);
}

deinit :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    for *object: objects deinit(*object.renderable, *renderer);
    array_free(objects);
    deinit(*bone_buffer);
    deinit(*renderer);
    deinit(*base_3d);
}

add_renderable :: (
    using program: *Windowed_Program_3D_PBR_Skeletal_Animation,
    geometry: $T/interface Pbr_Skeletal_Animation_Geometry,
    local_to_world: Matrix4 = Matrix4_Identity,
    interaction_perms: Object_Interaction_Perms = .ALL,
) -> (renderable_pointer: *Pbr_Skeletal_Animation_Renderable, object_id: Object_Id) {
    if !next_object_id return null, 0;
    renderable: Pbr_Skeletal_Animation_Renderable;
    if !buffer_renderable_geometry(*renderer, *renderable, geometry, local_to_world) {
        deinit(*renderable);
        return null, 0;
    }
    // The renderer uses shader vectors. The CPU picker indexes four-element arrays.
    cpu_geometry: Skeletal_Animation_Pickable_Geometry;
    cpu_geometry.positions = geometry.positions;
    cpu_geometry.indices = geometry.indices;
    defer array_free(cpu_geometry.bone_transform_indices);
    defer array_free(cpu_geometry.bone_weights);
    for ids: geometry.bone_indices array_add(*cpu_geometry.bone_transform_indices, .[ids.x, ids.y, ids.z, ids.w]);
    for weights: geometry.bone_weights array_add(*cpu_geometry.bone_weights, .[weights.x, weights.y, weights.z, weights.w]);
    pick_id := add_skeletal_animation_pickable(*picker, cpu_geometry, local_to_world, interaction_perms);
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID {
        deinit(*renderable, *renderer);
        return null, 0;
    }
    bone_buffer.pickables_need_pose = true;
    object := register_pickable_renderable(program, renderable, pick_id, local_to_world);
    return *object.renderable, object.object_id;
}

get_selected_renderable :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) -> *Pbr_Skeletal_Animation_Renderable {
    object := find_pickable_renderable_by_pick_id(objects, selected_pick_id);
    if !object return null;
    return *object.renderable;
}

set_bone_transforms :: (
    using program: *Windowed_Program_3D_PBR_Skeletal_Animation,
    transforms: [] Matrix4,
) {
    for *matrix: bone_buffer.matrices matrix.* = Matrix4_Identity;
    count := min(transforms.count, WINDOWED_PROGRAM_3D_MAX_BONES);
    for i: 0..count - 1 bone_buffer.matrices[i] = transforms[i];
    sync_skeletal_pose(*bone_buffer, *picker);
    bind(*bone_buffer,renderer.shader_program_gl_handle);
}

per_frame_update :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    sync_skeletal_pose(*bone_buffer, *picker);
    per_frame_update(*base_3d);
    apply_editor_transform(program, *base_3d);
}

render_scene :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    sync_skeletal_pose(*bone_buffer, *picker);
    if !begin_3d_window_render(*base_3d, clear_color) return;
    gl_bind_shader_program(renderer.shader_program_gl_handle);
    bind(*bone_buffer,renderer.shader_program_gl_handle);
    set_uniform(*renderer, renderer.uniform_bindings.world_to_camera, world_to_camera);
    set_uniform(*renderer, renderer.uniform_bindings.camera_to_clip, camera_to_clip);
    set_uniform(*renderer, renderer.uniform_bindings.fragment_uniforms.camera_position, camera.position);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_bindings.fragment_uniforms.resources.textures, material_textures.packed_texture_array);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_bindings.fragment_uniforms.resources.bounding_boxes, material_textures.packed_texture_bounds);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, renderer.uniform_bindings.fragment_uniforms.resources.materials, material_textures.material_table);
    gl_unbind_shader_program();
    for object: objects queue_render(*renderer, object.renderable);
    begin_geometry_render(*base_3d);
    {
        changes := gl_start_state_recording();
        defer gl_restore_state_changes(changes);
        render(*renderer);
    }
    end_geometry_render(*base_3d);
    end_3d_window_render(*base_3d);
}

run :: (using program: *Windowed_Program_3D_PBR_Skeletal_Animation) {
    while !end_program run_3d_window_frame(program, *base_3d);
}
