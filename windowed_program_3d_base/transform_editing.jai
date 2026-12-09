// Retain the established drag speed and fifteen-degree physical snap step,
// represented in turns alongside camera yaw/pitch.
WINDOWED_PROGRAM_3D_ROTATION_TURNS_PER_PIXEL :float32: cast(float32)0.00159154943;
WINDOWED_PROGRAM_3D_ROTATION_SNAP_TURNS :float32: cast(float32)(1.0/24.0);

Windowed_Program_3D_Transform_Operation_Type :: enum {
    NONE;
    MOVE;
    ROTATE;
    SCALE;
}

Windowed_Program_3D_Transform_Snap_Mode :: enum {
    NONE;
    GRID;
    INCREMENT;
}

windowed_program_3d_snap_value :: (value: float32, increment: float32) -> float32 {
    if increment <= 0 return value;
    return round(value / increment) * increment;
}

Windowed_Program_3D_Transform_Target :: struct {
    pick_id: u32;
    original_transform: Matrix4 = Matrix4_Identity;
    preview_transform: Matrix4 = Matrix4_Identity;
}

Windowed_Program_3D_Transform_Operation :: struct {
    type: Windowed_Program_3D_Transform_Operation_Type;
    targets: [..] Windowed_Program_3D_Transform_Target;
    axis_constraint: s32 = -1; // -1 = free, 0 = X, 1 = Y, 2 = Z
    plane_constraint: s32 = -1; // -1 = free, otherwise the excluded axis
    from_gizmo: bool;
    gizmo_drag_direction: Vector2;
    start_mouse: Vector2;
    previous_mouse: Vector2;
    accumulated_move_delta: Vector3;
    pivot: Vector3;
    orientation_axes: [3] Vector3;
}

Windowed_Program_3D_Editor_Transform_Update :: struct {
    pick_id: u32;
    transform: Matrix4 = Matrix4_Identity;
}

clear_transform_operation :: (
    operation: *Windowed_Program_3D_Transform_Operation,
) {
    operation.type = .NONE;
    operation.axis_constraint = -1;
    operation.plane_constraint = -1;
    operation.from_gizmo = false;
    operation.gizmo_drag_direction = .{};
    operation.start_mouse = .{};
    operation.previous_mouse = .{};
    operation.accumulated_move_delta = .{};
    operation.pivot = .{};
    operation.orientation_axes = windowed_program_3d_identity_transform_axes();
    array_resize(*operation.targets, 0);
}

transform_operation_contains :: (
    operation: *Windowed_Program_3D_Transform_Operation,
    pick_id: u32,
) -> bool {
    for target: operation.targets {
        if target.pick_id == pick_id return true;
    }
    return false;
}

transform_pivot :: (transform: Matrix4) -> Vector3 {
    return .{transform._14, transform._24, transform._34};
}

transform_axis :: (axis_constraint: s32) -> Vector3 {
    if axis_constraint == 0 return .{1, 0, 0};
    if axis_constraint == 1 return .{0, 1, 0};
    if axis_constraint == 2 return .{0, 0, 1};
    return .{};
}

windowed_program_3d_identity_transform_axes :: () -> [3] Vector3 {
    return .[.{1, 0, 0}, .{0, 1, 0}, .{0, 0, 1}];
}

windowed_program_3d_transform_operation_axis :: (
    operation: Windowed_Program_3D_Transform_Operation,
    axis_constraint: s32,
) -> Vector3 {
    if axis_constraint < 0 || axis_constraint > 2 return .{};
    return operation.orientation_axes[axis_constraint];
}

windowed_program_3d_transform_components :: (
    value: Vector3,
    axes: [3] Vector3,
) -> Vector3 {
    return .{
        dot(value, axes[0]),
        dot(value, axes[1]),
        dot(value, axes[2]),
    };
}

windowed_program_3d_transform_from_components :: (
    value: Vector3,
    axes: [3] Vector3,
) -> Vector3 {
    return axes[0] * value.x + axes[1] * value.y + axes[2] * value.z;
}

