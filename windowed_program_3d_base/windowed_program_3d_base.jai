#scope_file
Window_Creation :: #import "Window_Creation";
Input :: #import "Input";
#scope_export

// note that orbit is both a camera and movement mode
// so we just leave it as its own thing.

Camera_Mode :: enum {
    FIRST_PERSON;
    THIRD_PERSON;
    // Each axis names the side from which the camera looks at the scene.
    Z_ORTHOGRAPHIC;
    Y_ORTHOGRAPHIC;
    X_ORTHOGRAPHIC;
    MINUS_Z_ORTHOGRAPHIC;
    MINUS_Y_ORTHOGRAPHIC;
    MINUS_X_ORTHOGRAPHIC;
}

Movement_Mode :: enum {
    GOD;
    MANUAL;
    FPS;
}

Orientation :: struct {
    forward: Vector3;
    right: Vector3;
    up: Vector3;
}

STANDARD_ORIENTATION :: #run Orientation.{WORLD_FORWARD, WORLD_RIGHT, WORLD_UP};
GL_ORIENTATION :: Orientation.{Z3, X3, Y3};
NEGATIVE_Z_GL_ORIENTATION :: #run Orientation.{-Z3, X3, Y3};

Windowed_Program_3D_Base :: struct {
    using #as wp: Windowed_Menu_Program;
    // Application modal tools get first refusal before camera/menu shortcuts.
    editor_key_handler: (event:Input.Event,user_data:*void)->bool;
    editor_key_user_data:*void;
    editor_consumed_wheel:bool;

    orientation := STANDARD_ORIENTATION;

    camera: Camera;
    camera_mode := Camera_Mode.FIRST_PERSON;
    camera_look_active := true;

    // camera orbit overrides the regular camera and movement modes.
    camera_orbit_enabled: bool;

    camera_look_pointer_recenter_pending: bool;
    camera_look_was_captured: bool;
    camera_velocity: Vector3;
    free_flight_speed_scale: float32 = 1;
    movement_mode: Movement_Mode;
    camera_path: Windowed_Program_3D_Camera_Path;
    camera_path_editor_enabled := true;

    /*
    desktop tools can retain the shared editor/navigation behavior without
    exposing the game-oriented Escape menu, and can limit mouse interaction
    to the scene viewport when inspectors surround it.
    */
    escape_opens_menu := true;
    editor_input_enabled := true;
    editor_object_selection_enabled := true;
    editor_object_transform_enabled := true;
    external_editor_operation_active: bool;
    editor_input_region_enabled: bool;
    editor_input_region_min: Vector2;
    editor_input_region_max: Vector2;

    picker: Picker;
    selected_pick_ids: [..] u32;
    /*
    the active object is the most recently selected member of
    selected_pick_ids. Keep this scalar for existing callers that need one
    primary renderable.
    */
    selected_pick_id: u32;
    selection_changed: bool;
    selection_outline_enabled := true;
    selection_outline_color: Vector4 = .{1.0, 0.7, 0.0, 1.0};
    selection_outline_thickness_px: u32 = 3;
    selection_outline_occluded_alpha: float32 = 0.32;
    selection_outline_depth_epsilon: float32 = DEFAULT_SELECTION_OUTLINE_DEPTH_EPSILON;
    selection_cycle_last_mouse: Vector2;
    selection_cycle_mouse_threshold_px: float32 = 3.0;
    selection_cycle_valid: bool;
    selection_drag_active: bool;
    selection_rectangle_active: bool;
    selection_drag_start_mouse: Vector2;
    selection_drag_current_mouse: Vector2;
    selection_drag_threshold_px: float32 = 4.0;
    selection_rectangle_fill_color: Vector4 = .{0.20, 0.52, 1.0, 0.12};
    selection_rectangle_border_color: Vector4 = .{0.38, 0.68, 1.0, 0.95};
    grid: Camera_Infinite_Grid;
    axis_alignment_threshold: float32 = 0.999;
    orthographic_view_height: float32 = 10.0;
    orthographic_projection_active: bool;
    orthographic_pan_active: bool;
    orthographic_pan_last_mouse: Vector2;
    show_view_axis_gizmo := true;
    camera_mode_shortcuts_enabled := true;
    camera_look_shortcut_enabled := true;
    
    // used for orbitting, plane views and panning.
    camera_focus: Vector3;

    saved_free_view_valid: bool;
    saved_free_view: Saved_Camera_View;

    transform_operation: Windowed_Program_3D_Transform_Operation;
    transform_snap_mode: Windowed_Program_3D_Transform_Snap_Mode;
    transform_snap_grid_size: float32 = 1.0;
    transform_snap_increment: float32 = 0.25;
    editor_transform_changed: bool;
    editor_transform_pick_id: u32;
    editor_transform_matrix: Matrix4 = Matrix4_Identity;
    editor_transform_updates: [..] Windowed_Program_3D_Editor_Transform_Update;

    mouse_motion: Relative_Mouse_Motion;

    /*
    Applications can request the same unbounded relative mouse input used by
    camera look without turning camera look on. This is useful for editor
    drags whose cursor should remain hidden while the application consumes
    motion deltas itself.
    */
    relative_mouse_capture_active: bool;
    relative_mouse_delta_x, relative_mouse_delta_y: int;

    // updated by per_frame_update. Applications upload these to their own shaders.
    world_to_camera: Matrix4 = Matrix4_Identity;
    camera_to_clip: Matrix4 = Matrix4_Identity;
}

