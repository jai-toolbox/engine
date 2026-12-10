WINDOWED_PROGRAM_3D_NO_PICK_ID :: 0;

#scope_file
Outline_Shader :: #import "tbx/virtual_gpu_rendering/shaders/selection_outline";
outline_defaults :: Outline_Shader.Selection_Outline_Uniforms.{};
#scope_export
DEFAULT_SELECTION_OUTLINE_DEPTH_EPSILON :: #run outline_defaults.depth_epsilon;

Object_Interaction_Perms :: enum_flags u8 {
    NONE          :: 0;
    SELECTABLE    :: 1;
    TRANSFORMABLE :: 2;
    ALL           :: SELECTABLE | TRANSFORMABLE;
}

Pickable_Geometry :: struct {
    indices: [..] u32;
    positions: [..] Vector3;
}

Skeletal_Animation_Pickable_Geometry :: struct {
    indices: [..] u32;
    positions: [..] Vector3;
    bone_transform_indices: [..] [4] u32;
    bone_weights: [..] [4] float32;
}

Pickable :: struct {
    pick_id: u32; // Assigned at registration and stable until this pickable is removed.
    visible := true;
    interaction_perms: Object_Interaction_Perms;
    mesh: Camera_Per_Object_Transform_Selection_Depth_Renderable;
    local_to_world: Matrix4 = Matrix4_Identity;
    local_bounds_min: Vector3;
    local_bounds_max: Vector3;
    local_bounds_valid: bool;

    /*
    we store this data because we want to allow picking on animated things
    but then the shader doesn't accept in bone things yet so we do a cpu side and rebuffer
    which is really bad but works for now I guess.
    */
    bind_positions: [..] Vector3;
    bone_transform_indices: [..] [4] u32;
    bone_weights: [..] [4] float32;
}

Picker :: struct {
    scene_depth_framebuffer: GL_Framebuffer_Handle;
    selected_depth_framebuffer: GL_Framebuffer_Handle;
    selected_depth_texture: GL_Texture_Handle(.TEXTURE_2D);
    scene_depth_texture: GL_Texture_Handle(.TEXTURE_2D);
    width: u32;
    height: u32;
    scene_depth_framebuffer_complete: bool;
    selected_depth_framebuffer_complete: bool;

    selected_depth_renderer: Camera_Per_Object_Transform_Selection_Depth_Renderer;
    outline_renderer: Object_Id_Selection_Outline_Renderer;

    pickables: [..] Pickable;
    next_pick_id: u32 = 1;
}

update_pickable_local_bounds :: (pickable: *Pickable) {
    positions := pickable.mesh.positions;
    if positions.count == 0 {
        pickable.local_bounds_valid = false;
        return;
    }

    bounds_min := positions[0];
    bounds_max := positions[0];
    for position: positions {
        bounds_min.x = min(bounds_min.x, position.x);
        bounds_min.y = min(bounds_min.y, position.y);
        bounds_min.z = min(bounds_min.z, position.z);
        bounds_max.x = max(bounds_max.x, position.x);
        bounds_max.y = max(bounds_max.y, position.y);
        bounds_max.z = max(bounds_max.z, position.z);
    }
    pickable.local_bounds_min = bounds_min;
    pickable.local_bounds_max = bounds_max;
    pickable.local_bounds_valid = true;
}