windowed_program_3d_snap_transform_vector :: (
    value: Vector3,
    axes: [3] Vector3,
    increment: float32,
    axis_constraint: s32,
    plane_constraint: s32,
) -> Vector3 {
    components := windowed_program_3d_transform_components(value, axes);
    for component: 0..2 {
        if axis_constraint >= 0 && component != axis_constraint continue;
        if plane_constraint >= 0 && component == plane_constraint continue;
        components.component[component] = windowed_program_3d_snap_value(
            components.component[component],
            increment,
        );
    }
    return windowed_program_3d_transform_from_components(components, axes);
}

windowed_program_3d_oriented_scale_matrix :: (
    axes: [3] Vector3,
    scale: Vector3,
) -> Matrix4 {
    result := Matrix4_Identity;
    for row: 0..2 {
        for column: 0..2 {
            result.coef[row][column] =
                axes[0].component[row] * scale.x * axes[0].component[column] +
                axes[1].component[row] * scale.y * axes[1].component[column] +
                axes[2].component[row] * scale.z * axes[2].component[column];
        }
    }
    return result;
}

ray_from_screen :: (
    mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
    world_to_camera: Matrix4,
    camera_to_clip: Matrix4,
) -> (origin: Vector3, direction: Vector3, ok: bool) {
    if viewport_width <= 0 || viewport_height <= 0 return .{}, .{}, false;

    projection_ok, clip_to_camera := inverse(camera_to_clip);
    view_ok, camera_to_world := inverse(world_to_camera);
    if !projection_ok || !view_ok return .{}, .{}, false;

    ndc_x := cast(float) mouse.x / cast(float) viewport_width * 2.0 - 1.0;
    ndc_y := cast(float) mouse.y / cast(float) viewport_height * 2.0 - 1.0;
    camera_near := clip_to_camera * Vector4.{ndc_x, ndc_y, -1, 1};
    camera_far := clip_to_camera * Vector4.{ndc_x, ndc_y, 1, 1};
    if abs(camera_near.w) <= 0.000001 || abs(camera_far.w) <= 0.000001 {
        return .{}, .{}, false;
    }
    camera_near /= camera_near.w;
    camera_far /= camera_far.w;

    world_near_4 := camera_to_world * camera_near;
    world_far_4 := camera_to_world * camera_far;
    world_near := Vector3.{world_near_4.x, world_near_4.y, world_near_4.z};
    world_far := Vector3.{world_far_4.x, world_far_4.y, world_far_4.z};
    ray := world_far - world_near;
    if length_squared(ray) <= 0.000001 return .{}, .{}, false;
    return world_near, normalize(ray), true;
}

ray_plane_intersection :: (
    ray_origin: Vector3,
    ray_direction: Vector3,
    plane_point: Vector3,
    plane_normal: Vector3,
) -> (point: Vector3, ok: bool) {
    denominator := dot(plane_normal, ray_direction);
    if abs(denominator) <= 0.00001 return .{}, false;
    distance := dot(plane_point - ray_origin, plane_normal) / denominator;
    return ray_origin + ray_direction * distance, true;
}

incremental_relative_mouse_move_step :: (
    start_mouse: Vector2,
    previous_mouse: *Vector2,
    mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
    world_to_camera: Matrix4,
    camera_to_clip: Matrix4,
    plane_point: Vector3,
    plane_normal: Vector3,
) -> (step: Vector3, ok: bool) {
    // Relative gizmo input is intentionally unbounded. Feeding that virtual
    // position directly through a perspective projection makes equal mouse
    // deltas less effective as the virtual cursor travels far off-screen.
    // Evaluate every frame's delta around the original screen point instead,
    // then accumulate the resulting world-space steps in the caller.
    mouse_step := mouse - previous_mouse.*;
    if length_squared(mouse_step) <= 0.000001 return .{}, true;
    sample_mouse := start_mouse + mouse_step;
    start_origin, start_direction, start_ok := ray_from_screen(
        start_mouse,
        viewport_width,
        viewport_height,
        world_to_camera,
        camera_to_clip,
    );
    sample_origin, sample_direction, sample_ok := ray_from_screen(
        sample_mouse,
        viewport_width,
        viewport_height,
        world_to_camera,
        camera_to_clip,
    );
    if !start_ok || !sample_ok return .{}, false;
    start_hit, start_hit_ok := ray_plane_intersection(
        start_origin,
        start_direction,
        plane_point,
        plane_normal,
    );
    sample_hit, sample_hit_ok := ray_plane_intersection(
        sample_origin,
        sample_direction,
        plane_point,
        plane_normal,
    );
    if !start_hit_ok || !sample_hit_ok return .{}, false;
    previous_mouse.* = mouse;
    return sample_hit - start_hit, true;
}

