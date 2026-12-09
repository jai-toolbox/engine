#scope_file
Camera_Mode_Input :: #import "Input";
#scope_export

Saved_Camera_View :: struct {
    camera: Camera;
    mode: Camera_Mode;
    focus: Vector3;
    orthographic: bool;
    view_height: float32;
}

is_plane_camera_mode :: (mode: Camera_Mode) -> bool {
    return mode == .X_ORTHOGRAPHIC || mode == .MINUS_X_ORTHOGRAPHIC ||
           mode == .Y_ORTHOGRAPHIC || mode == .MINUS_Y_ORTHOGRAPHIC ||
           mode == .Z_ORTHOGRAPHIC || mode == .MINUS_Z_ORTHOGRAPHIC;
}

get_camera_plane :: (mode: Camera_Mode) -> Grid_Plane {
    assert(is_plane_camera_mode(mode));
    if mode == .X_ORTHOGRAPHIC || mode == .MINUS_X_ORTHOGRAPHIC return .YZ;
    if mode == .Y_ORTHOGRAPHIC || mode == .MINUS_Y_ORTHOGRAPHIC return .XZ;
    return .XY;
}

align_plane_camera :: (using wp3b: *Windowed_Program_3D_Base) {
    assert(is_plane_camera_mode(camera_mode), "Expected an orthographic axis view");
    normal: Vector3;
    if camera_mode == {
        case .X_ORTHOGRAPHIC;       normal = X3;
        case .MINUS_X_ORTHOGRAPHIC; normal = -X3;
        case .Y_ORTHOGRAPHIC;       normal = Y3;
        case .MINUS_Y_ORTHOGRAPHIC; normal = -Y3;
        case .Z_ORTHOGRAPHIC;       normal = Z3;
        case .MINUS_Z_ORTHOGRAPHIC; normal = -Z3;
    }
    look_direction := -normal; // The selected axis points toward the viewer, so the +X view looks along -X.
    eye := camera.position + camera.offset;
    set_camera_look_at(*camera, camera.position, eye + look_direction);
    // At the Z poles yaw chooses screen-up. Keep +Y up in either Z view.
    if camera_mode == .Z_ORTHOGRAPHIC camera.yaw = -ONE_QUARTER_TURN;
    if camera_mode == .MINUS_Z_ORTHOGRAPHIC camera.yaw = ONE_QUARTER_TURN;
    orthographic_projection_active = true;
    camera_velocity = .{};
}

set_camera_mode :: (
    using wp3b: *Windowed_Program_3D_Base,
    mode: Camera_Mode,
    restore_view: bool = true,
) {
    was_plane := is_plane_camera_mode(camera_mode);
    if is_plane_camera_mode(mode) {
        if !was_plane {
            saved_free_view = .{camera, camera_mode, camera_focus,
                orthographic_projection_active, orthographic_view_height};
            saved_free_view_valid = true;
        }
        camera_path.playing = false;
        set_camera_look_active(wp3b, false);
        camera_mode = mode;
        align_plane_camera(wp3b);
    } else {
        if was_plane && restore_view && saved_free_view_valid {
            camera = saved_free_view.camera;
            // Carry plane-view panning into the restored free view.
            camera.position += camera_focus - saved_free_view.focus;
            orthographic_projection_active = saved_free_view.orthographic;
            orthographic_view_height = saved_free_view.view_height;
        }
        camera_mode = mode;
        saved_free_view_valid = false;
    }
    camera_velocity = .{};
    orthographic_pan_active = false;
    selection_cycle_valid = false;
    selection_drag_active = false;
    selection_rectangle_active = false;
}

restore_free_view :: (using wp3b: *Windowed_Program_3D_Base, restore_view: bool = true) {
    if !is_plane_camera_mode(camera_mode) return;
    mode := ifx saved_free_view_valid then saved_free_view.mode else Camera_Mode.FIRST_PERSON;
    set_camera_mode(wp3b, mode, restore_view);
}

set_orthographic :: (using wp3b: *Windowed_Program_3D_Base, enabled: bool) {
    // Perspective rendering leaves a locked plane, retaining its current pose.
    if !enabled restore_free_view(wp3b, restore_view = false);
    orthographic_projection_active = enabled;
    if enabled camera_velocity = .{};
}