resize :: (using picker: *Picker, new_width: u32, new_height: u32) -> bool {
    if new_width == 0 || new_height == 0 return false;
    if scene_depth_framebuffer_complete && selected_depth_framebuffer_complete &&
       width == new_width && height == new_height return true;

    width = new_width;
    height = new_height;

    gl_define_texture_2d_image(scene_depth_texture, 0, .DEPTH_COMPONENT32F, xx width, xx height, .DEPTH_COMPONENT, .FLOAT);
    gl_define_texture_2d_image(selected_depth_texture, 0, .DEPTH_COMPONENT32F, xx width, xx height, .DEPTH_COMPONENT, .FLOAT);

    gl_bind_framebuffer_to_binding_target(.FRAMEBUFFER, scene_depth_framebuffer);
    gl_attach_2d_texture_image_to_framebuffer_bound_to_binding_target(
        .FRAMEBUFFER,
        .DEPTH_ATTACHMENT,
        .TEXTURE_2D,
        scene_depth_texture,
        0,
    );

    scene_depth_framebuffer_complete = gl_is_bound_framebuffer_complete(.FRAMEBUFFER);
    if !scene_depth_framebuffer_complete {
        scene_status := gl_get_status_of_framebuffer_bound_to_binding_target(.FRAMEBUFFER);
        log_error("Windowed Program 3D scene-depth framebuffer incomplete, status: 0x%", formatInt(scene_status, base = 16));
    }

    gl_bind_framebuffer_to_binding_target(.FRAMEBUFFER, selected_depth_framebuffer);
    gl_attach_2d_texture_image_to_framebuffer_bound_to_binding_target(
        .FRAMEBUFFER,
        .DEPTH_ATTACHMENT,
        .TEXTURE_2D,
        selected_depth_texture,
        0,
    );

    selected_depth_framebuffer_complete = gl_is_bound_framebuffer_complete(.FRAMEBUFFER);
    if !selected_depth_framebuffer_complete {
        status := gl_get_status_of_framebuffer_bound_to_binding_target(.FRAMEBUFFER);
        log_error("Windowed Program 3D selection-depth framebuffer incomplete, status: 0x%", formatInt(status, base = 16));
    } else {
        gl_set_depth_writes(GL_TRUE);
        gl_clear_depth_buffer();
    }

    gl_bind_default_framebuffer(.FRAMEBUFFER);
    return scene_depth_framebuffer_complete && selected_depth_framebuffer_complete;
}

init :: (
    using picker: *Picker,
    initial_width: u32,
    initial_height: u32,
) -> bool {
    init(*selected_depth_renderer);
    init(*outline_renderer);

    scene_depth_framebuffer = gl_create_empty_framebuffer();
    selected_depth_framebuffer = gl_create_empty_framebuffer();

    scene_depth_texture = gl_create_texture(.TEXTURE_2D);
    selected_depth_texture = gl_create_texture(.TEXTURE_2D);
    for texture: GL_Texture_Handle(.TEXTURE_2D).[scene_depth_texture, selected_depth_texture] {
        gl_set_texture_minification_filter(texture, .NEAREST);
        gl_set_texture_magnification_filter(texture, .NEAREST);
        gl_set_texture_wrap_mode(texture, .S, .CLAMP_TO_EDGE);
        gl_set_texture_wrap_mode(texture, .T, .CLAMP_TO_EDGE);
    }

    return resize(picker, initial_width, initial_height);
}

deinit :: (using picker: *Picker) {
    for *pickable: pickables {
        deinit(*pickable.mesh, *selected_depth_renderer);
        array_free(pickable.bind_positions);
        array_free(pickable.bone_transform_indices);
        array_free(pickable.bone_weights);
    }
    array_free(pickables);

    deinit(*outline_renderer);
    deinit(*selected_depth_renderer);

    if selected_depth_texture.value != 0 gl_delete_texture(selected_depth_texture);
    if scene_depth_texture.value != 0 gl_delete_texture(scene_depth_texture);
    if selected_depth_framebuffer != 0 gl_delete_framebuffer(selected_depth_framebuffer);
    if scene_depth_framebuffer != 0 gl_delete_framebuffer(scene_depth_framebuffer);
    picker.* = .{};
}

add_pickable :: (
    using picker: *Picker,
    geometry: $T/interface Pickable_Geometry,
    local_to_world: Matrix4,
    interaction_perms: Object_Interaction_Perms = .ALL,
) -> u32 {
    pick_id := next_pick_id;

    pickable: Pickable;
    pickable.pick_id = pick_id;
    pickable.interaction_perms = interaction_perms;
    pickable.local_to_world = local_to_world;
    array_copy(*pickable.mesh.indices, geometry.indices);
    array_copy(*pickable.mesh.positions, geometry.positions);
    update_pickable_local_bounds(*pickable);

    if !buffer_object(*selected_depth_renderer, *pickable.mesh) {
        deinit(*pickable.mesh);
        return WINDOWED_PROGRAM_3D_NO_PICK_ID;
    }

    set_local_to_world_matrix(*selected_depth_renderer, pickable.mesh, local_to_world);
    array_add(*pickables, pickable);
    next_pick_id += 1;
    return pick_id;
}