init :: (using wp3b: *Windowed_Program_3D_Base) {
    init(*wp);
    wp.show_open_model_menu = false;
    wp.show_scene_graphics_settings = false;
    wp.show_3d_graphics_settings = true;
    init(*section_timer);
    init(*grid);
    if !init(*picker, cast(u32) window_width, cast(u32) window_height) {
        log_error("Windowed Program 3D selection outline is unavailable");
    }

    try_enable_raw_mouse_input();

    performance_graph.graph_min_ms = min_frame_time * 1000 - 1;
    performance_graph.graph_max_ms = min_frame_time * 1000 + 5;

    /*
    enumerate fullscreen display modes before loading settings. Windowed
    dimensions continue to follow ordinary user-driven window resizing.
    */
    enumerate_fullscreen_resolutions(*wp);

    // menu_fullscreen_checkbox = fullscreen;
    // menu_vsync_checkbox = vsync;

    conf_sens, ok_s := get_float(*configuration, "input", "sensitivity");
    if ok_s camera.sensitivity = conf_sens;

    load_menu_settings(*wp);
}

deinit :: (using wp3b: *Windowed_Program_3D_Base) {
    array_free(camera_path.keyframes);
    array_free(transform_operation.targets);
    array_free(editor_transform_updates);
    array_free(selected_pick_ids);
    deinit(*picker);
    deinit(*grid);
    deinit(*wp);
}

selection_contains :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
) -> bool {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return false;
    for selected_id: selected_pick_ids {
        if selected_id == pick_id return true;
    }
    return false;
}

clear_selection :: (using wp3b: *Windowed_Program_3D_Base) {
    if selected_pick_ids.count == 0 &&
       selected_pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return;

    array_resize(*selected_pick_ids, 0);
    selected_pick_id = WINDOWED_PROGRAM_3D_NO_PICK_ID;
    selection_changed = true;
}

replace_selection :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
) {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID {
        clear_selection(wp3b);
        return;
    }
    if selected_pick_ids.count == 1 && selected_pick_ids[0] == pick_id &&
       selected_pick_id == pick_id return;

    array_resize(*selected_pick_ids, 0);
    array_add(*selected_pick_ids, pick_id);
    selected_pick_id = pick_id;
    selection_changed = true;
}

add_to_selection :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
) {
    if pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID return;
    already_selected := selection_contains(wp3b, pick_id);
    active_changed := selected_pick_id != pick_id;
    if !already_selected array_add(*selected_pick_ids, pick_id);
    selected_pick_id = pick_id;
    if !already_selected || active_changed selection_changed = true;
}

remove_from_selection :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
) {
    for selected_id, selected_index: selected_pick_ids {
        if selected_id != pick_id continue;
        array_ordered_remove_by_index(*selected_pick_ids, selected_index);
        if selected_pick_id == pick_id {
            selected_pick_id = ifx selected_pick_ids.count > 0
                then selected_pick_ids[selected_pick_ids.count - 1]
                else WINDOWED_PROGRAM_3D_NO_PICK_ID;
        }
        selection_changed = true;
        return;
    }
}

