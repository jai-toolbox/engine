#scope_file
#import "tbx/math";
#scope_export

begin_3d_window_render :: (
    base: *Windowed_Program_3D_Base,
    clear_color: RGBA_Color,
) -> bool {
    if !begin_window_render(*base.wp) return false;
    gl_set_color_buffer_clear_value(clear_color.r, clear_color.g, clear_color.b, clear_color.a);
    gl_clear_color_buffer();
    ui_begin(*base.wp);

    gl_enable_depth_writes();
    gl_discard_fragments_that_fail_depth_test();
    gl_clear_depth_buffer();
    return true;
}

end_3d_window_render :: (base: *Windowed_Program_3D_Base) {
    render_editor_overlays(base);
    if base.current_menu == .NONE {
        if base.camera_look_active render_crosshair(*base.wp.base);
    } else {
        render_menus(*base.wp);
    }
    ui_end(*base.wp);
    drain_ui_audio_events(*base.wp);
    present(base);
}

/*
Here we define what a windowed program 3d is, we do this by literally just enforcing that
for the types we call the following proc on, the procs we call must exist for that type.
*/

run_3d_window_frame :: (
    program: *$Program,
    base: *Windowed_Program_3D_Base,
) {
    begin_frame(base);
    per_frame_update(program);
    render_scene(program);
    end_frame(base);
}

apply_editor_transform :: (
    program: *$Program,
    base: *Windowed_Program_3D_Base,
) {
    if !base.editor_transform_changed return;

    if base.editor_transform_updates.count > 0 {
        for update: base.editor_transform_updates {
            if apply_picked_renderable_transform(program, update.pick_id, update.transform) continue;
            log_error("Could not apply the editor transform for pick ID %", update.pick_id);
        }
        array_resize(*base.editor_transform_updates, 0);
    } else {
        // Preserve the original scalar hand-off for programs that publish an
        // editor transform directly instead of using the shared operation.
        if !apply_picked_renderable_transform(
            program,
            base.editor_transform_pick_id,
            base.editor_transform_matrix,
        ) {
            log_error(
                "Could not apply the editor transform for pick ID %",
                base.editor_transform_pick_id,
            );
        }
    }
    base.editor_transform_changed = false;
}

set_renderable_interaction_perms :: (
    program: *$Program,
    pick_id: u32,
    interaction_perms: Object_Interaction_Perms,
) -> bool {
    return set_object_interaction_perms(
        *program.base_3d,
        pick_id,
        interaction_perms,
    );
}

get_renderable_interaction_perms :: (
    program: *$Program,
    pick_id: u32,
) -> (interaction_perms: Object_Interaction_Perms, found: bool) {
    interaction_perms, found := get_object_interaction_perms(
        *program.base_3d,
        pick_id,
    );
    return interaction_perms, found;
}

set_renderable_selectable :: (
    program: *$Program,
    pick_id: u32,
    selectable: bool,
) -> bool {
    interaction_perms, found := get_renderable_interaction_perms(program, pick_id);
    if !found return false;
    if selectable interaction_perms |= .SELECTABLE;
    else            interaction_perms &= ~.SELECTABLE;
    return set_renderable_interaction_perms(program, pick_id, interaction_perms);
}

set_renderable_transformable :: (
    program: *$Program,
    pick_id: u32,
    transformable: bool,
) -> bool {
    interaction_perms, found := get_renderable_interaction_perms(program, pick_id);
    if !found return false;
    if transformable interaction_perms |= .TRANSFORMABLE;
    else               interaction_perms &= ~.TRANSFORMABLE;
    return set_renderable_interaction_perms(program, pick_id, interaction_perms);
}

// The application owns these textures. The generated bindings assign sampler units.
Windowed_Program_3D_Material_Textures :: struct {
    packed_texture_array: GL_Texture_Handle(.TEXTURE_2D_ARRAY);
    packed_texture_bounds: GL_Texture_Handle(.TEXTURE_1D);
    material_table: GL_Texture_Handle(.TEXTURE_1D);
}

Object_Id :: #type,distinct u64; // Window-local. Zero means no object.

Pickable_Renderable :: struct(Renderable: Type) {
    object_id: Object_Id;
    local_to_world: Matrix4;
    pick_id: u32;
    renderable: Renderable;
}

find_pickable_renderable_by_object_id :: (objects: [] Pickable_Renderable($Renderable), object_id: Object_Id) -> *Pickable_Renderable(Renderable) {
    if !object_id return null;
    for *object: objects if object.object_id == object_id return object;
    return null;
}

find_pickable_renderable_by_pick_id :: (objects: [] Pickable_Renderable($Renderable), pick_id: u32) -> *Pickable_Renderable(Renderable) {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return null;
    for *object: objects if object.pick_id == pick_id return object;
    return null;
}