add_skeletal_animation_pickable :: (
    picker: *Picker,
    geometry: $T/interface Skeletal_Animation_Pickable_Geometry,
    local_to_world: Matrix4,
    interaction_perms: Object_Interaction_Perms = .ALL,
) -> u32 {
    pick_id := add_pickable(picker, geometry, local_to_world, interaction_perms);
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return pick_id;

    pickable := *picker.pickables[picker.pickables.count - 1];
    array_copy(*pickable.bind_positions, geometry.positions);
    array_copy(*pickable.bone_transform_indices, geometry.bone_transform_indices);
    array_copy(*pickable.bone_weights, geometry.bone_weights);
    return pick_id;
}

remove_pickable :: (
    using picker: *Picker,
    pick_id: u32,
) -> bool {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return false;

    for *pickable, index: pickables {
        if pickable.pick_id != pick_id continue;

        deinit(*pickable.mesh, *selected_depth_renderer);
        array_free(pickable.bind_positions);
        array_free(pickable.bone_transform_indices);
        array_free(pickable.bone_weights);
        array_ordered_remove_by_index(*pickables, index);
        return true;
    }
    return false;
}

update_pickable_geometry :: (
    using picker: *Picker,
    pick_id: u32,
    geometry: $T/interface Pickable_Geometry,
) -> bool {
    for *pickable: pickables {
        if pickable.pick_id != pick_id continue;
        allocation_changed := pickable.mesh.positions.count != geometry.positions.count;
        if allocation_changed unbuffer_object(*selected_depth_renderer, *pickable.mesh);
        array_copy(*pickable.mesh.indices, geometry.indices);
        array_copy(*pickable.mesh.positions, geometry.positions);
        update_pickable_local_bounds(pickable);
        if allocation_changed {
            if !buffer_object(*selected_depth_renderer, *pickable.mesh) return false;
            set_local_to_world_matrix(
                *selected_depth_renderer,
                pickable.mesh,
                pickable.local_to_world,
            );
        } else {
            if !update_object_indices(
                *selected_depth_renderer,
                pickable.mesh.object_index,
                pickable.mesh.indices,
            ) return false;
            rebuffer_object(*selected_depth_renderer, pickable.mesh);
        }
        return true;
    }
    return false;
}

update_skeletal_pickables :: (
    using picker: *Picker,
    bone_transforms: [] Matrix4,
) {
    for *pickable: pickables {
        if pickable.bind_positions.count == 0 continue;

        vertex_count := min(
            pickable.bind_positions.count,
            min(pickable.bone_transform_indices.count, pickable.bone_weights.count),
        );
        for vertex_index: 0..vertex_count - 1 {
            bind_position := pickable.bind_positions[vertex_index];
            bind_position_4 := Vector4.{bind_position.x, bind_position.y, bind_position.z, 1.0};
            skeletal_animation_position: Vector4;
            total_weight: float32;

            for influence_index: 0..3 {
                bone_index := pickable.bone_transform_indices[vertex_index][influence_index];
                weight := pickable.bone_weights[vertex_index][influence_index];
                if bone_index >= bone_transforms.count || weight <= 0 continue;
                skeletal_animation_position += (bone_transforms[bone_index] * bind_position_4) * weight;
                total_weight += weight;
            }

            if total_weight == 0 {
                pickable.mesh.positions[vertex_index] = bind_position;
            } else {
                pickable.mesh.positions[vertex_index] = .{
                    skeletal_animation_position.x,
                    skeletal_animation_position.y,
                    skeletal_animation_position.z,
                };
            }
        }
        update_pickable_local_bounds(pickable);
        rebuffer_object(*selected_depth_renderer, pickable.mesh);
    }
}

set_pickable_transform :: (
    using picker: *Picker,
    pick_id: u32,
    local_to_world: Matrix4,
) -> bool {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return false;
    for *pickable: pickables {
        if pickable.pick_id == pick_id {
            pickable.local_to_world = local_to_world;
            set_local_to_world_matrix(*selected_depth_renderer, pickable.mesh, local_to_world);
            return true;
        }
    }
    return false;
}

get_pickable_transform :: (
    using picker: *Picker,
    pick_id: u32,
) -> (local_to_world: Matrix4, found: bool) {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return Matrix4_Identity, false;
    for pickable: pickables {
        if pickable.pick_id == pick_id return pickable.local_to_world, true;
    }
    return Matrix4_Identity, false;
}