set_object_interaction_perms :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
    interaction_perms: Object_Interaction_Perms,
) -> bool {
    _, found := get_pickable_interaction_perms(*picker, pick_id);
    if !found return false;

    selectable := has_any_flags(.SELECTABLE, interaction_perms);
    transformable := has_any_flags(.TRANSFORMABLE, interaction_perms);
    loses_active_interaction := !selectable || !transformable;
    if loses_active_interaction &&
       transform_operation_contains(*transform_operation, pick_id) {
        cancel_transform_operation(wp3b);
    }

    if !set_pickable_interaction_perms(*picker, pick_id, interaction_perms) {
        return false;
    }

    if !selectable && selection_contains(wp3b, pick_id) {
        remove_from_selection(wp3b, pick_id);
        selection_cycle_valid = false;
    }
    return true;
}

get_object_interaction_perms :: (
    using wp3b: *Windowed_Program_3D_Base,
    pick_id: u32,
) -> (interaction_perms: Object_Interaction_Perms, found: bool) {
    interaction_perms, found := get_pickable_interaction_perms(*picker, pick_id);
    return interaction_perms, found;
}

get_dominant_axis :: (
    using wp3b: *Windowed_Program_3D_Base,
) -> (plane: Grid_Plane, alignment: float32) {
    forward := normalize(get_forward(*camera));
    absolute_forward := Vector3.{abs(forward.x), abs(forward.y), abs(forward.z)};

    if absolute_forward.x >= absolute_forward.y && absolute_forward.x >= absolute_forward.z {
        return .YZ, absolute_forward.x;
    }
    if absolute_forward.y >= absolute_forward.z return .XZ, absolute_forward.y;
    return .XY, absolute_forward.z;
}

set_camera_look_active :: (
    using wp3b: *Windowed_Program_3D_Base,
    enabled: bool,
) {
    if camera_look_active == enabled return;

    camera_look_active = enabled;
    camera_look_pointer_recenter_pending = enabled;
    camera_velocity = .{};
    selection_cycle_valid = false;
    selection_drag_active = false;
    selection_rectangle_active = false;
    if enabled {
        restore_free_view(wp3b, restore_view = !camera_orbit_enabled);
        if !camera_orbit_enabled set_orthographic(wp3b, false);
    }
}

update_orbit_position :: (using wp3b: *Windowed_Program_3D_Base) {
    restore_free_view(wp3b, restore_view = false);
    distance := max(length(camera.position + camera.offset - camera_focus), 0.05);
    camera.position = camera_focus - get_forward(*camera) * distance - camera.offset;
}

editor_input_contains :: (
    using wp3b: *Windowed_Program_3D_Base,
    mouse: Vector2,
) -> bool {
    if !editor_input_enabled return false;
    if !editor_input_region_enabled return true;
    return mouse.x >= editor_input_region_min.x
        && mouse.y >= editor_input_region_min.y
        && mouse.x < editor_input_region_max.x
        && mouse.y < editor_input_region_max.y;
}

pointer_in_editor_input :: (
    using wp3b: *Windowed_Program_3D_Base,
) -> bool {
    mouse_x, mouse_y, available :=
        Window_Creation.get_mouse_pointer_position(window, right_handed_mouse_position);
    if !available return false;
    return editor_input_contains(
        wp3b,
        .{cast(float32) mouse_x, cast(float32) mouse_y},
    );
}

get_editor_viewport :: (
    using wp3b: *Windowed_Program_3D_Base,
    full_width: s32,
    full_height: s32,
) -> (origin: Vector2, width: s32, height: s32) {
    if !editor_input_region_enabled {
        return .{}, max(full_width, 1), max(full_height, 1);
    }

    left := clamp(editor_input_region_min.x, 0.0, cast(float32) full_width);
    bottom := clamp(editor_input_region_min.y, 0.0, cast(float32) full_height);
    right := clamp(editor_input_region_max.x, left, cast(float32) full_width);
    top := clamp(editor_input_region_max.y, bottom, cast(float32) full_height);
    return .{left, bottom}, max(cast(s32) (right - left), 1), max(cast(s32) (top - bottom), 1);
}