register_pickable_renderable :: (program: *$Program, renderable: $Renderable, pick_id: u32, local_to_world: Matrix4) -> *Pickable_Renderable(Renderable) {
    object := array_add(*program.objects);
    object.* = .{
        object_id = program.next_object_id,
        local_to_world = local_to_world,
        pick_id = pick_id,
        renderable = renderable,
    };
    program.next_object_id += 1;
    return object;
}

apply_object_transform :: (program: *$Program, object: *Pickable_Renderable($Renderable), local_to_world: Matrix4) -> bool {
    if !object return false;
    // The object owns this transform. Its pickable needs the same matrix for hits
    // and outlines, and each drawing pass needs it in that renderable's matrix slot.
    object.local_to_world = local_to_world;
    if object.pick_id != WINDOWED_PROGRAM_3D_NO_PICK_ID && !set_pickable_transform(*program.picker, object.pick_id, local_to_world)
        object.pick_id = WINDOWED_PROGRAM_3D_NO_PICK_ID; // Its pickable was removed independently.
    #if Program == Windowed_Program_3D_PBR_Directional_Shadows || Program == Windowed_Program_3D_PBR_Directional_Shadows_Skeletal_Animation {
        set_local_to_world_matrix(*program.renderer, object.renderable.shaded, local_to_world);
        set_local_to_world_matrix(*program.depth_renderer, object.renderable.depth, local_to_world);
    } else {
        set_local_to_world_matrix(*program.renderer, object.renderable, local_to_world);
    }
    return true;
}

set_renderable_transform :: (program: *$Program, object_id: Object_Id, local_to_world: Matrix4) -> bool {
    return apply_object_transform(program, find_pickable_renderable_by_object_id(program.objects, object_id), local_to_world);
}

apply_picked_renderable_transform :: (program: *$Program, pick_id: u32, local_to_world: Matrix4) -> bool {
    return apply_object_transform(program, find_pickable_renderable_by_pick_id(program.objects, pick_id), local_to_world);
}

buffer_renderable_geometry :: (renderer: *$Renderer, renderable: *$Renderable, geometry: $Geometry, local_to_world: Matrix4) -> bool {
    assign_geometry_copy(renderable, geometry);
    if !buffer_object(renderer, renderable) return false;
    set_local_to_world_matrix(renderer, renderable.*, local_to_world);
    return true;
}



WINDOWED_PROGRAM_3D_SHADOW_MAP_SIZE :: 1024;

Windowed_Program_3D_Shadow_Map :: struct {
    framebuffer: GL_Framebuffer_Handle;
    depth_texture: GL_Texture_Handle(.TEXTURE_2D);
    initialized: bool;
}

init :: (shadow_map: *Windowed_Program_3D_Shadow_Map) {
    changes:=gl_start_state_recording();
    defer gl_restore_state_changes(changes);
    shadow_map.framebuffer = gl_create_empty_framebuffer();
    shadow_map.depth_texture = gl_create_texture(.TEXTURE_2D);
    gl_define_texture_2d_image(
        shadow_map.depth_texture,
        0,
        .DEPTH_COMPONENT,
        WINDOWED_PROGRAM_3D_SHADOW_MAP_SIZE,
        WINDOWED_PROGRAM_3D_SHADOW_MAP_SIZE,
        .DEPTH_COMPONENT,
        .FLOAT,
        null,
    );
    gl_set_texture_minification_filter(shadow_map.depth_texture, .NEAREST);
    gl_set_texture_magnification_filter(shadow_map.depth_texture, .NEAREST);
    gl_set_texture_wrap_mode(shadow_map.depth_texture, .S, .CLAMP_TO_BORDER);
    gl_set_texture_wrap_mode(shadow_map.depth_texture, .T, .CLAMP_TO_BORDER);
    border_color := float32.[1, 1, 1, 1];
    gl_set_texture_border_color(shadow_map.depth_texture, border_color);

    gl_bind_framebuffer_to_binding_target(.FRAMEBUFFER, shadow_map.framebuffer);
    gl_attach_2d_texture_image_to_framebuffer_bound_to_binding_target(
        .FRAMEBUFFER,
        .DEPTH_ATTACHMENT,
        .TEXTURE_2D,
        shadow_map.depth_texture,
        0,
    );
    shadow_map.initialized = gl_is_bound_framebuffer_complete(.FRAMEBUFFER);
    if !shadow_map.initialized log_error("3D window shadow framebuffer is incomplete");

}

deinit :: (shadow_map: *Windowed_Program_3D_Shadow_Map) {
    if shadow_map.framebuffer != 0 gl_delete_framebuffer(shadow_map.framebuffer);
    if shadow_map.depth_texture.value != 0 gl_delete_texture(shadow_map.depth_texture);
    shadow_map.* = .{};
}