publish_editor_transform :: (
    using base3d: *Windowed_Program_3D_Base,
    pick_id: u32,
    transform: Matrix4,
) {
    if !set_pickable_transform(*picker, pick_id, transform) return;

    for *update: editor_transform_updates {
        if update.pick_id != pick_id continue;
        update.transform = transform;
        editor_transform_pick_id = pick_id;
        editor_transform_matrix = transform;
        editor_transform_changed = true;
        return;
    }

    array_add(*editor_transform_updates, .{
        pick_id = pick_id,
        transform = transform,
    });
    editor_transform_pick_id = pick_id;
    editor_transform_matrix = transform;
    editor_transform_changed = true;
}

begin_transform_operation :: (
    using base3d: *Windowed_Program_3D_Base,
    operation_type: Windowed_Program_3D_Transform_Operation_Type,
    mouse: Vector2,
) -> bool {
    if operation_type == .NONE || selected_pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return false;
    array_resize(*transform_operation.targets, 0);

    pivot_sum: Vector3;
    for pick_id: selected_pick_ids {
        if !pickable_is_transformable(*picker, pick_id) continue;
        transform, found := get_pickable_transform(*picker, pick_id);
        if !found continue;

        array_add(*transform_operation.targets, .{
            pick_id = pick_id,
            original_transform = transform,
            preview_transform = transform,
        });
        pivot_sum += transform_pivot(transform);
    }
    if transform_operation.targets.count == 0 return false;

    transform_operation.type = operation_type;
    transform_operation.axis_constraint = -1;
    transform_operation.plane_constraint = -1;
    transform_operation.from_gizmo = false;
    transform_operation.gizmo_drag_direction = .{};
    transform_operation.start_mouse = mouse;
    transform_operation.previous_mouse = mouse;
    transform_operation.accumulated_move_delta = .{};
    transform_operation.pivot = pivot_sum / cast(float32) transform_operation.targets.count;
    transform_operation.orientation_axes = windowed_program_3d_identity_transform_axes();
    selection_cycle_valid = false;
    return true;
}

cancel_transform_operation :: (using base3d: *Windowed_Program_3D_Base) {
    if transform_operation.type == .NONE return;
    for target: transform_operation.targets {
        publish_editor_transform(
            base3d,
            target.pick_id,
            target.original_transform,
        );
    }
    clear_transform_operation(*transform_operation);
}

confirm_transform_operation :: (using base3d: *Windowed_Program_3D_Base) {
    if transform_operation.type == .NONE return;
    clear_transform_operation(*transform_operation);
}