update_orthographic_pan :: (
    using wp3b: *Windowed_Program_3D_Base,
    viewport_width: s32,
    viewport_height: s32,
) {
    can_pan := orthographic_projection_active
        && !camera_look_active
        && current_menu == .NONE
        && transform_operation.type == .NONE
        && !external_editor_operation_active
        && !camera_path.playing;
    if !can_pan || !middle_mouse_pressed() {
        orthographic_pan_active = false;
        return;
    }

    mouse_x, mouse_y, mouse_available :=
        Window_Creation.get_mouse_pointer_position(window, true);
    if !mouse_available {
        orthographic_pan_active = false;
        return;
    }

    mouse := Vector2.{cast(float32) mouse_x, cast(float32) mouse_y};
    if !orthographic_pan_active &&
       !editor_input_contains(wp3b, mouse) return;
    if !orthographic_pan_active {
        orthographic_pan_active = true;
        orthographic_pan_last_mouse = mouse;
        return;
    }

    mouse_delta := mouse - orthographic_pan_last_mouse;
    orthographic_pan_last_mouse = mouse;
    pan_orthographic(wp3b, mouse_delta, viewport_height);
}

get_grid_plane :: (using wp3b: *Windowed_Program_3D_Base) -> Grid_Plane {
    if is_plane_camera_mode(camera_mode) return get_camera_plane(camera_mode);
    if !orthographic_projection_active return .XY;

    plane, alignment := get_dominant_axis(wp3b);
    if alignment >= axis_alignment_threshold return plane;
    return .XY;
}

select_at_mouse :: (
    using wp3b: *Windowed_Program_3D_Base,
    mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
    additive: bool,
) {
    ray_origin, ray_direction, ray_ok := ray_from_screen(
        mouse,
        viewport_width,
        viewport_height,
        world_to_camera,
        camera_to_clip,
    );

    hits: [..] Pick_Hit;
    defer array_free(hits);
    if ray_ok pick_all(*picker, ray_origin, ray_direction, *hits);

    click_delta := mouse - selection_cycle_last_mouse;
    same_click_position := selection_cycle_valid
        && length_squared(click_delta)
            <= selection_cycle_mouse_threshold_px * selection_cycle_mouse_threshold_px;

    pick_id: u32 = WINDOWED_PROGRAM_3D_NO_PICK_ID;
    if hits.count > 0 {
        pick_id = hits[0].pick_id;
        if same_click_position && selected_pick_id != WINDOWED_PROGRAM_3D_NO_PICK_ID {
            for hit, hit_index: hits {
                if hit.pick_id != selected_pick_id continue;
                next_index := (hit_index + 1) % hits.count;
                pick_id = hits[next_index].pick_id;
                break;
            }
        }
    }

    if additive {
        add_to_selection(wp3b, pick_id);
    } else {
        replace_selection(wp3b, pick_id);
    }
    selection_cycle_last_mouse = mouse;
    selection_cycle_valid = true;
}

add_rectangle_selection :: (
    using wp3b: *Windowed_Program_3D_Base,
    viewport_width: s32,
    viewport_height: s32,
) {
    _, _, full_width, full_height :=
        Window_Creation.get_dimensions(window, right_handed_mouse_position);
    viewport_origin, _, _ := get_editor_viewport(wp3b, full_width, full_height);
    rectangle_pick_ids: [..] u32;
    defer array_free(rectangle_pick_ids);
    pick_in_screen_rectangle(
        *picker,
        selection_drag_start_mouse - viewport_origin,
        selection_drag_current_mouse - viewport_origin,
        viewport_width,
        viewport_height,
        world_to_camera,
        camera_to_clip,
        *rectangle_pick_ids,
    );
    for pick_id: rectangle_pick_ids {
        if selection_contains(wp3b, pick_id) continue;
        array_add(*selected_pick_ids, pick_id);
        selection_changed = true;
    }
    /*
    keep an existing active object stable; rectangle traversal order is an
    implementation detail and should not unexpectedly replace it.
    */
    if selected_pick_id == WINDOWED_PROGRAM_3D_NO_PICK_ID &&
       selected_pick_ids.count > 0 {
        selected_pick_id = selected_pick_ids[selected_pick_ids.count - 1];
        selection_changed = true;
    }
    selection_cycle_valid = false;
}