// Shared navigation for the locked planes and free orthographic orbit views.
pan_orthographic :: (
    using wp3b: *Windowed_Program_3D_Base,
    pixel_delta: Vector2,
    viewport_height: s32,
) {
    units_per_pixel := orthographic_view_height / cast(float32) max(viewport_height, 1);
    translation := -(get_right(*camera) * pixel_delta.x + get_up(*camera) * pixel_delta.y) * units_per_pixel;
    camera.position += translation;
    camera_focus += translation;
    camera_velocity = .{};
    selection_cycle_valid = false;
}

zoom_orthographic :: (
    using wp3b: *Windowed_Program_3D_Base,
    factor: float32,
    viewport_mouse: Vector2,
    viewport_width: s32,
    viewport_height: s32,
) {
    height := cast(float32) max(viewport_height, 1);
    cursor := viewport_mouse - Vector2.{cast(float32) max(viewport_width, 1) * 0.5, height * 0.5};
    previous_height := orthographic_view_height;
    orthographic_view_height = clamp(previous_height * factor, 0.1, 10000.0);
    // Translate the view so the world position under the cursor stays fixed.
    translation := (get_right(*camera) * cursor.x + get_up(*camera) * cursor.y)
        * ((previous_height - orthographic_view_height) / height);
    camera.position += translation;
    camera_focus += translation;
    camera_velocity = .{};
    selection_cycle_valid = false;
}

update_camera_matrices :: (using wp3b: *Windowed_Program_3D_Base, width: s32, height: s32) {
    world_to_camera = get_world_to_camera_matrix(*camera);
    if orthographic_projection_active {
        half_h := orthographic_view_height * 0.5;
        half_w := half_h * cast(float32) max(width, 1) / cast(float32) max(height, 1);
        camera_to_clip = make_world_orthographic_projection_matrix(-half_w, half_w, -half_h, half_h,
            -1000.0, 1000.0, depth_range = .NEGATIVE_ONE_TO_ONE);
    } else camera_to_clip = get_projection_matrix(*camera, width, height);
}

// Axis names describe the side facing the viewer, not the camera's forward.
// Standard views are from +X/+Y/+Z; opposite views look from the negative side.
set_axis_camera_view :: (base:*Windowed_Program_3D_Base,axis:s32,opposite:bool=false) {
    mode: Camera_Mode;
    if axis == {
        case 0; mode = ifx opposite then .MINUS_X_ORTHOGRAPHIC else .X_ORTHOGRAPHIC;
        case 1; mode = ifx opposite then .MINUS_Y_ORTHOGRAPHIC else .Y_ORTHOGRAPHIC;
        case 2; mode = ifx opposite then .MINUS_Z_ORTHOGRAPHIC else .Z_ORTHOGRAPHIC;
        case; assert(false, "Expected an axis from 0 to 2"); return;
    }
    set_camera_mode(base, mode);
}

// Explicit-direction compatibility helper: positive means looking along +Z.
set_z_axis_camera_view :: (base:*Windowed_Program_3D_Base,positive:bool) {
    set_axis_camera_view(base,2,positive);
}

// Shared by the actual event loop and tests. Read modifiers from the press
// event: Shift may already have been released by the end of the frame.
handle_camera_mode_key_event :: (base:*Windowed_Program_3D_Base,event:Camera_Mode_Input.Event)->bool {
    if event.type!=.KEYBOARD || event.key_pressed==0 || event.repeat ||
       event.ctrl_pressed || event.alt_pressed || event.cmd_meta_pressed return false;
    if !base.camera_mode_shortcuts_enabled || !base.editor_input_enabled || base.camera_look_active ||
       base.current_menu!=.NONE || base.transform_operation.type!=.NONE || base.external_editor_operation_active return false;
    if event.key_code==xx #char "1" {restore_free_view(base);return true;}
    axis:s32=-1;
    if event.key_code==xx #char "2" axis=0;
    else if event.key_code==xx #char "3" axis=1;
    else if event.key_code==xx #char "4" axis=2;
    if axis<0 return false;
    set_axis_camera_view(base,axis,event.shift_pressed);return true;
}