update_transform_operation :: (
    using base3d: *Windowed_Program_3D_Base,
    mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
) {
    operation := transform_operation;
    if operation.type == .NONE return;
    for target: operation.targets {
        if !selection_contains(base3d, target.pick_id) {
            cancel_transform_operation(base3d);
            return;
        }
    }

    edit_transform := Matrix4_Identity;
    if operation.type == .MOVE {
        camera_forward := normalize(get_forward(*camera));
        plane_normal := camera_forward;
        axis := windowed_program_3d_transform_operation_axis(operation, operation.axis_constraint);
        if operation.plane_constraint >= 0 {
            plane_normal = windowed_program_3d_transform_operation_axis(
                operation,
                operation.plane_constraint,
            );
        } else if operation.axis_constraint >= 0 {
            // Use the camera-facing plane that contains the constrained axis.
            // This remains stable for oblique views and avoids pixel-scale magic.
            plane_normal = camera_forward - axis * dot(camera_forward, axis);
            if length_squared(plane_normal) <= 0.00001 {
                camera_up := normalize(get_up(*camera));
                plane_normal = camera_up - axis * dot(camera_up, axis);
            }
            if length_squared(plane_normal) <= 0.00001 {
                camera_right := normalize(get_right(*camera));
                plane_normal = camera_right - axis * dot(camera_right, axis);
            }
            if length_squared(plane_normal) <= 0.00001 return;
            plane_normal = normalize(plane_normal);
        }

        delta: Vector3;
        if operation.from_gizmo {
            step, step_ok := incremental_relative_mouse_move_step(
                operation.start_mouse,
                *operation.previous_mouse,
                mouse,
                viewport_width,
                viewport_height,
                world_to_camera,
                camera_to_clip,
                operation.pivot,
                plane_normal,
            );
            if !step_ok return;
            if operation.axis_constraint >= 0 step = axis * dot(step, axis);
            if operation.plane_constraint >= 0 {
                excluded_axis := windowed_program_3d_transform_operation_axis(
                    operation,
                    operation.plane_constraint,
                );
                step -= excluded_axis * dot(step, excluded_axis);
            }
            operation.accumulated_move_delta += step;
            delta = operation.accumulated_move_delta;
        } else {
            start_origin, start_direction, start_ray_ok := ray_from_screen(
                operation.start_mouse,
                viewport_width,
                viewport_height,
                world_to_camera,
                camera_to_clip,
            );
            current_origin, current_direction, current_ray_ok := ray_from_screen(
                mouse,
                viewport_width,
                viewport_height,
                world_to_camera,
                camera_to_clip,
            );
            if !start_ray_ok || !current_ray_ok return;
            start_hit, start_hit_ok := ray_plane_intersection(
                start_origin,
                start_direction,
                operation.pivot,
                plane_normal,
            );
            current_hit, current_hit_ok := ray_plane_intersection(
                current_origin,
                current_direction,
                operation.pivot,
                plane_normal,
            );
            if !start_hit_ok || !current_hit_ok return;
            delta = current_hit - start_hit;
            if operation.axis_constraint >= 0 delta = axis * dot(delta, axis);
            if operation.plane_constraint >= 0 {
                excluded_axis := windowed_program_3d_transform_operation_axis(
                    operation,
                    operation.plane_constraint,
                );
                delta -= excluded_axis * dot(delta, excluded_axis);
            }
        }
        if transform_snap_mode == .INCREMENT {
            delta = windowed_program_3d_snap_transform_vector(
                delta,
                operation.orientation_axes,
                transform_snap_increment,
                operation.axis_constraint,
                operation.plane_constraint,
            );
        } else if transform_snap_mode == .GRID {
            target_pivot := operation.pivot + delta;
            snapped_pivot := windowed_program_3d_snap_transform_vector(
                target_pivot,
                operation.orientation_axes,
                transform_snap_grid_size,
                operation.axis_constraint,
                operation.plane_constraint,
            );
            delta = snapped_pivot - operation.pivot;
        }
        edit_transform = make_translation_matrix4(delta);
    } else if operation.type == .ROTATE {
        axis := ifx operation.axis_constraint >= 0
            then windowed_program_3d_transform_operation_axis(operation, operation.axis_constraint)
            else ifx operation.plane_constraint>=0 then windowed_program_3d_transform_operation_axis(operation,operation.plane_constraint)
            else normalize(get_forward(*camera));
        angle: float32;
        if operation.from_gizmo {
            start_origin, start_direction, start_ray_ok := ray_from_screen(
                operation.start_mouse,
                viewport_width,
                viewport_height,
                world_to_camera,
                camera_to_clip,
            );
            current_origin, current_direction, current_ray_ok := ray_from_screen(
                mouse,
                viewport_width,
                viewport_height,
                world_to_camera,
                camera_to_clip,
            );
            if !start_ray_ok || !current_ray_ok return;
            start_hit, start_hit_ok := ray_plane_intersection(
                start_origin,
                start_direction,
                operation.pivot,
                axis,
            );
            current_hit, current_hit_ok := ray_plane_intersection(
                current_origin,
                current_direction,
                operation.pivot,
                axis,
            );
            if !start_hit_ok || !current_hit_ok return;
            start_offset := start_hit - operation.pivot;
            current_offset := current_hit - operation.pivot;
            if length_squared(start_offset) <= 0.000001 ||
               length_squared(current_offset) <= 0.000001 return;
            start_offset = normalize(start_offset);
            current_offset = normalize(current_offset);
            angle = signed_angle_from_x_axis_turns(Vector2.{
                dot(start_offset, current_offset),
                dot(axis, cross(start_offset, current_offset)),
            });
        } else {
            mouse_delta := mouse - operation.start_mouse;
            angle = (mouse_delta.x + mouse_delta.y * 0.35) * WINDOWED_PROGRAM_3D_ROTATION_TURNS_PER_PIXEL;
        }
        if transform_snap_mode != .NONE {
            angle = windowed_program_3d_snap_value(angle, cast(float32)WINDOWED_PROGRAM_3D_ROTATION_SNAP_TURNS);
        }
        rotation: Quaternion;
        set_from_axis_and_turns(*rotation, axis, angle);
        pivot_to_origin := make_translation_matrix4(-operation.pivot);
        origin_to_pivot := make_translation_matrix4(operation.pivot);
        edit_transform = origin_to_pivot
            * rotation_matrix(Matrix4, rotation)
            * pivot_to_origin;
    } else if operation.type == .SCALE {
        mouse_delta := mouse - operation.start_mouse;
        scale_factor := max(0.01, 1.0 + (mouse_delta.x + mouse_delta.y * 0.35) * 0.005);
        if operation.from_gizmo && length_squared(operation.gizmo_drag_direction) > 0.000001 {
            drag_direction := normalize(operation.gizmo_drag_direction);
            scale_factor = max(0.01, 1.0 + dot(mouse_delta, drag_direction) / 76.0);
        }
        if transform_snap_mode != .NONE {
            scale_factor = max(
                0.01,
                1.0 + windowed_program_3d_snap_value(
                    scale_factor - 1.0,
                    transform_snap_increment,
                ),
            );
        }
        scale := Vector3.{scale_factor, scale_factor, scale_factor};
        if operation.axis_constraint >= 0 {
            scale = .{1, 1, 1};
            scale.component[operation.axis_constraint] = scale_factor;
        } else if operation.plane_constraint >= 0 {
            scale = .{1, 1, 1};
            for component: 0..2 {
                if component != operation.plane_constraint {
                    scale.component[component] = scale_factor;
                }
            }
        }
        pivot_to_origin := make_translation_matrix4(-operation.pivot);
        origin_to_pivot := make_translation_matrix4(operation.pivot);
        edit_transform = origin_to_pivot
            * windowed_program_3d_oriented_scale_matrix(operation.orientation_axes, scale)
            * pivot_to_origin;
    }

    for *target: operation.targets {
        result := edit_transform * target.original_transform;
        target.preview_transform = result;
        publish_editor_transform(base3d, target.pick_id, result);
    }
}