get_pickable_interaction_perms :: (
    using picker: *Picker,
    pick_id: u32,
) -> (interaction_perms: Object_Interaction_Perms, found: bool) {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return .NONE, false;
    for pickable: pickables {
        if pickable.pick_id == pick_id return pickable.interaction_perms, true;
    }
    return .NONE, false;
}

set_pickable_interaction_perms :: (
    using picker: *Picker,
    pick_id: u32,
    interaction_perms: Object_Interaction_Perms,
) -> bool {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return false;
    for *pickable: pickables {
        if pickable.pick_id != pick_id continue;

        pickable.interaction_perms = interaction_perms;
        return true;
    }
    return false;
}

pickable_is_transformable :: (
    picker: *Picker,
    pick_id: u32,
) -> bool {
    for pickable: picker.pickables {
        if pickable.pick_id == pick_id {
            return pickable.visible && has_any_flags(.TRANSFORMABLE, pickable.interaction_perms);
        }
    }
    return false;
}

Pick_Hit :: struct {
    pick_id: u32;
    distance: float32;
    interaction_perms: Object_Interaction_Perms;
}

ray_intersects_bounds :: (
    ray_origin: Vector3,
    ray_direction: Vector3,
    bounds_min: Vector3,
    bounds_max: Vector3,
) -> bool {
    minimum_distance: float32 = 0;
    maximum_distance: float32 = FLOAT32_MAX;
    for axis: 0..2 {
        origin := ray_origin.component[axis];
        direction := ray_direction.component[axis];
        minimum := bounds_min.component[axis];
        maximum := bounds_max.component[axis];

        if abs(direction) <= 0.0000001 {
            if origin < minimum || origin > maximum return false;
            continue;
        }

        inverse_direction := 1.0 / direction;
        entry := (minimum - origin) * inverse_direction;
        exit := (maximum - origin) * inverse_direction;
        if entry > exit swap(*entry, *exit);
        minimum_distance = max(minimum_distance, entry);
        maximum_distance = min(maximum_distance, exit);
        if maximum_distance < minimum_distance return false;
    }
    return maximum_distance >= 0;
}

ray_triangle_distance :: (
    ray_origin: Vector3,
    ray_direction: Vector3,
    a: Vector3,
    b: Vector3,
    c: Vector3,
) -> (distance: float32, hit: bool) {
    edge_ab := b - a;
    edge_ac := c - a;
    perpendicular := cross(ray_direction, edge_ac);
    determinant := dot(edge_ab, perpendicular);
    if abs(determinant) <= 0.0000001 return 0, false;

    inverse_determinant := 1.0 / determinant;
    origin_to_a := ray_origin - a;
    u := dot(origin_to_a, perpendicular) * inverse_determinant;
    if u < 0 || u > 1 return 0, false;

    q := cross(origin_to_a, edge_ab);
    v := dot(ray_direction, q) * inverse_determinant;
    if v < 0 || u + v > 1 return 0, false;

    ray_distance := dot(edge_ac, q) * inverse_determinant;
    return ray_distance, ray_distance >= 0;
}

Ray_Pick :: struct {
    ray_origin, ray_direction: Vector3;
    hits: *[..] Pick_Hit;
}

// Keep the ray direction's magnitude so distances from different object spaces compare directly.
ray_mesh_distance :: (
    origin: Vector3, direction: Vector3,
    positions: [] Vector3, indices: [] u32,
    bounds_min: Vector3, bounds_max: Vector3,
) -> (distance: float32, hit: bool) {
    if length_squared(direction) <= 0.0000001 return 0, false;
    if !ray_intersects_bounds(origin, direction, bounds_min, bounds_max) return 0, false;

    closest := FLOAT32_MAX;
    for triangle: 0..indices.count / 3 - 1 {
        a := indices[triangle * 3];
        b := indices[triangle * 3 + 1];
        c := indices[triangle * 3 + 2];
        if a >= positions.count || b >= positions.count || c >= positions.count continue;
        distance, hit := ray_triangle_distance(origin, direction, positions[a], positions[b], positions[c]);
        if hit && distance < closest closest = distance;
    }
    return closest, closest < FLOAT32_MAX;
}