render_selection_rectangle :: (
    using wp3b: *Windowed_Program_3D_Base,
) {
    if !selection_rectangle_active || ui_ctx == null return;

    minimum_x := min(selection_drag_start_mouse.x, selection_drag_current_mouse.x);
    maximum_x := max(selection_drag_start_mouse.x, selection_drag_current_mouse.x);
    minimum_y := min(selection_drag_start_mouse.y, selection_drag_current_mouse.y);
    maximum_y := max(selection_drag_start_mouse.y, selection_drag_current_mouse.y);
    rectangle := UI_Rect.{
        minimum_x,
        ui_ctx.window_h - maximum_y,
        maximum_x - minimum_x,
        maximum_y - minimum_y,
    };
    ui_cmd_rect(rectangle, selection_rectangle_fill_color);
    ui_cmd_rect_outline(rectangle, selection_rectangle_border_color);
}

render_editor_overlays :: (using wp3b: *Windowed_Program_3D_Base) {
    if current_menu != .NONE return;

    viewport_origin, _, _ := get_editor_viewport(
        wp3b,
        cast(s32) ui_ctx.window_w,
        cast(s32) ui_ctx.window_h,
    );
    selection_outline_ready := false;
    if selection_outline_enabled {
        selection_outline_ready = prepare_selection_outline(
            *picker,
            selected_pick_ids,
            world_to_camera,
            camera_to_clip,
        );
    }

    if show_grid {
        render(
            *grid,
            camera_to_clip,
            world_to_camera,
            camera.position,
            get_grid_plane(wp3b),
            place_at_far_depth = is_plane_camera_mode(camera_mode),
        );
    }

    if selection_outline_ready {
        draw_selection_outline(
            *picker,
            selected_pick_ids.count > 0,
            selection_outline_color,
            selection_outline_thickness_px,
            selection_outline_occluded_alpha,
            selection_outline_depth_epsilon,
            viewport_origin,
        );
    }

    viewport_left := ifx editor_input_region_enabled then editor_input_region_min.x else 0;
    viewport_top := ifx editor_input_region_enabled
        then ui_ctx.window_h - editor_input_region_max.y
        else 0;
    viewport_right := ifx editor_input_region_enabled
        then editor_input_region_max.x
        else ui_ctx.window_w;
    viewport_bottom := ifx editor_input_region_enabled
        then ui_ctx.window_h - editor_input_region_min.y
        else ui_ctx.window_h;
    viewport_rect := UI_Rect.{
        viewport_left,
        viewport_top,
        max(viewport_right - viewport_left, 1.0),
        max(viewport_bottom - viewport_top, 1.0),
    };
    ui_cmd_scissor_push(viewport_rect);

    render_camera_path(
        wp3b,
        viewport_rect.x,
        viewport_rect.y,
        viewport_rect.w,
        viewport_rect.h,
    );

    if show_view_axis_gizmo {
        render_view_axis_gizmo(
            world_to_camera,
            camera.position,
            camera.yaw,
            camera.pitch,
            orthographic_projection_active,
            viewport_right,
            viewport_top,
        );
    }

    render_selection_rectangle(wp3b);
    render_transform_operation_status(
        wp3b,
        viewport_rect.x,
        viewport_rect.y + viewport_rect.h,
    );
    ui_cmd_scissor_pop();
}

begin_geometry_render :: (using wp3b: *Windowed_Program_3D_Base) {
    if wireframe enable_wireframe_mode();
}

end_geometry_render :: (using wp3b: *Windowed_Program_3D_Base) {
    if wireframe disable_wireframe_mode();
}