render_transform_operation_status :: (
    using base3d: *Windowed_Program_3D_Base,
    viewport_left: float32 = 0,
    viewport_bottom: float32 = -1,
) {
    if transform_operation.type == .NONE || ui_ctx == null return;

    operation_name := ifx transform_operation.type == .MOVE then "MOVE"
        else ifx transform_operation.type == .ROTATE then "ROTATE"
        else "SCALE";
    axis_name := ifx transform_operation.axis_constraint == 0 then "X"
        else ifx transform_operation.axis_constraint == 1 then "Y"
        else ifx transform_operation.axis_constraint == 2 then "Z"
        else ifx transform_operation.plane_constraint==0 then "YZ"
        else ifx transform_operation.plane_constraint==1 then "XZ"
        else ifx transform_operation.plane_constraint==2 then "XY"
        else "FREE";
    status := tprint(
        "% [%] on % object(s)  |  X/Y/Z constrain  |  Left click confirm  |  Right click or Esc cancel",
        operation_name,
        axis_name,
        transform_operation.targets.count,
    );
    bottom_edge := ifx viewport_bottom >= 0 then viewport_bottom else ui_ctx.window_h;
    ui_cmd_rect(.{viewport_left + 12, bottom_edge - 39, 660, 28}, .{0.035, 0.045, 0.065, 0.86});
    ui_cmd_text(status, viewport_left + 20, bottom_edge - 20, 13, .{0.92, 0.94, 0.98, 1});
}