test_pick_surface :: (query: *Ray_Pick, pickable: *Pickable) {
    if !pickable.local_bounds_valid return;
    ok, world_to_local := inverse(pickable.local_to_world);
    if !ok return;
    distance, hit := ray_mesh_distance(
        transform_point(world_to_local, query.ray_origin), transform_vector(world_to_local, query.ray_direction),
        pickable.mesh.positions, pickable.mesh.indices, pickable.local_bounds_min, pickable.local_bounds_max,
    );
    if hit array_add(query.hits, .{pick_id=pickable.pick_id, distance=distance, interaction_perms=pickable.interaction_perms});
}

pick_all :: (
    picker: *Picker,
    ray_origin: Vector3,
    ray_direction: Vector3,
    hits: *[..] Pick_Hit,
) {
    array_resize(hits, 0);
    query := Ray_Pick.{ray_origin, ray_direction, hits};
    for *p: picker.pickables if p.visible test_pick_surface(*query, p);

    sort_and_filter_selectable_hits(hits);
}

// A visible nonselectable surface occludes every hit behind it.
sort_and_filter_selectable_hits :: (hits: *[..] Pick_Hit) {
    if hits.count > 1 {
        for i: 0..hits.count - 2 {
            for j: i + 1..hits.count - 1 {
                if hits.*[j].distance < hits.*[i].distance swap(*hits.*[i], *hits.*[j]);
            }
        }
    }

    selectable_hit_count: s64;
    for hit: hits.* {
        if !has_any_flags(.SELECTABLE, hit.interaction_perms) break;
        hits.*[selectable_hit_count] = hit;
        selectable_hit_count += 1;
    }
    array_resize(hits, selectable_hit_count);
}

project_to_screen :: (
    local_position: Vector3,
    local_to_world: Matrix4,
    world_to_camera: Matrix4,
    camera_to_clip: Matrix4,
    viewport_width: s32,
    viewport_height: s32,
) -> (screen: Vector2, ndc_depth: float32, ok: bool) {
    clip := camera_to_clip
        * world_to_camera
        * local_to_world
        * Vector4.{local_position.x, local_position.y, local_position.z, 1};
    if clip.w <= 0.000001 return .{}, 0, false;

    ndc := clip / clip.w;
    screen_position := Vector2.{
        (ndc.x + 1.0) * 0.5 * cast(float32) viewport_width,
        (ndc.y + 1.0) * 0.5 * cast(float32) viewport_height,
    };
    return screen_position, ndc.z, true;
}

projected_triangle_overlaps_rectangle :: (
    a: Vector2,
    b: Vector2,
    c: Vector2,
    rectangle_min: Vector2,
    rectangle_max: Vector2,
) -> bool {
    triangle_min := Vector2.{min(a.x, min(b.x, c.x)), min(a.y, min(b.y, c.y))};
    triangle_max := Vector2.{max(a.x, max(b.x, c.x)), max(a.y, max(b.y, c.y))};
    if triangle_max.x < rectangle_min.x || triangle_min.x > rectangle_max.x ||
       triangle_max.y < rectangle_min.y || triangle_min.y > rectangle_max.y return false;

    rectangle_corners := Vector2.[
        .{rectangle_min.x, rectangle_min.y},
        .{rectangle_max.x, rectangle_min.y},
        .{rectangle_max.x, rectangle_max.y},
        .{rectangle_min.x, rectangle_max.y},
    ];
    triangle := Vector2.[a, b, c];

    /*
    x and Y were tested by the bounding boxes above. The remaining SAT
    axes are the normals of the triangle's three edges.
    */
    for edge_index: 0..2 {
        edge := triangle[(edge_index + 1) % 3] - triangle[edge_index];
        axis := Vector2.{-edge.y, edge.x};
        if length_squared(axis) <= 0.000001 continue;

        triangle_projection_min := dot(axis, triangle[0]);
        triangle_projection_max := triangle_projection_min;
        for vertex_index: 1..2 {
            projection := dot(axis, triangle[vertex_index]);
            triangle_projection_min = min(triangle_projection_min, projection);
            triangle_projection_max = max(triangle_projection_max, projection);
        }

        rectangle_projection_min := dot(axis, rectangle_corners[0]);
        rectangle_projection_max := rectangle_projection_min;
        for corner_index: 1..3 {
            projection := dot(axis, rectangle_corners[corner_index]);
            rectangle_projection_min = min(rectangle_projection_min, projection);
            rectangle_projection_max = max(rectangle_projection_max, projection);
        }

        if triangle_projection_max < rectangle_projection_min ||
           rectangle_projection_max < triangle_projection_min return false;
    }
    return true;
}