// Shared key dispatch. Hosts may scale translation in first-person free flight.
update_keyboard_camera_movement :: (using wp3b: *Windowed_Program_3D_Base, captured: bool) {
    if !captured || movement_mode == .MANUAL return;
    if movement_mode == .GOD {
        input := God_Mode_Input.{
            fast_move_pressed = key_pressed(xx #char "Q"),
            slow_move_pressed = key_pressed(xx #char "E"),
            forward_pressed = key_pressed(xx #char "W"),
            backward_pressed = key_pressed(xx #char "S"),
            right_pressed = key_pressed(xx #char "D"),
            left_pressed = key_pressed(xx #char "A"),
            up_pressed = key_pressed(xx #char " "),
            down_pressed = key_pressed(Input.Key_Code.SHIFT),
        };
        scale := ifx camera_mode == .FIRST_PERSON && !camera_orbit_enabled && !orthographic_projection_active then free_flight_speed_scale else 1.0;
        camera_velocity = get_new_god_mode_velocity(camera_velocity, get_forward(*camera), input, delta_time,
            up = WORLD_UP, speed_scale = scale);
    }
    translation := camera_velocity * delta_time;
    camera.position += translation;
    if camera_orbit_enabled camera_focus += translation;
}

per_frame_update :: (using wp3b: *Windowed_Program_3D_Base) {
    editor_consumed_wheel=false;
    selection_changed = false;
    editor_transform_changed = false;
    array_resize(*editor_transform_updates, 0);
    if is_plane_camera_mode(camera_mode) {
        set_camera_look_active(wp3b, false);
        align_plane_camera(wp3b);
    }
    mouse_motion = .{};
    relative_mouse_delta_x = 0;
    relative_mouse_delta_y = 0;

    // Collect captured motion before the window update drains the event queue. The input
    // reader also handles centered cursor motion on systems without raw input.
    #if OS == .LINUX {
        if ((camera_look_active && current_menu == .NONE && !is_plane_camera_mode(camera_mode)) ||
            relative_mouse_capture_active) && window_has_focus {
            mouse_motion = read_relative_mouse_motion(window);
        }
    }

    per_frame_update(*wp);

    // Use the reader's raw or fallback delta. With raw input, a quiet frame stays at zero
    // even when recentering produced a cursor event.
    #if OS != .LINUX mouse_motion = read_relative_mouse_motion(window);
    relative_mouse_delta_x = cast(int) mouse_motion.dx;
    relative_mouse_delta_y = cast(int) mouse_motion.dy;

    camera.sensitivity = sensitivity;

    /*
    handle ESC to toggle in-game menu
    handle M to toggle mouse cursor without opening menu
    */
    for it, event_index: Input.events_this_frame {
        shortcut := it;
        shortcut.key_code = number_row_shortcut_key(event_index, #char "1", #char "4");
        if editor_key_handler && editor_key_handler(shortcut,editor_key_user_data) continue;
        if it.type == .KEYBOARD && it.key_pressed {
            if it.key_code == .ESCAPE {
                if camera_path.playing {
                    set_camera_path_playing(wp3b, false);
                } else if external_editor_operation_active {
                    selection_cycle_valid = false;
                } else if transform_operation.type != .NONE {
                    cancel_transform_operation(wp3b);
                } else if current_menu == .CROSSHAIR_EDITOR {
                    current_menu = .USER_SETTINGS;
                } else if escape_opens_menu && !camera_look_active {
                    // if mouse mode is active, pressing ESC should re-lock the camera first
                    set_camera_look_active(wp3b, true);
                } else if escape_opens_menu {
                    toggle_menu(*wp);
                }
            }

            if camera_look_shortcut_enabled && it.key_code == xx #char "M" &&
               current_menu == .NONE &&
               transform_operation.type == .NONE && !external_editor_operation_active {
                set_camera_look_active(wp3b, !camera_look_active);
            }

            if it.key_code == xx #char "O" && current_menu == .NONE &&
               transform_operation.type == .NONE && !external_editor_operation_active {
                set_orthographic(
                    wp3b,
                    !orthographic_projection_active,
                );
            }

            handle_camera_mode_key_event(wp3b,shortcut);

        }
    }

    update_camera_path_editor(wp3b);

    if right_mouse_just_pressed() && current_menu == .NONE {
        if camera_path.playing {
            set_camera_path_playing(wp3b, false);
            set_camera_look_active(wp3b, true);
        } else if external_editor_operation_active {
            selection_cycle_valid = false;
        } else if transform_operation.type != .NONE {
            cancel_transform_operation(wp3b);
        } else if pointer_in_editor_input(wp3b) {
            set_camera_look_active(wp3b, !camera_look_active);
        }
    }

    want_cursor_captured := camera_look_active
                         && current_menu == .NONE
                         && !is_plane_camera_mode(camera_mode)
                         && window_has_focus;
    if want_cursor_captured && !camera_look_was_captured {
        camera_look_pointer_recenter_pending = true;
    }
    camera_look_was_captured = want_cursor_captured;

    if want_cursor_captured {
        hide_cursor(*wp);
        if camera_look_pointer_recenter_pending {
            keep_mouse_in_center_of_screen(*wp);
            Input.mouse_delta_x = 0;
            Input.mouse_delta_y = 0;
            mouse_motion = .{};
            _, _, recenter_width, recenter_height :=
                Window_Creation.get_dimensions(window, right_handed_mouse_position);
            camera.last_mouse_x = recenter_width / 2;
            camera.last_mouse_y = recenter_height / 2;
            camera_look_pointer_recenter_pending = false;
        } else {
            #if OS == .WINDOWS {
                keep_mouse_in_center_of_screen(*wp);
                update_angles_with_deltas(*camera, Input.mouse_delta_x, Input.mouse_delta_y);
            } else #if OS == .LINUX {
                dx := cast(int) mouse_motion.dx;
                dy := cast(int) mouse_motion.dy;
                if !raw_mouse_input_enabled() && mouse_motion.event_count == 0 {
                    x, y, success := Window_Creation.get_mouse_pointer_position(window, right_handed_mouse_position);
                    _, _, w, h := Window_Creation.get_dimensions(window, right_handed_mouse_position);
                    if success {
                        dx = x - w / 2;
                        dy = y - h / 2;
                    }
                }

                update_angles_with_deltas(*camera, dx, dy);
                keep_mouse_in_center_of_screen(*wp);
            } else #if OS == .MACOS {
                /*
                nsevent deltas use the same screen-space y convention as the
                windows input path. They remain available while CoreGraphics
                disassociates the cursor, which provides unlimited mouse look.
                */
                update_angles_with_deltas(*camera, Input.mouse_delta_x, Input.mouse_delta_y);
            } else {
                x, y, success := Window_Creation.get_mouse_pointer_position(window, right_handed_mouse_position);
                if success update_angles(*camera, x, y);
            }
        }
    } else if relative_mouse_capture_active && window_has_focus {
        hide_cursor(*wp);
        #if OS == .LINUX {
            if !raw_mouse_input_enabled() keep_mouse_in_center_of_screen(*wp);
        }
    } else {
        show_cursor(*wp);
    }

    _, _, full_width, full_height :=
        Window_Creation.get_dimensions(window, right_handed_mouse_position);
    viewport_origin, vw, vh := get_editor_viewport(
        wp3b,
        full_width,
        full_height,
    );

    if camera_orbit_enabled && want_cursor_captured update_orbit_position(wp3b);

    update_keyboard_camera_movement(wp3b, want_cursor_captured);

    if (orthographic_projection_active || camera_orbit_enabled) && current_menu == .NONE &&
       !external_editor_operation_active && transform_operation.type==.NONE && !editor_consumed_wheel &&
       pointer_in_editor_input(wp3b) {
        for Input.events_this_frame {
            if it.type != .MOUSE_WHEEL continue;
            factor: float32 = 1;
            if it.wheel_delta > 0 factor = 0.9;
            else if it.wheel_delta < 0 factor = 1.1;
            if orthographic_projection_active {
                mouse_x, mouse_y, available := Window_Creation.get_mouse_pointer_position(window, true);
                if available zoom_orthographic(wp3b, factor,
                    .{cast(float32) mouse_x-viewport_origin.x, cast(float32) mouse_y-viewport_origin.y}, vw, vh);
            } else {
                offset := camera.position + camera.offset - camera_focus;
                distance := length(offset);
                if distance > 0.000001
                    camera.position = camera_focus + offset * (clamp(distance * factor, 0.05, 10000.0) / distance) - camera.offset;
            }
        }
    }

    update_orthographic_pan(wp3b, vw, vh);
    update_listener_orientation(*camera);

    update_camera_matrices(wp3b, vw, vh);

    picker_width := cast(u32) max(vw, 1);
    picker_height := cast(u32) max(vh, 1);
    if picker.width != picker_width || picker.height != picker_height {
        resize(*picker, picker_width, picker_height);
    }

    selection_context_active := editor_input_enabled
        && editor_object_selection_enabled
        && !camera_look_active
        && current_menu == .NONE
        && !camera_path.playing
        && transform_operation.type == .NONE;
    if selection_context_active {
        mouse_x, mouse_y, mouse_position_available := Window_Creation.get_mouse_pointer_position(window, true);
        if mouse_position_available {
            mouse := Vector2.{cast(float32) mouse_x, cast(float32) mouse_y};
            viewport_mouse := mouse - viewport_origin;
            mouse_in_editor := editor_input_contains(wp3b, mouse);
            shift_down := key_pressed(Input.Key_Code.SHIFT);
            left_down := left_mouse_pressed();

            if left_mouse_just_pressed() && mouse_in_editor {
                if shift_down {
                    selection_drag_active = true;
                    selection_rectangle_active = false;
                    selection_drag_start_mouse = mouse;
                    selection_drag_current_mouse = mouse;
                } else {
                    camera_keyframe_index, camera_keyframe_hit :=
                        hit_test_camera_path(wp3b, viewport_mouse, vw, vh);
                    if camera_path_editor_enabled && camera_keyframe_hit {
                        select_camera_keyframe(
                            wp3b,
                            camera_keyframe_index,
                            true,
                        );
                        selection_cycle_valid = false;

                        /*
                        keyframe selection can change both the camera pose and
                        projection after the ordinary matrix update above.
                        */
                        world_to_camera = get_world_to_camera_matrix(*camera);
                        camera_to_clip = get_projection_matrix(
                            *camera,
                            vw,
                            vh,
                        );
                    } else {
                        select_at_mouse(wp3b, viewport_mouse, vw, vh, false);
                    }
                }
            }

            if selection_drag_active {
                selection_drag_current_mouse = mouse;
                drag_delta := selection_drag_current_mouse - selection_drag_start_mouse;
                if left_down {
                    selection_rectangle_active = length_squared(drag_delta)
                        >= selection_drag_threshold_px * selection_drag_threshold_px;
                } else {
                    if selection_rectangle_active {
                        add_rectangle_selection(wp3b, vw, vh);
                    } else {
                        select_at_mouse(wp3b, viewport_mouse, vw, vh, true);
                    }
                    selection_drag_active = false;
                    selection_rectangle_active = false;
                }
            }
        } else if selection_drag_active && !left_mouse_pressed() {
            selection_drag_active = false;
            selection_rectangle_active = false;
        }
    } else {
        selection_drag_active = false;
        selection_rectangle_active = false;
    }

    if editor_object_transform_enabled && !external_editor_operation_active &&
       !camera_look_active && !camera_path.playing &&
        current_menu == .NONE {
        mouse_x, mouse_y, mouse_position_available := Window_Creation.get_mouse_pointer_position(window, true);
        if mouse_position_available {
            mouse := Vector2.{cast(float) mouse_x, cast(float) mouse_y};
            viewport_mouse := mouse - viewport_origin;
            mouse_in_editor := editor_input_contains(wp3b, mouse);

            if transform_operation.type == .NONE && mouse_in_editor &&
               selected_pick_id != WINDOWED_PROGRAM_3D_NO_PICK_ID {
                if key_just_pressed(xx #char "G") {
                    begin_transform_operation(wp3b, .MOVE, viewport_mouse);
                } else if key_just_pressed(xx #char "R") {
                    begin_transform_operation(wp3b, .ROTATE, viewport_mouse);
                } else if key_just_pressed(xx #char "S") {
                    begin_transform_operation(wp3b, .SCALE, viewport_mouse);
                }
            }

            if transform_operation.type != .NONE {
                if key_just_pressed(xx #char "X") {
                    transform_operation.axis_constraint = ifx transform_operation.axis_constraint == 0
                        then cast(s32) -1 else cast(s32) 0;
                }
                if key_just_pressed(xx #char "Y") {
                    transform_operation.axis_constraint = ifx transform_operation.axis_constraint == 1
                        then cast(s32) -1 else cast(s32) 1;
                }
                if key_just_pressed(xx #char "Z") {
                    transform_operation.axis_constraint = ifx transform_operation.axis_constraint == 2
                        then cast(s32) -1 else cast(s32) 2;
                }

                update_transform_operation(wp3b, viewport_mouse, vw, vh);
                if left_mouse_just_pressed() {
                    confirm_transform_operation(wp3b);
                }
            }
        }
    }

}

begin_frame :: (base: *Windowed_Program_3D_Base) {
    mark_frame_start(base);
}

end_frame :: (base: *Windowed_Program_3D_Base) {
    sleep_to_maintain_max_fps(base);
    mark_frame_end(base);
}