directional_light_clip_matrix :: (
    direction: Vector3,
    center: Vector3,
    half_extent: float32,
    depth_extent: float32,
) -> Matrix4 {
    normalized_direction := normalize(direction);
    eye := center - normalized_direction * depth_extent * 0.5;
    up_hint := WORLD_UP;
    if abs(dot(up_hint, normalized_direction)) > 0.95 up_hint = WORLD_FORWARD;
    right := normalize(cross(up_hint, normalized_direction));
    up := cross(normalized_direction, right);

    world_to_light := Matrix4_Identity;
    world_to_light.coef[0][0] = right.x;
    world_to_light.coef[0][1] = right.y;
    world_to_light.coef[0][2] = right.z;
    world_to_light.coef[0][3] = -dot(right, eye);
    world_to_light.coef[1][0] = up.x;
    world_to_light.coef[1][1] = up.y;
    world_to_light.coef[1][2] = up.z;
    world_to_light.coef[1][3] = -dot(up, eye);
    world_to_light.coef[2][0] = -normalized_direction.x;
    world_to_light.coef[2][1] = -normalized_direction.y;
    world_to_light.coef[2][2] = -normalized_direction.z;
    world_to_light.coef[2][3] = dot(normalized_direction, eye);

    light_to_clip := orthographic_projection_matrix(
        left = -half_extent,
        right = half_extent,
        bottom = -half_extent,
        top = half_extent,
        near = -depth_extent,
        far = depth_extent,
        depth_range_01 = false,
    );
    return light_to_clip * world_to_light;
}

WINDOWED_PROGRAM_3D_MAX_BONES :: 100;

// One CPU pose can feed programs with different linked uniform storage.
Bone_Program_Upload :: struct {
    program:GL_Shader_Program_Handle;
    share_group,generation,link_revision,pose_revision:u64;
}

Windowed_Program_3D_Bone_Buffer :: struct {
    matrices: [WINDOWED_PROGRAM_3D_MAX_BONES] Matrix4;
    synced_matrices: [WINDOWED_PROGRAM_3D_MAX_BONES] Matrix4;
    pickables_need_pose: bool;
    pose_revision:u64;
    program_uploads:[..]Bone_Program_Upload;
    allocator:Allocator;
}

init :: (buffer: *Windowed_Program_3D_Bone_Buffer) {
    buffer.allocator=context.allocator;
    for *matrix: buffer.matrices matrix.* = Matrix4_Identity;
    buffer.synced_matrices = buffer.matrices;
    buffer.pose_revision=1;
}

deinit :: (buffer: *Windowed_Program_3D_Bone_Buffer) {
    push_allocator(buffer.allocator);
    array_free(buffer.program_uploads);
    buffer.* = .{};
}

refresh_skeletal_pose :: (buffer:*Windowed_Program_3D_Bone_Buffer) {
    if memcmp(buffer.matrices.data,buffer.synced_matrices.data,size_of(type_of(buffer.matrices)))==0 return;
    buffer.synced_matrices=buffer.matrices;
    buffer.pose_revision+=1;
    buffer.pickables_need_pose=true;
}

// Prepare this program's pose once per change/link, regardless of whether its
// backend chose default uniforms or a block. This does not own GPU storage.
bind :: (buffer: *Windowed_Program_3D_Bone_Buffer, program:GL_Shader_Program_Handle)->bool {
    refresh_skeletal_pose(buffer);
    if !gl_state || !gl_state.shared_objects return false;
    object:=gl_find_program_object_state(program);
    if !object || !object.linked || !object.uniform_storage return false;
    cache:Bone_Program_Upload=.{program=program,share_group=gl_state.shared_objects.identity,
        generation=object.generation,link_revision=object.uniform_storage.link_revision,pose_revision=buffer.pose_revision};
    existing:*Bone_Program_Upload;
    for *uploaded:buffer.program_uploads if uploaded.program==program {
        if uploaded.share_group==cache.share_group && uploaded.generation==cache.generation &&
           uploaded.link_revision==cache.link_revision && uploaded.pose_revision==cache.pose_revision return true;
        existing=uploaded;break;
    }
    binding:=gl_get_uniform_binding([WINDOWED_PROGRAM_3D_MAX_BONES]Matrix4,program,"bone_transforms");
    if !gl_set_uniform_binding(program,binding,buffer.matrices) return false;
    if existing existing.*=cache;
    else {push_allocator(buffer.allocator);array_add(*buffer.program_uploads,cache);}
    return true;
}

// set_bone_transforms and direct matrix edits both synchronize the source picker.
sync_skeletal_pose :: (buffer: *Windowed_Program_3D_Bone_Buffer, picker: *Picker) {
    refresh_skeletal_pose(buffer);
    if buffer.pickables_need_pose {
        update_skeletal_pickables(picker, buffer.matrices);
        buffer.pickables_need_pose = false;
    }
}