Rectangle_Pick :: struct {
    rectangle_min, rectangle_max: Vector2;
    viewport_width, viewport_height: s32;
    world_to_camera, camera_to_clip: Matrix4;
    pick_ids: *[..] u32;
}

mesh_overlaps_pick_rectangle :: (
    using query: *Rectangle_Pick,
    positions: [] Vector3, indices: [] u32, local_to_world: Matrix4,
) -> bool {
    triangle_count := indices.count / 3;
    for triangle_index: 0..triangle_count - 1 {
        index_a := indices[triangle_index * 3 + 0];
        index_b := indices[triangle_index * 3 + 1];
        index_c := indices[triangle_index * 3 + 2];
        if index_a >= positions.count || index_b >= positions.count || index_c >= positions.count continue;

        a, depth_a, a_ok := project_to_screen(
            positions[index_a], local_to_world, world_to_camera,
            camera_to_clip, viewport_width, viewport_height,
        );
        b, depth_b, b_ok := project_to_screen(
            positions[index_b], local_to_world, world_to_camera,
            camera_to_clip, viewport_width, viewport_height,
        );
        c, depth_c, c_ok := project_to_screen(
            positions[index_c], local_to_world, world_to_camera,
            camera_to_clip, viewport_width, viewport_height,
        );
        if !a_ok || !b_ok || !c_ok continue;
        if (depth_a < -1 && depth_b < -1 && depth_c < -1) ||
           (depth_a > 1 && depth_b > 1 && depth_c > 1) continue;

        if projected_triangle_overlaps_rectangle(
            a, b, c, rectangle_min, rectangle_max,
        ) return true;
    }
    return false;
}

test_pick_surface :: (query: *Rectangle_Pick, pickable: *Pickable) {
    if !has_any_flags(.SELECTABLE, pickable.interaction_perms) return;
    if mesh_overlaps_pick_rectangle(query, pickable.mesh.positions, pickable.mesh.indices, pickable.local_to_world) {
        array_add(query.pick_ids, pickable.pick_id);
    }
}

pick_in_screen_rectangle :: (
    picker: *Picker,
    start_mouse: Vector2,
    end_mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
    world_to_camera: Matrix4,
    camera_to_clip: Matrix4,
    pick_ids: *[..] u32,
) {
    array_resize(pick_ids, 0);
    if viewport_width <= 0 || viewport_height <= 0 return;
    query := Rectangle_Pick.{
        rectangle_min = .{min(start_mouse.x, end_mouse.x), min(start_mouse.y, end_mouse.y)},
        rectangle_max = .{max(start_mouse.x, end_mouse.x), max(start_mouse.y, end_mouse.y)},
        viewport_width = viewport_width, viewport_height = viewport_height,
        world_to_camera = world_to_camera, camera_to_clip = camera_to_clip, pick_ids = pick_ids,
    };
    for *p: picker.pickables if p.visible test_pick_surface(*query, p);
}

pick_id_is_selected :: (selected_pick_ids: [] u32, pick_id: u32) -> bool {
    for selected_id: selected_pick_ids {
        if selected_id == pick_id return true;
    }
    return false;
}

// The scene depth pass has already uploaded all pickables in this order.
// Draw selected ranges from that same element buffer so the two passes do
// not replace each other's index cache every frame. Adjacent selected
// objects share a draw call, including the select-all case.
draw_selected_object_depth_for_outline :: (
    using picker: *Picker,
    selected_pick_ids: [] u32,
) -> bool {
    gl_bind_shader_program(selected_depth_renderer.shader_program_gl_handle);
    if !flush_uniforms(*selected_depth_renderer) return false;
    gl_bind_vertex_array(selected_depth_renderer.vertex_attribute_array_gl_handle);

    first_index: s64;
    range_first_index: s64;
    range_index_count: s64;
    has_selection := false;
    for pickable: pickables {
        if !pickable.visible continue;
        if pick_id_is_selected(selected_pick_ids, pickable.pick_id) {
            has_selection = true;
            if range_index_count == 0 range_first_index = first_index;
            range_index_count += pickable.mesh.indices.count;
        } else if range_index_count > 0 {
            gl_draw_indexed_vertices_from_bound_vertex_array(
                .TRIANGLES,
                cast(GLsizei) range_index_count,
                GL_UNSIGNED_INT,
                cast(*void) (range_first_index * size_of(u32)),
            );
            range_index_count = 0;
        }
        first_index += pickable.mesh.indices.count;
    }
    if range_index_count > 0 {
        gl_draw_indexed_vertices_from_bound_vertex_array(
            .TRIANGLES,
            cast(GLsizei) range_index_count,
            GL_UNSIGNED_INT,
            cast(*void) (range_first_index * size_of(u32)),
        );
    }

    gl_unbind_vertex_array();
    gl_unbind_shader_program();
    return has_selection;
}

