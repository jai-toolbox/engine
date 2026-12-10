// PBR variant with a borrowed HDR lightmap bound to texture unit 3.
Windowed_Program_3D_PBR_Lightmapped :: struct {
    using #as base_3d: Windowed_Program_3D_Base;

    renderer: Pbr_Lightmapped_Renderer;
    objects: [..] Pickable_Renderable(Pbr_Lightmapped_Renderable);
    next_object_id: Object_Id = 1;
    material_textures: Windowed_Program_3D_Material_Textures;
    lightmap_texture: GL_Texture_Handle(.TEXTURE_2D);
    lighting: Windowed_Program_3D_PBR_Lighting;
    clear_color: RGBA_Color = .{0.04, 0.04, 0.05, 1.0};
}

init :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    init(*base_3d);
    if !init(*renderer) return;
    upload_lighting(program);
}

// Call after changing lighting at runtime; init stages the initial values.
upload_lighting :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    upload_pbr_lighting(*renderer, *renderer.uniform_bindings.pbr, lighting);
}

deinit :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    for *object: objects deinit(*object.renderable, *renderer);
    array_free(objects);
    deinit(*renderer);
    deinit(*base_3d);
}

add_renderable :: (
    using program: *Windowed_Program_3D_PBR_Lightmapped,
    geometry: $T/interface Pbr_Lightmapped_Geometry,
    local_to_world: Matrix4 = Matrix4_Identity,
    interaction_perms: Object_Interaction_Perms = .ALL,
) -> (renderable_pointer: *Pbr_Lightmapped_Renderable, object_id: Object_Id) {
    if !next_object_id return null, 0;
    renderable: Pbr_Lightmapped_Renderable;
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

get_selected_renderable :: (using program: *Windowed_Program_3D_PBR_Lightmapped) -> *Pbr_Lightmapped_Renderable {
    object := find_pickable_renderable_by_pick_id(objects, selected_pick_id);
    if !object return null;
    return *object.renderable;
}

per_frame_update :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    per_frame_update(*base_3d);
    apply_editor_transform(program, *base_3d);
}

render_scene :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    if !begin_3d_window_render(*base_3d, clear_color) return;
    gl_bind_shader_program(renderer.shader_program_gl_handle);
    set_uniform(*renderer, *renderer.uniform_bindings.world_to_camera, world_to_camera);
    set_uniform(*renderer, *renderer.uniform_bindings.camera_to_clip, camera_to_clip);
    set_uniform(*renderer, *renderer.uniform_bindings.pbr.camera_position, camera.position);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, *renderer.uniform_bindings.pbr.resources.textures, material_textures.packed_texture_array);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, *renderer.uniform_bindings.pbr.resources.bounding_boxes, material_textures.packed_texture_bounds);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, *renderer.uniform_bindings.pbr.resources.materials, material_textures.material_table);
    bind_texture_to_unit_selected_by_sampler_uniform(*renderer, *renderer.uniform_bindings.lightmap, lightmap_texture);
    gl_unbind_shader_program();
    for object: objects queue_render(*renderer, object.renderable);
    begin_geometry_render(*base_3d);
    render(*renderer);
    end_geometry_render(*base_3d);
    end_3d_window_render(*base_3d);
}

run :: (using program: *Windowed_Program_3D_PBR_Lightmapped) {
    while !end_program run_3d_window_frame(program, *base_3d);
}