prepare_selection_outline :: (
    using picker: *Picker,
    selected_pick_ids: [] u32,
    world_to_camera: Matrix4,
    camera_to_clip: Matrix4,
) -> bool {
    if !scene_depth_framebuffer_complete || !selected_depth_framebuffer_complete ||
       selected_pick_ids.count == 0 {
        return false;
    }

    changes:=gl_start_state_recording();
    defer gl_restore_state_changes(changes);


    gl_set_viewport_rectangle(0, 0, width, height);
    gl_set_polygon_rasterization_mode(.FILL);
    gl_disable_blending();
    gl_discard_fragments_that_fail_depth_test();
    gl_set_depth_writes(GL_TRUE);

    gl_bind_shader_program(selected_depth_renderer.shader_program_gl_handle);
    set_uniform(*selected_depth_renderer, *selected_depth_renderer.uniform_bindings.world_to_camera, world_to_camera);
    set_uniform(*selected_depth_renderer, *selected_depth_renderer.uniform_bindings.camera_to_clip, camera_to_clip);
    gl_unbind_shader_program();

    /*
    render both depth textures through the same position-only shader. This
    keeps visible selected surfaces bit-stable across every scene renderer;
    the ordinary material shader's matrix evaluation cannot create false
    x-ray segments at grazing angles.
    */
    gl_bind_framebuffer_to_binding_target(.DRAW_FRAMEBUFFER, scene_depth_framebuffer);
    gl_clear_depth_buffer();
    for pickable: pickables {
        if pickable.visible queue_render(*selected_depth_renderer, pickable.mesh);
    }
    render(*selected_depth_renderer, .TRIANGLES);

    gl_bind_framebuffer_to_binding_target(.DRAW_FRAMEBUFFER, selected_depth_framebuffer);
    gl_clear_depth_buffer();
    has_selection := draw_selected_object_depth_for_outline(picker, selected_pick_ids);


    return has_selection;
}

draw_selection_outline :: (
    using picker: *Picker,
    has_selection: bool,
    color: Vector4 = .{1.0, 0.7, 0.0, 1.0},
    thickness_px: u32 = 3,
    occluded_alpha: float32 = 0.32,
    depth_epsilon: float32 = DEFAULT_SELECTION_OUTLINE_DEPTH_EPSILON,
    viewport_origin: Vector2 = .{},
) {
    if !selected_depth_framebuffer_complete || !has_selection return;

    changes:=gl_start_state_recording();
    defer gl_restore_state_changes(changes);


    gl_set_polygon_rasterization_mode(.FILL);
    gl_keep_fragments_that_fail_depth_test();
    gl_enable_blending();
    gl_set_blend_equation_factors(.SRC_ALPHA, .ONE_MINUS_SRC_ALPHA);
    gl_bind_shader_program(outline_renderer.shader_program_gl_handle);

    selected_depth_texture_unit :: 0;
    scene_depth_texture_unit :: 1;
    gl_set_active_texture_unit(selected_depth_texture_unit);
    gl_bind_texture_to_binding_target_of_active_texture_unit(.TEXTURE_2D, selected_depth_texture);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.selected_depth_texture, selected_depth_texture_unit);
    gl_set_active_texture_unit(scene_depth_texture_unit);
    gl_bind_texture_to_binding_target_of_active_texture_unit(.TEXTURE_2D, scene_depth_texture);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.scene_depth_texture, scene_depth_texture_unit);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.rgba_color, color);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.thickness_px, thickness_px);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.occluded_alpha, occluded_alpha);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.depth_epsilon, depth_epsilon);
    set_uniform(*outline_renderer, *outline_renderer.uniform_bindings.viewport_origin, viewport_origin);

    render(*outline_renderer);

}
