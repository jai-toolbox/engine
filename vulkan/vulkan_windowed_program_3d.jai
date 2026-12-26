#scope_file
#import "Input";
UI              :: #import "tbx/ui";
#import "Window_Creation";
#import "tbx/camera";
#import "tbx/turns";
#import "tbx/configuration";
#import "File_Utilities";
#scope_export

Vulkan_Windowed_Program_3D_Menu :: enum {
    MAIN;
    OPEN_MODEL;
    GRAPHICS_SETTINGS;
    USER_SETTINGS;
    SOUND_SETTINGS;
    IN_GAME;
    NONE;
}

Vulkan_Windowed_Program_3D_Rendering_Intent :: enum {
    VERTEX_COLOR;
    BLINN_PHONG;
    PBR;
    PBR_LIGHTMAPPED;
}

// An asset adapter supplies the high-level baked-scene data, while the engine
// owns windowing, acquisition, presentation, camera input, and UI.  The
// record callback receives an already-begun command buffer and must leave the
// selected swapchain image in PRESENT_SRC_KHR after copying its tone-mapped
// result.  The engine then draws its UI through a load-preserving overlay
// render pass.
Vulkan_Windowed_Program_3D_PBR_Lightmapped_Frame :: struct {
    renderer: *Renderer;
    frame: Frame;
    world_to_camera: Matrix4;
    camera_to_clip: Matrix4;
    camera_position: Vector3;
    camera_forward: Vector3;
    camera_right: Vector3;
    camera_up: Vector3;
    vertical_field_of_view_radians: float32;
    near_clip: float32;
    aspect_ratio: float32;
}

Vulkan_Windowed_Program_3D_PBR_Lightmapped_Record_Proc :: #type (
    user_data: *void,
    frame: *Vulkan_Windowed_Program_3D_PBR_Lightmapped_Frame
) -> success: bool;
Vulkan_Windowed_Program_3D_PBR_Lightmapped_Resize_Proc :: #type (
    user_data: *void,
    renderer: *Renderer
) -> success: bool;
Vulkan_Windowed_Program_3D_PBR_Lightmapped_Deinit_Proc :: #type (
    user_data: *void,
    renderer: *Renderer
);

Vulkan_Windowed_Program_3D_Crosshair_Type :: enum {
    DOT;
    CROSS;
    X;
    CROSS_MISSING_TOP;
    CROSS_WITH_HOLE;
    X_WITH_HOLE;
    UPWARD_CARET;
    CROSS_MISSING_TOP_BOTTOM_WITH_HOLE;
    RING;
    CUSTOM;
}

Vulkan_Windowed_Program_3D_Crosshair_Settings :: struct {
    enabled: bool = true;
    kind: Vulkan_Windowed_Program_3D_Crosshair_Type = .CROSS_WITH_HOLE;
    color: Vector4 = .{0.95, 0.95, 0.95, 0.9};
    size: float32 = 1.0;
}

Vulkan_Windowed_Program_3D_Fullscreen_Resolution :: struct {
    width:  s32;
    height: s32;
    label:  string;
}

Vulkan_Windowed_Program_3D_Vertex_Color_Geometry :: struct {
    indices:    [..] u32;
    positions:  [..] Vector3;
    rgb_colors: [..] Vector3;
}

// One caller-visible mesh/object index maps to the concrete resource owned by
// each manual Vulkan rendering pipeline. This keeps renderer selection out of
// application code without pretending the pipelines themselves are identical.
Vulkan_Windowed_Program_3D_Colored_Mesh :: struct {
    vertex_color_mesh_index: u32;
    blinn_phong_mesh_index: u32;
    pbr_mesh_index: u32;
}

Vulkan_Windowed_Program_3D_Colored_Object :: struct {
    vertex_color_object_index: u32;
    blinn_phong_object_index: u32;
    pbr_object_index: u32;
}

Vulkan_Windowed_Program_3D_HUD_Text :: struct {
    text: string;
    left_edge_x_pixels: float32;
    baseline_y_pixels: float32;
    font_size_pixels: float32;
    color: Vector4;
}

Vulkan_Looping_Program :: struct {
    end_program: bool;
    max_frames_per_second: u32 = 144;
    minimum_frame_seconds: float64 = 1.0 / 144.0;
    frame_started_at_seconds: float64;
    previous_frame_started_at_seconds: float64;
    delta_time: float = 1.0 / 144.0;
    average_frame_seconds: float = 1.0 / 144.0;
    current_time_sec: float64;
    iteration: u64;
}

init_vulkan_looping_program :: (looping_program: *Vulkan_Looping_Program, max_frames_per_second: u32 = 144) {
    looping_program.max_frames_per_second = max_frames_per_second;
    looping_program.minimum_frame_seconds = 1.0 / cast(float64) max_frames_per_second;
    looping_program.delta_time = cast(float) looping_program.minimum_frame_seconds;
}

set_vulkan_looping_program_max_frames_per_second :: (
    looping_program: *Vulkan_Looping_Program,
    max_frames_per_second: u32
) {
    max_frames_per_second = max(max_frames_per_second, 1);
    looping_program.max_frames_per_second = max_frames_per_second;
    looping_program.minimum_frame_seconds = 1.0 / cast(float64) max_frames_per_second;
}

begin_vulkan_looping_program_frame :: (looping_program: *Vulkan_Looping_Program) {
    frame_start := seconds_since_init();
    looping_program.frame_started_at_seconds = frame_start;
    if looping_program.iteration > 0 {
        looping_program.delta_time = cast(float) (frame_start - looping_program.previous_frame_started_at_seconds);
        looping_program.average_frame_seconds +=
            (looping_program.delta_time - looping_program.average_frame_seconds) * 0.1;
    }
    looping_program.previous_frame_started_at_seconds = frame_start;
}

end_vulkan_looping_program_frame :: (looping_program: *Vulkan_Looping_Program) {
    elapsed_seconds := seconds_since_init() - looping_program.frame_started_at_seconds;
    remaining_seconds := looping_program.minimum_frame_seconds - elapsed_seconds;
    if remaining_seconds > 0 {
        remaining_milliseconds := cast(s32) (remaining_seconds * 1000.0);
        if remaining_milliseconds > 0 sleep_milliseconds(remaining_milliseconds);
    }

    looping_program.current_time_sec += looping_program.delta_time;
    looping_program.iteration += 1;
}

// This is intentionally a separate Vulkan implementation of the windowed 3D
// program. It does not attempt to make the existing OpenGL engine hierarchy
// backend-aware while the Vulkan-facing structure is still taking shape.
Vulkan_Windowed_Program_3D :: struct {
    using #as looping_program: Vulkan_Looping_Program;

    renderer:              Renderer;
    vertex_color_pipeline: Vertex_Color_Pipeline;
    blinn_phong_pipeline:  Blinn_Phong_Pipeline;
    pbr_pipeline:          PBR_Pipeline;
    ui_pipeline:           UI_Renderer.Vulkan_UI_Pipeline;
    ui_context:            UI.UI_Context;
    ui_glyph_masks: *Font.Glyph_Masks;

    pbr_lightmapped_user_data: *void;
    pbr_lightmapped_record_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Record_Proc;
    pbr_lightmapped_resize_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Resize_Proc;
    pbr_lightmapped_deinit_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Deinit_Proc;

    renderer_is_initialized:              bool;
    vertex_color_pipeline_is_initialized: bool;
    blinn_phong_pipeline_is_initialized:  bool;
    pbr_pipeline_is_initialized:          bool;
    ui_pipeline_is_initialized:           bool;
    ui_is_initialized:                    bool;

    window_name:   string;
    window_width:  s32 = 1280;
    window_height: s32 = 720;

    camera: Camera;
    camera_velocity: Vector3;
    camera_look_active: bool = true;
    camera_capture_was_active: bool;
    cursor_is_visible: bool = true;
    camera_vertical_field_of_view_radians: float = 55.0 * PI / 180.0;
    camera_near_clip: float = 0.1;
    camera_far_clip:  float = 100.0;

    current_menu: Vulkan_Windowed_Program_3D_Menu = .MAIN;
    menu_return_to: Vulkan_Windowed_Program_3D_Menu = .MAIN;

    saved_window_info: Saved_Window_Info;
    fullscreen:         bool;
    desired_fullscreen: bool;
    desired_vsync:      bool;
    desired_max_frames_per_second: u32 = 144;
    desired_directional_shadows: bool;
    desired_rendering_intent: Vulkan_Windowed_Program_3D_Rendering_Intent = .VERTEX_COLOR;
    rendering_intent: Vulkan_Windowed_Program_3D_Rendering_Intent = .VERTEX_COLOR;
    rendering_intent_is_locked: bool;
    desired_camera_sensitivity: float32 = 2.1;
    volume_percent: float32 = 50.0;

    fullscreen_resolution_selection: s32;
    available_fullscreen_resolutions: [..] Vulkan_Windowed_Program_3D_Fullscreen_Resolution;
    model_file_select: UI.UI_File_Select_State;
    crosshair: Vulkan_Windowed_Program_3D_Crosshair_Settings;
    menu_status_message: string;

    configuration: Configuration;
    configuration_is_initialized: bool;

    ui_mouse_left_down:  bool;
    ui_mouse_right_down: bool;
    ui_scroll_y:         float32;

    persistent_hud_text: [..] Vulkan_Windowed_Program_3D_HUD_Text;
    colored_meshes: [..] Vulkan_Windowed_Program_3D_Colored_Mesh;
    colored_objects: [..] Vulkan_Windowed_Program_3D_Colored_Object;

    directional_light_direction: Vector3 = .{-0.35, -0.8, -0.45};
    directional_light_color: Vector3 = .{1.0, 0.96, 0.90};
    directional_light_intensity: float32 = 2.5;
}

init :: (
    program: *Vulkan_Windowed_Program_3D,
    window_name: string,
    window_width: s32 = 1280,
    window_height: s32 = 720,
    ui_font_path: string = "data/fonts/inter/Inter-Regular.ttf",
    initialize_ui: bool = true
) -> success: bool {
    program.window_name   = window_name;
    program.window_width  = window_width;
    program.window_height = window_height;
    init_vulkan_looping_program(*program.looping_program);
    program.camera.sensitivity = 2.1;
    program.desired_camera_sensitivity = program.camera.sensitivity;
    initialize_vulkan_windowed_program_3d_fullscreen_resolution_choices(program);

    configuration_path := "data/vulkan_cfg.ini";
    if file_exists(configuration_path) {
        program.configuration.config_path = configuration_path;
        init(*program.configuration);
    } else {
        // Configuration.init logs a missing-file error. An absent first-run
        // settings file is normal, so initialize the empty configuration
        // directly and let the Save button create it.
        program.configuration.config_path = copy_string(configuration_path);
    }
    program.configuration_is_initialized = true;
    load_vulkan_windowed_program_3d_menu_settings(program);
    program.rendering_intent = program.desired_rendering_intent;

    set_vulkan_looping_program_max_frames_per_second(
        *program.looping_program,
        program.desired_max_frames_per_second
    );
    program.camera.sensitivity = program.desired_camera_sensitivity;
    set_vulkan_windowed_program_3d_camera_look_at(
        program,
        .{0.0, 3.8, 10.5},
        .{0.0, 0.0, 0.0}
    );

    program.renderer.vsync_enabled = program.desired_vsync;
    program.renderer.prefer_a2b10g10r10_swapchain =
        program.desired_rendering_intent == .PBR_LIGHTMAPPED;
    if !init(*program.renderer, window_width, window_height, window_name) {
        deinit(program);
        return false;
    }
    program.renderer_is_initialized = true;

    if !init(*program.vertex_color_pipeline, *program.renderer) {
        deinit(program);
        return false;
    }
    program.vertex_color_pipeline_is_initialized = true;

    if !init(*program.blinn_phong_pipeline, *program.renderer) {
        deinit(program);
        return false;
    }
    program.blinn_phong_pipeline_is_initialized = true;

    if !init(*program.pbr_pipeline, *program.renderer) {
        deinit(program);
        return false;
    }
    program.pbr_pipeline_is_initialized = true;

    if initialize_ui {
        if !UI_Renderer.init(*program.ui_pipeline, *program.renderer) {
            deinit(program);
            return false;
        }
        program.ui_pipeline_is_initialized = true;
        program.ui_glyph_masks = Font.create_glyph_masks(ui_font_path, UI_Renderer.callbacks(*program.ui_pipeline.glyph_atlas));
        if !program.ui_glyph_masks {
            log_error("Unable to load UI font '%'.", ui_font_path);
            deinit(program);
            return false;
        }
        UI.ui_init(*program.ui_context);
        Font.attach(*program.ui_context, program.ui_glyph_masks);
        program.ui_is_initialized = true;
    }

    apply_vulkan_windowed_program_3d_fullscreen_setting(program);
    apply_vulkan_windowed_program_3d_fullscreen_resolution_setting(program);
    return true;
}

deinit :: (program: *Vulkan_Windowed_Program_3D) {
    set_vulkan_windowed_program_3d_cursor_visible(program, true);

    UI.ui_file_select_destroy(*program.model_file_select);
    for program.available_fullscreen_resolutions {
        if it.label.count free(it.label);
    }
    array_free(program.available_fullscreen_resolutions);

    for program.persistent_hud_text {
        if it.text.count free(it.text);
    }
    array_free(program.persistent_hud_text);
    array_free(program.colored_objects);
    array_free(program.colored_meshes);

    if program.pbr_lightmapped_deinit_proc != null && program.renderer_is_initialized {
        program.pbr_lightmapped_deinit_proc(
            program.pbr_lightmapped_user_data, *program.renderer);
        program.pbr_lightmapped_user_data = null;
        program.pbr_lightmapped_record_proc = null;
        program.pbr_lightmapped_resize_proc = null;
        program.pbr_lightmapped_deinit_proc = null;
    }

    if program.ui_is_initialized {
        UI.ui_destroy(*program.ui_context);
        Font.deinit(program.ui_glyph_masks);
        program.ui_glyph_masks = null;
        program.ui_is_initialized = false;
    }
    if program.ui_pipeline_is_initialized {
        UI_Renderer.deinit(*program.ui_pipeline);
        program.ui_pipeline_is_initialized = false;
    }
    if program.pbr_pipeline_is_initialized {
        deinit(*program.pbr_pipeline);
        program.pbr_pipeline_is_initialized = false;
    }
    if program.blinn_phong_pipeline_is_initialized {
        deinit(*program.blinn_phong_pipeline);
        program.blinn_phong_pipeline_is_initialized = false;
    }
    if program.vertex_color_pipeline_is_initialized {
        deinit(*program.vertex_color_pipeline);
        program.vertex_color_pipeline_is_initialized = false;
    }
    if program.renderer_is_initialized {
        deinit(*program.renderer);
        program.renderer_is_initialized = false;
    }
    if program.configuration_is_initialized {
        deinit(*program.configuration);
        program.configuration_is_initialized = false;
    }
}

add_vulkan_windowed_program_3d_fullscreen_resolution_choice :: (
    program: *Vulkan_Windowed_Program_3D,
    width: s32,
    height: s32
) -> fullscreen_resolution_index: s32 {
    for program.available_fullscreen_resolutions {
        if it.width == width && it.height == height return cast(s32) it_index;
    }

    fullscreen_resolution_index := cast(s32) program.available_fullscreen_resolutions.count;
    array_add(*program.available_fullscreen_resolutions, .{width, height, sprint("%x%", width, height)});
    return fullscreen_resolution_index;
}

initialize_vulkan_windowed_program_3d_fullscreen_resolution_choices :: (
    program: *Vulkan_Windowed_Program_3D
) {
    program.fullscreen_resolution_selection = add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 1920, 1080);
    add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 1600, 900);
    add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 1280, 720);
    add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 1024, 768);
    add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 800, 600);
    add_vulkan_windowed_program_3d_fullscreen_resolution_choice(program, 640, 480);
}

vulkan_windowed_program_3d_rendering_intent_labels :: () -> labels: [] string {
    return string.["Vertex Color", "Blinn-Phong", "PBR", "PBR Lightmapped"];
}

vulkan_windowed_program_3d_crosshair_type_labels :: () -> labels: [] string {
    return string.[
        "Dot",
        "Cross",
        "X",
        "Cross missing top",
        "Cross with hole",
        "X with hole",
        "Upward caret",
        "Cross missing top/bottom with hole",
        "Ring",
        "Custom OBJ",
    ];
}

load_vulkan_windowed_program_3d_menu_settings :: (
    program: *Vulkan_Windowed_Program_3D
) {
    volume, volume_was_loaded := get_float(*program.configuration, "audio", "volume");
    if volume_was_loaded program.volume_percent = clamp(cast(float32) volume, 0.0, 100.0);

    fullscreen, fullscreen_was_loaded := get_bool(*program.configuration, "graphics", "fullscreen");
    if fullscreen_was_loaded program.desired_fullscreen = fullscreen;

    vsync, vsync_was_loaded := get_bool(*program.configuration, "graphics", "vsync");
    if vsync_was_loaded program.desired_vsync = vsync;

    shadows, shadows_were_loaded := get_bool(*program.configuration, "graphics", "directional_shadows");
    if shadows_were_loaded program.desired_directional_shadows = shadows;

    rendering_intent, rendering_intent_was_loaded := get_int(*program.configuration, "graphics", "render_model");
    if !program.rendering_intent_is_locked &&
       rendering_intent_was_loaded &&
       rendering_intent >= 0 &&
       rendering_intent <= cast(int) Vulkan_Windowed_Program_3D_Rendering_Intent.PBR_LIGHTMAPPED {
        program.desired_rendering_intent = cast(Vulkan_Windowed_Program_3D_Rendering_Intent) rendering_intent;
    }

    max_fps, max_fps_was_loaded := get_int(*program.configuration, "graphics", "max_fps");
    if max_fps_was_loaded && max_fps >= 30 && max_fps <= 512 {
        program.desired_max_frames_per_second = cast(u32) max_fps;
    }

    fullscreen_resolution_width, fullscreen_resolution_width_was_loaded := get_int(
        *program.configuration,
        "graphics",
        "fullscreen_resolution_width"
    );
    fullscreen_resolution_height, fullscreen_resolution_height_was_loaded := get_int(
        *program.configuration,
        "graphics",
        "fullscreen_resolution_height"
    );
    if fullscreen_resolution_width_was_loaded && fullscreen_resolution_height_was_loaded {
        program.fullscreen_resolution_selection = add_vulkan_windowed_program_3d_fullscreen_resolution_choice(
            program,
            cast(s32) fullscreen_resolution_width,
            cast(s32) fullscreen_resolution_height
        );
    } else {
        // Migrate settings written by the first Vulkan menu version. New saves
        // only contain the explicit fullscreen-resolution keys.
        legacy_resolution_width, legacy_resolution_width_was_loaded := get_int(
            *program.configuration,
            "graphics",
            "resolution_width"
        );
        legacy_resolution_height, legacy_resolution_height_was_loaded := get_int(
            *program.configuration,
            "graphics",
            "resolution_height"
        );
        if legacy_resolution_width_was_loaded && legacy_resolution_height_was_loaded {
            program.fullscreen_resolution_selection = add_vulkan_windowed_program_3d_fullscreen_resolution_choice(
                program,
                cast(s32) legacy_resolution_width,
                cast(s32) legacy_resolution_height
            );
        }
    }

    sensitivity, sensitivity_was_loaded := get_float(*program.configuration, "input", "sensitivity");
    if sensitivity_was_loaded {
        program.desired_camera_sensitivity = clamp(cast(float32) sensitivity, 0.01, 4.0);
    }

    crosshair_enabled, crosshair_enabled_was_loaded := get_bool(*program.configuration, "crosshair", "enabled");
    if crosshair_enabled_was_loaded program.crosshair.enabled = crosshair_enabled;

    crosshair_type, crosshair_type_was_loaded := get_int(*program.configuration, "crosshair", "type");
    if crosshair_type_was_loaded &&
       crosshair_type >= 0 &&
       crosshair_type <= cast(int) Vulkan_Windowed_Program_3D_Crosshair_Type.CUSTOM {
        program.crosshair.kind = cast(Vulkan_Windowed_Program_3D_Crosshair_Type) crosshair_type;
    }

    crosshair_r, crosshair_r_was_loaded := get_float(*program.configuration, "crosshair", "r");
    crosshair_g, crosshair_g_was_loaded := get_float(*program.configuration, "crosshair", "g");
    crosshair_b, crosshair_b_was_loaded := get_float(*program.configuration, "crosshair", "b");
    crosshair_a, crosshair_a_was_loaded := get_float(*program.configuration, "crosshair", "a");
    if crosshair_r_was_loaded program.crosshair.color.x = clamp(cast(float32) crosshair_r, 0.0, 1.0);
    if crosshair_g_was_loaded program.crosshair.color.y = clamp(cast(float32) crosshair_g, 0.0, 1.0);
    if crosshair_b_was_loaded program.crosshair.color.z = clamp(cast(float32) crosshair_b, 0.0, 1.0);
    if crosshair_a_was_loaded program.crosshair.color.w = clamp(cast(float32) crosshair_a, 0.0, 1.0);

    crosshair_size, crosshair_size_was_loaded := get_float(*program.configuration, "crosshair", "size");
    if crosshair_size_was_loaded {
        program.crosshair.size = clamp(cast(float32) crosshair_size, 0.25, 4.0);
    }
}

save_vulkan_windowed_program_3d_menu_settings :: (
    program: *Vulkan_Windowed_Program_3D
) -> success: bool {
    set_float(*program.configuration, "audio", "volume", program.volume_percent);
    remove_configuration_value(*program.configuration, "graphics", "resolution_width");
    remove_configuration_value(*program.configuration, "graphics", "resolution_height");
    set_bool(*program.configuration, "graphics", "fullscreen", program.desired_fullscreen);
    set_bool(*program.configuration, "graphics", "vsync", program.desired_vsync);
    set_bool(*program.configuration, "graphics", "directional_shadows", program.desired_directional_shadows);
    set_int(*program.configuration, "graphics", "render_model", cast(int) program.desired_rendering_intent);
    set_int(*program.configuration, "graphics", "max_fps", cast(int) program.desired_max_frames_per_second);

    if program.fullscreen_resolution_selection >= 0 &&
       program.fullscreen_resolution_selection < cast(s32) program.available_fullscreen_resolutions.count {
        fullscreen_resolution := program.available_fullscreen_resolutions[program.fullscreen_resolution_selection];
        set_int(
            *program.configuration,
            "graphics",
            "fullscreen_resolution_width",
            fullscreen_resolution.width
        );
        set_int(
            *program.configuration,
            "graphics",
            "fullscreen_resolution_height",
            fullscreen_resolution.height
        );
    }

    set_float(*program.configuration, "input", "sensitivity", program.desired_camera_sensitivity);
    set_bool(*program.configuration, "crosshair", "enabled", program.crosshair.enabled);
    set_int(*program.configuration, "crosshair", "type", cast(int) program.crosshair.kind);
    set_float(*program.configuration, "crosshair", "r", program.crosshair.color.x);
    set_float(*program.configuration, "crosshair", "g", program.crosshair.color.y);
    set_float(*program.configuration, "crosshair", "b", program.crosshair.color.z);
    set_float(*program.configuration, "crosshair", "a", program.crosshair.color.w);
    set_float(*program.configuration, "crosshair", "size", program.crosshair.size);
    return save(*program.configuration);
}

apply_vulkan_windowed_program_3d_fullscreen_resolution_setting :: (
    program: *Vulkan_Windowed_Program_3D
) {
    if !program.fullscreen return;
    if program.fullscreen_resolution_selection < 0 ||
       program.fullscreen_resolution_selection >= cast(s32) program.available_fullscreen_resolutions.count return;

    fullscreen_resolution := program.available_fullscreen_resolutions[program.fullscreen_resolution_selection];
    if fullscreen_resolution.width == program.window_width &&
       fullscreen_resolution.height == program.window_height return;

    #if OS == .WINDOWS {
        #import "Windows";
        style := GetWindowLongW(program.renderer.window, GWL_STYLE);
        ex_style := GetWindowLongW(program.renderer.window, GWL_EXSTYLE);
        rect: RECT;
        rect.right = fullscreen_resolution.width;
        rect.bottom = fullscreen_resolution.height;
        AdjustWindowRectEx(*rect, cast(u32) style, 0, xx ex_style);
        SetWindowPos(
            program.renderer.window,
            null,
            0,
            0,
            rect.right - rect.left,
            rect.bottom - rect.top,
            SWP_NOMOVE | SWP_NOZORDER | SWP_FRAMECHANGED
        );
    } else #if OS == .LINUX {
        #import "X11";
        XResizeWindow(
            x_global_display,
            program.renderer.window,
            cast(u32) fullscreen_resolution.width,
            cast(u32) fullscreen_resolution.height
        );
        XFlush(x_global_display);
    }

    program.window_width = fullscreen_resolution.width;
    program.window_height = fullscreen_resolution.height;
    program.renderer.framebuffer_resized = true;
}

apply_vulkan_windowed_program_3d_fullscreen_setting :: (
    program: *Vulkan_Windowed_Program_3D
) {
    if program.fullscreen == program.desired_fullscreen return;

    fullscreen_was_changed, new_width, new_height := toggle_fullscreen(
        program.renderer.window,
        program.desired_fullscreen,
        *program.saved_window_info
    );
    if !fullscreen_was_changed {
        program.menu_status_message = "The window system rejected the fullscreen change.";
        program.desired_fullscreen = program.fullscreen;
        return;
    }

    program.fullscreen = program.desired_fullscreen;
    if new_width > 0 program.window_width = new_width;
    if new_height > 0 program.window_height = new_height;
    program.renderer.framebuffer_resized = true;
}

apply_vulkan_windowed_program_3d_graphics_settings :: (
    program: *Vulkan_Windowed_Program_3D
) {
    if program.rendering_intent_is_locked
        program.desired_rendering_intent = .PBR_LIGHTMAPPED;
    apply_vulkan_windowed_program_3d_fullscreen_setting(program);
    apply_vulkan_windowed_program_3d_fullscreen_resolution_setting(program);
    set_vulkan_renderer_vsync_enabled_and_request_swapchain_recreation(
        *program.renderer,
        program.desired_vsync
    );
    set_vulkan_looping_program_max_frames_per_second(
        *program.looping_program,
        program.desired_max_frames_per_second
    );
    changing_swapchain_format :=
        program.renderer.prefer_a2b10g10r10_swapchain !=
        (program.desired_rendering_intent == .PBR_LIGHTMAPPED);
    program.renderer.prefer_a2b10g10r10_swapchain =
        program.desired_rendering_intent == .PBR_LIGHTMAPPED;
    if changing_swapchain_format program.renderer.framebuffer_resized = true;
    program.rendering_intent = program.desired_rendering_intent;

    if program.rendering_intent == .PBR_LIGHTMAPPED &&
       program.pbr_lightmapped_record_proc == null {
        program.menu_status_message = "PBR Lightmapped needs a baked-scene adapter.";
    } else if program.desired_directional_shadows &&
              (program.rendering_intent == .BLINN_PHONG ||
               program.rendering_intent == .PBR) {
        program.menu_status_message = "Graphics settings applied. Vulkan directional shadows are not connected yet.";
    } else {
        program.menu_status_message = "Graphics settings applied.";
    }
}

set_vulkan_windowed_program_3d_pbr_lightmapped_backend :: (
    program: *Vulkan_Windowed_Program_3D,
    user_data: *void,
    record_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Record_Proc,
    resize_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Resize_Proc = null,
    deinit_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Deinit_Proc = null,
    activate: bool = true
) {
    program.pbr_lightmapped_user_data = user_data;
    program.pbr_lightmapped_record_proc = record_proc;
    program.pbr_lightmapped_resize_proc = resize_proc;
    program.pbr_lightmapped_deinit_proc = deinit_proc;
    if activate {
        program.desired_rendering_intent = .PBR_LIGHTMAPPED;
        program.rendering_intent = .PBR_LIGHTMAPPED;
        if !program.renderer.prefer_a2b10g10r10_swapchain {
            program.renderer.prefer_a2b10g10r10_swapchain = true;
            if program.renderer_is_initialized
                program.renderer.framebuffer_resized = true;
        }
    }
}

apply_vulkan_windowed_program_3d_user_settings :: (
    program: *Vulkan_Windowed_Program_3D
) {
    program.desired_camera_sensitivity = clamp(program.desired_camera_sensitivity, 0.01, 4.0);
    program.camera.sensitivity = program.desired_camera_sensitivity;
    program.menu_status_message = "User settings applied.";
}

set_vulkan_windowed_program_3d_camera_look_at :: (
    program: *Vulkan_Windowed_Program_3D,
    position: Vector3,
    target: Vector3
) {
    forward := target - position;
    if length(forward) <= 0.0001 return;
    set_camera_look_at(*program.camera, position, target);
}

upload_vulkan_windowed_program_3d_vertex_color_geometry_to_gpu :: (
    program: *Vulkan_Windowed_Program_3D,
    geometry: $T/interface Vulkan_Windowed_Program_3D_Vertex_Color_Geometry
) -> mesh_index: u32, success: bool {
    mesh_index, upload_ok := upload_mesh_to_gpu(
        *program.vertex_color_pipeline,
        geometry.positions,
        geometry.rgb_colors,
        geometry.indices
    );
    return mesh_index, upload_ok;
}

register_vulkan_windowed_program_3d_vertex_color_object_for_rendering :: (
    program: *Vulkan_Windowed_Program_3D,
    mesh_index: u32
) -> object_index: u32, success: bool {
    object_index, registration_ok := register_object_for_rendering(*program.vertex_color_pipeline, mesh_index);
    return object_index, registration_ok;
}

set_vulkan_windowed_program_3d_vertex_color_object_local_to_world_matrix :: (
    program: *Vulkan_Windowed_Program_3D,
    object_index: u32,
    local_to_world: Matrix4
) {
    set_render_object_local_to_world_matrix(
        *program.vertex_color_pipeline,
        object_index,
        local_to_world
    );
}

create_flat_lit_colored_triangle_mesh_copy :: (
    positions: [] Vector3,
    colors: [] Vector3,
    indices: [] u32
) -> expanded_positions: [..] Vector3,
     expanded_colors: [..] Vector3,
     expanded_normals: [..] Vector3,
     expanded_indices: [..] u32,
     success: bool {
    expanded_positions: [..] Vector3;
    expanded_colors: [..] Vector3;
    expanded_normals: [..] Vector3;
    expanded_indices: [..] u32;

    if positions.count == 0 || positions.count != colors.count || indices.count == 0 || indices.count % 3 != 0 {
        log_error("Colored triangle geometry must have matching non-empty positions/colors and complete triangle indices");
        return expanded_positions, expanded_colors, expanded_normals, expanded_indices, false;
    }

    array_reserve(*expanded_positions, indices.count);
    array_reserve(*expanded_colors, indices.count);
    array_reserve(*expanded_normals, indices.count);
    array_reserve(*expanded_indices, indices.count);

    triangle_start := 0;
    while triangle_start < indices.count {
        i0 := indices[triangle_start];
        i1 := indices[triangle_start + 1];
        i2 := indices[triangle_start + 2];
        if i0 >= positions.count || i1 >= positions.count || i2 >= positions.count {
            log_error("Colored triangle geometry contains an out-of-range vertex index");
            return expanded_positions, expanded_colors, expanded_normals, expanded_indices, false;
        }

        p0 := positions[i0];
        p1 := positions[i1];
        p2 := positions[i2];
        face_normal := cross(p1 - p0, p2 - p0);
        if length(face_normal) > 0.000001 {
            face_normal = normalize(face_normal);
        } else {
            face_normal = .{0, 1, 0};
        }

        expanded_index := cast(u32) expanded_positions.count;
        array_add(*expanded_positions, p0);
        array_add(*expanded_positions, p1);
        array_add(*expanded_positions, p2);
        array_add(*expanded_colors, colors[i0]);
        array_add(*expanded_colors, colors[i1]);
        array_add(*expanded_colors, colors[i2]);
        array_add(*expanded_normals, face_normal);
        array_add(*expanded_normals, face_normal);
        array_add(*expanded_normals, face_normal);
        array_add(*expanded_indices, expanded_index);
        array_add(*expanded_indices, expanded_index + 1);
        array_add(*expanded_indices, expanded_index + 2);
        triangle_start += 3;
    }

    return expanded_positions, expanded_colors, expanded_normals, expanded_indices, true;
}

upload_vulkan_windowed_program_3d_colored_triangle_mesh_to_all_rendering_pipelines :: (
    program: *Vulkan_Windowed_Program_3D,
    geometry: $T/interface Vulkan_Windowed_Program_3D_Vertex_Color_Geometry
) -> mesh_index: u32, success: bool {
    expanded_positions, expanded_colors, expanded_normals, expanded_indices, expansion_ok :=
        create_flat_lit_colored_triangle_mesh_copy(geometry.positions, geometry.rgb_colors, geometry.indices);
    defer array_free(expanded_positions);
    defer array_free(expanded_colors);
    defer array_free(expanded_normals);
    defer array_free(expanded_indices);
    if !expansion_ok return 0, false;

    vertex_color_mesh_index, vertex_color_ok := upload_mesh_to_gpu(
        *program.vertex_color_pipeline,
        geometry.positions,
        geometry.rgb_colors,
        geometry.indices
    );
    blinn_phong_mesh_index, blinn_phong_ok := upload_blinn_phong_mesh_to_gpu(
        *program.blinn_phong_pipeline,
        expanded_positions,
        expanded_colors,
        expanded_normals,
        expanded_indices
    );
    pbr_mesh_index, pbr_ok := upload_pbr_mesh_to_gpu(
        *program.pbr_pipeline,
        expanded_positions,
        expanded_colors,
        expanded_normals,
        expanded_indices
    );
    if !vertex_color_ok || !blinn_phong_ok || !pbr_ok return 0, false;

    mesh_index := cast(u32) program.colored_meshes.count;
    array_add(*program.colored_meshes, .{
        vertex_color_mesh_index,
        blinn_phong_mesh_index,
        pbr_mesh_index
    });
    return mesh_index, true;
}

register_vulkan_windowed_program_3d_colored_triangle_object_for_all_rendering_pipelines :: (
    program: *Vulkan_Windowed_Program_3D,
    mesh_index: u32,
    metallic: float32 = 0.05,
    roughness: float32 = 0.45
) -> object_index: u32, success: bool {
    if mesh_index >= program.colored_meshes.count return 0, false;
    mesh := program.colored_meshes[mesh_index];

    vertex_color_object_index, vertex_color_ok := register_object_for_rendering(
        *program.vertex_color_pipeline,
        mesh.vertex_color_mesh_index
    );
    blinn_phong_object_index, blinn_phong_ok := register_blinn_phong_object_for_rendering(
        *program.blinn_phong_pipeline,
        mesh.blinn_phong_mesh_index
    );
    pbr_object_index, pbr_ok := register_pbr_object_for_rendering(
        *program.pbr_pipeline,
        mesh.pbr_mesh_index,
        metallic = metallic,
        roughness = roughness
    );
    if !vertex_color_ok || !blinn_phong_ok || !pbr_ok return 0, false;

    object_index := cast(u32) program.colored_objects.count;
    array_add(*program.colored_objects, .{
        vertex_color_object_index,
        blinn_phong_object_index,
        pbr_object_index
    });
    return object_index, true;
}

set_vulkan_windowed_program_3d_colored_triangle_object_local_to_world_matrix :: (
    program: *Vulkan_Windowed_Program_3D,
    object_index: u32,
    local_to_world: Matrix4
) -> success: bool {
    if object_index >= program.colored_objects.count return false;
    object := program.colored_objects[object_index];
    vertex_color_ok := set_render_object_local_to_world_matrix(
        *program.vertex_color_pipeline,
        object.vertex_color_object_index,
        local_to_world
    );
    blinn_phong_ok := set_blinn_phong_render_object_local_to_world_matrix(
        *program.blinn_phong_pipeline,
        object.blinn_phong_object_index,
        local_to_world
    );
    pbr_ok := set_pbr_render_object_local_to_world_matrix(
        *program.pbr_pipeline,
        object.pbr_object_index,
        local_to_world
    );
    return vertex_color_ok && blinn_phong_ok && pbr_ok;
}

add_persistent_vulkan_windowed_program_3d_hud_text :: (
    program: *Vulkan_Windowed_Program_3D,
    text: string,
    left_edge_x_pixels: float32,
    baseline_y_pixels: float32,
    font_size_pixels: float32,
    color: Vector4
) -> (hud_text_index: u32, success: bool) {
    copied_text := copy_string(text);
    hud_text_index := cast(u32) program.persistent_hud_text.count;
    array_add(*program.persistent_hud_text, .{
        copied_text,
        left_edge_x_pixels,
        baseline_y_pixels,
        font_size_pixels,
        color
    });
    success := true;
    return hud_text_index, success;
}

vulkan_windowed_program_3d_key_is_down :: inline (key: Key_Code) -> is_down: bool {
    return (input_button_states[cast(s64) key] & .DOWN) != 0;
}

center_vulkan_windowed_program_3d_mouse_pointer :: (program: *Vulkan_Windowed_Program_3D) {
    _, _, window_width, window_height := get_dimensions(program.renderer.window, false);
    #if OS == .WINDOWS {
        #import "Windows";
        #import "tbx/input";
        center_in_screen_space: POINT;
        center_in_screen_space.x = window_width / 2;
        center_in_screen_space.y = window_height / 2;
        ClientToScreen(program.renderer.window, *center_in_screen_space);
        set_mouse_pointer_position(center_in_screen_space.x, center_in_screen_space.y);
    } else #if OS == .LINUX {
        #import "X11";
        XWarpPointer(
            x_global_display,
            None,
            program.renderer.window,
            0,
            0,
            0,
            0,
            window_width / 2,
            window_height / 2
        );
        XFlush(x_global_display);
    }
}

set_vulkan_windowed_program_3d_cursor_visible :: (
    program: *Vulkan_Windowed_Program_3D,
    visible: bool
) {
    if program.cursor_is_visible == visible return;
    program.cursor_is_visible = visible;

    #if OS == .WINDOWS {
        #import "Windows";
        ShowCursor(cast(s32) visible);
    } else #if OS == .LINUX {
        #import "X11";
        if visible {
            XUngrabPointer(x_global_display, CurrentTime);
            XUndefineCursor(x_global_display, program.renderer.window);
        } else {
            XDefineCursor(
                x_global_display,
                program.renderer.window,
                x_global_invisible_cursor
            );
            XGrabPointer(
                x_global_display,
                program.renderer.window,
                True,
                ButtonPressMask | ButtonReleaseMask | PointerMotionMask,
                GrabModeAsync,
                GrabModeAsync,
                program.renderer.window,
                x_global_invisible_cursor,
                CurrentTime
            );
        }
        XFlush(x_global_display);
    }
}

update_vulkan_windowed_program_3d_god_mode_camera :: (program: *Vulkan_Windowed_Program_3D) {
    capture_is_active := program.camera_look_active &&
                         program.current_menu == .NONE &&
                         input_application_has_focus;

    if !capture_is_active {
        set_vulkan_windowed_program_3d_cursor_visible(program, true);
        program.camera_capture_was_active = false;
        program.camera_velocity = .{};
        return;
    }

    set_vulkan_windowed_program_3d_cursor_visible(program, false);

    #if OS == .WINDOWS {
        if program.camera_capture_was_active {
            update_angles_with_deltas(
                *program.camera,
                mouse_delta_x,
                mouse_delta_y
            );
        }
        center_vulkan_windowed_program_3d_mouse_pointer(program);
    } else #if OS == .LINUX {
        mouse_x, mouse_y, mouse_position_ok := get_mouse_pointer_position(
            program.renderer.window,
            false
        );
        _, _, window_width, window_height := get_dimensions(program.renderer.window, false);
        if program.camera_capture_was_active && mouse_position_ok {
            update_angles_with_deltas(
                *program.camera,
                mouse_x - window_width / 2,
                mouse_y - window_height / 2
            );
        }
        center_vulkan_windowed_program_3d_mouse_pointer(program);
    } else {
        mouse_x, mouse_y, mouse_position_ok := get_mouse_pointer_position(
            program.renderer.window,
            false
        );
        if mouse_position_ok {
            if program.camera_capture_was_active {
                update_angles(*program.camera, mouse_x, mouse_y);
            } else {
                program.camera.last_mouse_x = mouse_x;
                program.camera.last_mouse_y = mouse_y;
            }
        }
    }

    god_mode_input := God_Mode_Input.{
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "E"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "Q"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "W"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "S"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "D"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char "A"),
        vulkan_windowed_program_3d_key_is_down(cast(Key_Code) #char " "),
        vulkan_windowed_program_3d_key_is_down(Key_Code.SHIFT)
    };
    camera_forward := get_forward(*program.camera);
    program.camera_velocity = get_new_god_mode_velocity(
        program.camera_velocity,
        camera_forward,
        god_mode_input,
        program.delta_time
    );
    program.camera.position += program.camera_velocity * program.delta_time;
    program.camera_capture_was_active = true;
}

per_frame_update :: (program: *Vulkan_Windowed_Program_3D) -> should_continue: bool {
    begin_vulkan_looping_program_frame(*program.looping_program);
    program.ui_scroll_y = 0;

    if !poll_events(*program.renderer, close_on_escape = false) {
        program.end_program = true;
    }

    for events_this_frame {
        if it.type == .KEYBOARD && it.key_pressed {
            if program.ui_is_initialized {
                if it.key_code == {
                    case .BACKSPACE;    UI.ui_push_key(.BACKSPACE, it.ctrl_pressed, it.shift_pressed);
                    case .DELETE;       UI.ui_push_key(.DELETE, it.ctrl_pressed, it.shift_pressed);
                    case .ARROW_LEFT;   UI.ui_push_key(.LEFT, it.ctrl_pressed, it.shift_pressed);
                    case .ARROW_RIGHT;  UI.ui_push_key(.RIGHT, it.ctrl_pressed, it.shift_pressed);
                    case .ARROW_UP;     UI.ui_push_key(.UP, it.ctrl_pressed, it.shift_pressed);
                    case .ARROW_DOWN;   UI.ui_push_key(.DOWN, it.ctrl_pressed, it.shift_pressed);
                    case .HOME;         UI.ui_push_key(.HOME, it.ctrl_pressed, it.shift_pressed);
                    case .END;          UI.ui_push_key(.END, it.ctrl_pressed, it.shift_pressed);
                    case .ENTER;        UI.ui_push_key(.ENTER, it.ctrl_pressed, it.shift_pressed);
                    case .ESCAPE;       UI.ui_push_key(.ESCAPE, it.ctrl_pressed, it.shift_pressed);
                    case .TAB;          UI.ui_push_key(.TAB, it.ctrl_pressed, it.shift_pressed);
                    case xx #char " ";  UI.ui_push_key(.SPACE, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "A";  UI.ui_push_key(.A, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "C";  UI.ui_push_key(.C, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "F";  UI.ui_push_key(.F, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "V";  UI.ui_push_key(.V, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "X";  UI.ui_push_key(.X, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "Y";  UI.ui_push_key(.Y, it.ctrl_pressed, it.shift_pressed);
                    case xx #char "Z";  UI.ui_push_key(.Z, it.ctrl_pressed, it.shift_pressed);
                }
            }

            if it.key_code == .ENTER &&
               (program.current_menu == .MAIN || program.current_menu == .IN_GAME) {
                program.current_menu = .NONE;
            } else if it.key_code == .ESCAPE {
                if program.current_menu == .MAIN {
                    program.end_program = true;
                } else if program.current_menu == .NONE {
                    if program.camera_look_active {
                        program.current_menu = .IN_GAME;
                    } else {
                        program.camera_look_active = true;
                    }
                } else if program.current_menu == .IN_GAME {
                    program.current_menu = .NONE;
                } else {
                    program.current_menu = program.menu_return_to;
                }
            } else if it.key_code == cast(Key_Code) #char "Q" &&
                      (program.current_menu == .MAIN || program.current_menu == .IN_GAME) {
                program.end_program = true;
            } else if it.key_code == cast(Key_Code) #char "M" && program.current_menu == .NONE {
                program.camera_look_active = !program.camera_look_active;
            }
        }

        if program.ui_is_initialized && it.type == .TEXT_INPUT && it.utf32 >= 32 && it.utf32 < 127 {
            UI.ui_push_char(cast(u8) it.utf32);
        }

        if it.type == .MOUSE_WHEEL {
            if it.wheel_delta > 0      program.ui_scroll_y += 1.0;
            else if it.wheel_delta < 0 program.ui_scroll_y -= 1.0;
        }
    }

    program.ui_mouse_left_down =
        (input_button_states[Key_Code.MOUSE_BUTTON_LEFT] & .DOWN) != 0;
    program.ui_mouse_right_down =
        (input_button_states[Key_Code.MOUSE_BUTTON_RIGHT] & .DOWN) != 0;
    ui_ctrl_held := (input_button_states[Key_Code.CTRL] & .DOWN) != 0;
    ui_shift_held := (input_button_states[Key_Code.SHIFT] & .DOWN) != 0;
    ui_alt_held := (input_button_states[Key_Code.ALT] & .DOWN) != 0;
    if program.ui_is_initialized
        UI.ui_set_modifiers(ui_ctrl_held, ui_shift_held, ui_alt_held);

    program.window_width  = cast(s32) program.renderer.swapchain_extent.width;
    program.window_height = cast(s32) program.renderer.swapchain_extent.height;
    update_vulkan_windowed_program_3d_god_mode_camera(program);
    return !program.end_program;
}

recreate_vulkan_windowed_program_3d_swapchain_and_graphics_pipelines :: (
    program: *Vulkan_Windowed_Program_3D
) -> success: bool {
    if !recreate_swapchain(*program.renderer) return false;
    if !recreate_vertex_color_graphics_pipeline_for_current_render_pass(*program.vertex_color_pipeline) return false;
    if !recreate_blinn_phong_graphics_pipeline_for_current_render_pass(*program.blinn_phong_pipeline) return false;
    if !recreate_pbr_graphics_pipeline_for_current_render_pass(*program.pbr_pipeline) return false;
    if program.ui_pipeline_is_initialized &&
       !UI_Renderer.recreate_vulkan_ui_graphics_pipelines_for_current_render_pass(*program.ui_pipeline) return false;
    if program.pbr_lightmapped_resize_proc != null {
        return program.pbr_lightmapped_resize_proc(
            program.pbr_lightmapped_user_data, *program.renderer);
    }
    return true;
}

vulkan_windowed_program_3d_ui_centered_text :: (
    text: string,
    baseline_y_pixels: float32,
    font_size_pixels: float32,
    color: Vector4
) {
    width_pixels := UI.ui_measure_text_pixels(text, font_size_pixels);
    left_edge_x_pixels := (UI.ui_ctx.window_w - width_pixels) * 0.5;
    UI.ui_cmd_text(text, left_edge_x_pixels, baseline_y_pixels, font_size_pixels, color);
}

vulkan_windowed_program_3d_ui_menu_button :: (
    label: string,
    normal_color: Vector4,
    hover_color: Vector4,
    active_color: Vector4
) -> (clicked: bool) {
    style := *UI.ui_ctx.style;
    rect := UI.ui_allocate_rect_full_width(style.button_height_px);
    id := UI.ui_get_id(label);
    UI.ui_try_hot(id, rect);
    UI.ui_try_active(id);
    clicked := UI.ui_was_clicked(id);
    if clicked UI.ui_emit_audio(.BUTTON_CLICK, id);

    background_color := normal_color;
    if UI.ui_is_active(id)      background_color = active_color;
    else if UI.ui_is_hot(id)    background_color = hover_color;

    UI.ui_cmd_rect(rect, background_color);
    UI.ui_cmd_rect_outline(rect, UI.ui_ctx.style.color_border.vector);
    text_x := UI.ui_text_centered_x(rect, label, style.font_size_px);
    text_y := UI.ui_text_baseline_y(rect, style.font_size_px);
    UI.ui_cmd_text(label, text_x, text_y, style.font_size_px, style.color_text.vector);
    return clicked;
}

VULKAN_MENU_GREY_NORMAL  :: Vector4.{0.30, 0.30, 0.33, 0.9};
VULKAN_MENU_GREY_HOVER   :: Vector4.{0.42, 0.42, 0.45, 1.0};
VULKAN_MENU_GREY_ACTIVE  :: Vector4.{0.22, 0.22, 0.25, 1.0};
VULKAN_MENU_GREEN_NORMAL :: Vector4.{0.15, 0.50, 0.18, 0.9};
VULKAN_MENU_GREEN_HOVER  :: Vector4.{0.20, 0.65, 0.25, 1.0};
VULKAN_MENU_GREEN_ACTIVE :: Vector4.{0.12, 0.40, 0.14, 1.0};
VULKAN_MENU_BLUE_NORMAL  :: Vector4.{0.18, 0.40, 0.65, 0.9};
VULKAN_MENU_BLUE_HOVER   :: Vector4.{0.25, 0.50, 0.80, 1.0};
VULKAN_MENU_BLUE_ACTIVE  :: Vector4.{0.14, 0.32, 0.55, 1.0};
VULKAN_MENU_RED_NORMAL   :: Vector4.{0.55, 0.14, 0.14, 0.9};
VULKAN_MENU_RED_HOVER    :: Vector4.{0.72, 0.20, 0.20, 1.0};
VULKAN_MENU_RED_ACTIVE   :: Vector4.{0.42, 0.10, 0.10, 1.0};
VULKAN_MENU_GOLD_NORMAL  :: Vector4.{0.60, 0.50, 0.10, 0.9};
VULKAN_MENU_GOLD_HOVER   :: Vector4.{0.75, 0.63, 0.15, 1.0};
VULKAN_MENU_GOLD_ACTIVE  :: Vector4.{0.48, 0.40, 0.08, 1.0};

draw_vulkan_windowed_program_3d_menu_page_header :: (
    title: string,
    subtitle: string = ""
) -> content_start_y_pixels: float32 {
    title_size: float32 = 64;
    title_y := UI.ui_ctx.window_h * 0.12;
    vulkan_windowed_program_3d_ui_centered_text(
        title,
        title_y,
        title_size,
        .{1.0, 0.85, 0.2, 1.0}
    );

    separator_y := title_y + title_size * 0.4 + 10;
    if subtitle.count > 0 {
        subtitle_y := title_y + title_size * 0.4 + 30;
        vulkan_windowed_program_3d_ui_centered_text(
            subtitle,
            subtitle_y,
            20,
            .{0.7, 0.7, 0.7, 0.8}
        );
        separator_y = subtitle_y + 24;
    }

    separator_width: float32 = 300;
    UI.ui_cmd_rect(
        .{(UI.ui_ctx.window_w - separator_width) * 0.5, separator_y, separator_width, 2},
        .{1.0, 0.85, 0.2, 0.4}
    );
    return separator_y + 30;
}

draw_vulkan_windowed_program_3d_menu_page_footer :: (
    program: *Vulkan_Windowed_Program_3D
) {
    if program.menu_status_message.count > 0 {
        vulkan_windowed_program_3d_ui_centered_text(
            program.menu_status_message,
            UI.ui_ctx.window_h - 52,
            14,
            .{0.65, 0.72, 0.82, 0.82}
        );
    }
    vulkan_windowed_program_3d_ui_centered_text(
        "Early Access.",
        UI.ui_ctx.window_h - 28,
        14,
        .{0.45, 0.45, 0.45, 0.6}
    );
}

push_vulkan_windowed_program_3d_centered_menu_layout :: (
    width_pixels: float32,
    start_y_pixels: float32,
    button_height_pixels: float32,
    item_gap_pixels: float32,
    font_size_pixels: float32
) {
    start_x := (UI.ui_ctx.window_w - width_pixels) * 0.5;
    available_height := max(UI.ui_ctx.window_h - start_y_pixels - 70, 1.0);
    UI.ui_push_layout(.{
        mode = .VERTICAL,
        next_item_x_px = start_x,
        next_item_y_px = start_y_pixels,
        origin_x = start_x,
        origin_y = start_y_pixels,
        max_w = width_pixels,
        max_h = available_height,
        visible_h = available_height,
        row_height = 0,
        indent = 0,
        content_max_y = start_y_pixels,
    });
    UI.ui_push_style_float(.BUTTON_HEIGHT_PX, button_height_pixels);
    UI.ui_push_style_float(.FONT_SIZE_PX, font_size_pixels);
    UI.ui_push_style_float(.ITEM_SPACING_PX, item_gap_pixels);
}

pop_vulkan_windowed_program_3d_centered_menu_layout :: () {
    UI.ui_pop_style_float(.ITEM_SPACING_PX);
    UI.ui_pop_style_float(.FONT_SIZE_PX);
    UI.ui_pop_style_float(.BUTTON_HEIGHT_PX);
    UI.ui_pop_layout();
}

open_vulkan_windowed_program_3d_menu_page :: (
    program: *Vulkan_Windowed_Program_3D,
    page: Vulkan_Windowed_Program_3D_Menu,
    return_to: Vulkan_Windowed_Program_3D_Menu
) {
    program.menu_return_to = return_to;
    program.current_menu = page;
    program.menu_status_message = "";
}

draw_vulkan_windowed_program_3d_horizontal_crosshair_arm :: (
    center_y_pixels: float32,
    thickness_pixels: float32,
    left_x_pixels: float32,
    right_x_pixels: float32,
    color: Vector4
) {
    UI.ui_cmd_rect(
        .{left_x_pixels, center_y_pixels - thickness_pixels * 0.5, right_x_pixels - left_x_pixels, thickness_pixels},
        color
    );
}

draw_vulkan_windowed_program_3d_vertical_crosshair_arm :: (
    center_x_pixels: float32,
    thickness_pixels: float32,
    top_y_pixels: float32,
    bottom_y_pixels: float32,
    color: Vector4
) {
    UI.ui_cmd_rect(
        .{center_x_pixels - thickness_pixels * 0.5, top_y_pixels, thickness_pixels, bottom_y_pixels - top_y_pixels},
        color
    );
}

draw_vulkan_windowed_program_3d_crosshair_line_segment :: (
    start_pixels: Vector2,
    end_pixels: Vector2,
    thickness_pixels: float32,
    color: Vector4
) {
    direction := end_pixels - start_pixels;
    segment_length := length(direction);
    if segment_length <= 0.0001 return;

    perpendicular := Vector2.{-direction.y, direction.x} * (thickness_pixels * 0.5 / segment_length);
    pixel_corners := Vector2.[
        start_pixels + perpendicular,
        start_pixels - perpendicular,
        end_pixels - perpendicular,
        end_pixels + perpendicular,
    ];
    positions := UI.ui_pixels_to_ndc(pixel_corners);
    colors := UI.ui_solid_colors(4, color);
    indices := u32.[0, 1, 2, 0, 2, 3];
    UI.ui_cmd_geometry(positions, colors, indices);
}

draw_vulkan_windowed_program_3d_crosshair :: (
    center_x_pixels: float32,
    center_y_pixels: float32,
    settings: Vulkan_Windowed_Program_3D_Crosshair_Settings
) {
    if !settings.enabled return;

    scale := settings.size;
    arm := 11.0 * scale;
    gap := 4.0 * scale;
    thickness := max(2.0 * scale, 1.0);
    color := settings.color;

    if settings.kind == {
        case .DOT;
            dot_size := max(4.0 * scale, 2.0);
            UI.ui_cmd_rect(.{center_x_pixels - dot_size * 0.5, center_y_pixels - dot_size * 0.5, dot_size, dot_size}, color);
        case .CROSS;
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels - arm, center_x_pixels + arm, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels - arm, center_y_pixels + arm, color);
        case .X;
            draw_vulkan_windowed_program_3d_crosshair_line_segment(
                .{center_x_pixels - arm, center_y_pixels - arm},
                .{center_x_pixels + arm, center_y_pixels + arm},
                thickness,
                color
            );
            draw_vulkan_windowed_program_3d_crosshair_line_segment(
                .{center_x_pixels + arm, center_y_pixels - arm},
                .{center_x_pixels - arm, center_y_pixels + arm},
                thickness,
                color
            );
        case .CROSS_MISSING_TOP;
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels - arm, center_x_pixels + arm, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels, center_y_pixels + arm, color);
        case .CROSS_WITH_HOLE;
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels - arm, center_x_pixels - gap, color);
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels + gap, center_x_pixels + arm, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels - arm, center_y_pixels - gap, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels + gap, center_y_pixels + arm, color);
        case .X_WITH_HOLE;
            diagonal_gap := gap * 0.7;
            draw_vulkan_windowed_program_3d_crosshair_line_segment(.{center_x_pixels - arm, center_y_pixels - arm}, .{center_x_pixels - diagonal_gap, center_y_pixels - diagonal_gap}, thickness, color);
            draw_vulkan_windowed_program_3d_crosshair_line_segment(.{center_x_pixels + diagonal_gap, center_y_pixels + diagonal_gap}, .{center_x_pixels + arm, center_y_pixels + arm}, thickness, color);
            draw_vulkan_windowed_program_3d_crosshair_line_segment(.{center_x_pixels + arm, center_y_pixels - arm}, .{center_x_pixels + diagonal_gap, center_y_pixels - diagonal_gap}, thickness, color);
            draw_vulkan_windowed_program_3d_crosshair_line_segment(.{center_x_pixels - diagonal_gap, center_y_pixels + diagonal_gap}, .{center_x_pixels - arm, center_y_pixels + arm}, thickness, color);
        case .UPWARD_CARET;
            draw_vulkan_windowed_program_3d_crosshair_line_segment(
                .{center_x_pixels - arm, center_y_pixels + gap},
                .{center_x_pixels, center_y_pixels - arm},
                thickness,
                color
            );
            draw_vulkan_windowed_program_3d_crosshair_line_segment(
                .{center_x_pixels, center_y_pixels - arm},
                .{center_x_pixels + arm, center_y_pixels + gap},
                thickness,
                color
            );
        case .CROSS_MISSING_TOP_BOTTOM_WITH_HOLE;
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels - arm, center_x_pixels - gap, color);
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels + gap, center_x_pixels + arm, color);
        case .RING;
            ring_segments :: 24;
            ring_radius := arm * 0.72;
            for segment_index: 0..ring_segments-1 {
                angle_0 := TAU * cast(float32) segment_index / ring_segments;
                angle_1 := TAU * cast(float32) (segment_index + 1) / ring_segments;
                draw_vulkan_windowed_program_3d_crosshair_line_segment(
                    .{center_x_pixels + cos(angle_0) * ring_radius, center_y_pixels + sin(angle_0) * ring_radius},
                    .{center_x_pixels + cos(angle_1) * ring_radius, center_y_pixels + sin(angle_1) * ring_radius},
                    thickness,
                    color
                );
            }
        case .CUSTOM;
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels - arm, center_x_pixels - gap, color);
            draw_vulkan_windowed_program_3d_horizontal_crosshair_arm(center_y_pixels, thickness, center_x_pixels + gap, center_x_pixels + arm, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels - arm, center_y_pixels - gap, color);
            draw_vulkan_windowed_program_3d_vertical_crosshair_arm(center_x_pixels, thickness, center_y_pixels + gap, center_y_pixels + arm, color);
    }
}

render_vulkan_windowed_program_3d_main_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    content_y := draw_vulkan_windowed_program_3d_menu_page_header(
        program.window_name,
        "Vulkan windowed 3D program"
    );
    push_vulkan_windowed_program_3d_centered_menu_layout(280, content_y, 50, 14, 22);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Start",
        VULKAN_MENU_GREEN_NORMAL,
        VULKAN_MENU_GREEN_HOVER,
        VULKAN_MENU_GREEN_ACTIVE
    ) program.current_menu = .NONE;

    if vulkan_windowed_program_3d_ui_menu_button(
        "Open Model",
        VULKAN_MENU_BLUE_NORMAL,
        VULKAN_MENU_BLUE_HOVER,
        VULKAN_MENU_BLUE_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .OPEN_MODEL, .MAIN);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Graphics Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .GRAPHICS_SETTINGS, .MAIN);

    if vulkan_windowed_program_3d_ui_menu_button(
        "User Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .USER_SETTINGS, .MAIN);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Sound Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .SOUND_SETTINGS, .MAIN);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Exit",
        VULKAN_MENU_RED_NORMAL,
        VULKAN_MENU_RED_HOVER,
        VULKAN_MENU_RED_ACTIVE
    ) program.end_program = true;

    pop_vulkan_windowed_program_3d_centered_menu_layout();
    draw_vulkan_windowed_program_3d_menu_page_footer(program);
}

render_vulkan_windowed_program_3d_in_game_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    vulkan_windowed_program_3d_ui_centered_text(
        "PAUSED",
        UI.ui_ctx.window_h * 0.17,
        48,
        .{1.0, 0.85, 0.2, 1.0}
    );
    content_y := UI.ui_ctx.window_h * 0.25;
    push_vulkan_windowed_program_3d_centered_menu_layout(280, content_y, 50, 14, 22);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Resume",
        VULKAN_MENU_GREEN_NORMAL,
        VULKAN_MENU_GREEN_HOVER,
        VULKAN_MENU_GREEN_ACTIVE
    ) program.current_menu = .NONE;

    if vulkan_windowed_program_3d_ui_menu_button(
        "Open Model",
        VULKAN_MENU_BLUE_NORMAL,
        VULKAN_MENU_BLUE_HOVER,
        VULKAN_MENU_BLUE_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .OPEN_MODEL, .IN_GAME);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Graphics Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .GRAPHICS_SETTINGS, .IN_GAME);

    if vulkan_windowed_program_3d_ui_menu_button(
        "User Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .USER_SETTINGS, .IN_GAME);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Sound Settings",
        VULKAN_MENU_GREY_NORMAL,
        VULKAN_MENU_GREY_HOVER,
        VULKAN_MENU_GREY_ACTIVE
    ) open_vulkan_windowed_program_3d_menu_page(program, .SOUND_SETTINGS, .IN_GAME);

    if vulkan_windowed_program_3d_ui_menu_button(
        "Exit",
        VULKAN_MENU_RED_NORMAL,
        VULKAN_MENU_RED_HOVER,
        VULKAN_MENU_RED_ACTIVE
    ) program.end_program = true;

    pop_vulkan_windowed_program_3d_centered_menu_layout();
}

render_vulkan_windowed_program_3d_graphics_settings_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    content_y := draw_vulkan_windowed_program_3d_menu_page_header("Graphics Settings");
    push_vulkan_windowed_program_3d_centered_menu_layout(430, content_y, 40, 8, 17);

    UI.ui_checkbox("Fullscreen", *program.desired_fullscreen);
    if program.desired_fullscreen && program.available_fullscreen_resolutions.count > 0 {
        push_allocator(temp);
        fullscreen_resolution_labels := NewArray(program.available_fullscreen_resolutions.count, string);
        for program.available_fullscreen_resolutions fullscreen_resolution_labels[it_index] = it.label;
        UI.ui_dropdown(
            "Fullscreen Resolution",
            fullscreen_resolution_labels,
            *program.fullscreen_resolution_selection
        );
    }
    UI.ui_checkbox("VSync", *program.desired_vsync);

    if program.rendering_intent_is_locked {
        UI.ui_label_disabled("Rendering Model: PBR Lightmapped");
    } else {
        rendering_intent_selection := cast(s32) program.desired_rendering_intent;
        if UI.ui_dropdown(
            "Rendering Model",
            vulkan_windowed_program_3d_rendering_intent_labels(),
            *rendering_intent_selection
        ) {
            program.desired_rendering_intent = cast(Vulkan_Windowed_Program_3D_Rendering_Intent) rendering_intent_selection;
        }
    }

    if program.desired_rendering_intent == .BLINN_PHONG ||
       program.desired_rendering_intent == .PBR {
        UI.ui_checkbox("Directional Shadows", *program.desired_directional_shadows);
        UI.ui_label_disabled("Directional shadows are not connected to these Vulkan pipelines yet.");
    } else if program.desired_rendering_intent == .PBR_LIGHTMAPPED {
        UI.ui_label_disabled("Uses baked lighting and reflections; runtime shadow mapping is not exposed yet.");
    } else {
        UI.ui_label_disabled("Vertex color has no lighting or shadow settings.");
    }

    max_fps_selection := cast(s32) program.desired_max_frames_per_second;
    if UI.ui_slider_int("Max FPS", *max_fps_selection, 30, 512) {
        program.desired_max_frames_per_second = cast(u32) max_fps_selection;
    }

    UI.ui_spacing(12);
    UI.ui_begin_row();
    if UI.ui_button_colored("Apply", VULKAN_MENU_GREEN_NORMAL, VULKAN_MENU_GREEN_HOVER, VULKAN_MENU_GREEN_ACTIVE) {
        apply_vulkan_windowed_program_3d_graphics_settings(program);
    }
    if UI.ui_button_colored("Save", VULKAN_MENU_GOLD_NORMAL, VULKAN_MENU_GOLD_HOVER, VULKAN_MENU_GOLD_ACTIVE) {
        apply_vulkan_windowed_program_3d_graphics_settings(program);
        settings_were_saved := save_vulkan_windowed_program_3d_menu_settings(program);
        program.menu_status_message = ifx settings_were_saved then "Graphics settings applied and saved." else "Could not save data/vulkan_cfg.ini.";
    }
    if UI.ui_button_colored("Back", VULKAN_MENU_GREY_NORMAL, VULKAN_MENU_GREY_HOVER, VULKAN_MENU_GREY_ACTIVE) {
        program.current_menu = program.menu_return_to;
    }
    UI.ui_end_row();

    pop_vulkan_windowed_program_3d_centered_menu_layout();
    draw_vulkan_windowed_program_3d_menu_page_footer(program);
}

render_vulkan_windowed_program_3d_open_model_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    content_y := draw_vulkan_windowed_program_3d_menu_page_header("Open Model");
    push_vulkan_windowed_program_3d_centered_menu_layout(680, content_y, 36, 6, 16);

    UI.ui_label_disabled("The complete model browser is available; Vulkan GLTF scene upload is not connected yet.");
    if UI.ui_button_colored("Back", VULKAN_MENU_GREY_NORMAL, VULKAN_MENU_GREY_HOVER, VULKAN_MENU_GREY_ACTIVE) {
        program.current_menu = program.menu_return_to;
    }
    if UI.ui_file_select("Model File", *program.model_file_select, "data/models") {
        program.menu_status_message = "Model selected. Vulkan GLTF loading is not connected yet.";
    }
    if program.model_file_select.cancelled program.current_menu = program.menu_return_to;
    UI.ui_file_select_create_dialog(*program.model_file_select);

    pop_vulkan_windowed_program_3d_centered_menu_layout();
    draw_vulkan_windowed_program_3d_menu_page_footer(program);
}

render_vulkan_windowed_program_3d_sound_settings_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    content_y := draw_vulkan_windowed_program_3d_menu_page_header("Sound Settings");
    push_vulkan_windowed_program_3d_centered_menu_layout(400, content_y, 40, 10, 18);

    UI.ui_slider_float("Volume", *program.volume_percent, 0, 100);
    UI.ui_label_disabled("The Vulkan wrapper does not initialize the engine audio player yet.");
    UI.ui_spacing(20);
    UI.ui_begin_row();
    if UI.ui_button_colored("Apply", VULKAN_MENU_GREEN_NORMAL, VULKAN_MENU_GREEN_HOVER, VULKAN_MENU_GREEN_ACTIVE) {
        program.menu_status_message = "Volume intent applied; audio output is not connected yet.";
    }
    if UI.ui_button_colored("Save", VULKAN_MENU_GOLD_NORMAL, VULKAN_MENU_GOLD_HOVER, VULKAN_MENU_GOLD_ACTIVE) {
        settings_were_saved := save_vulkan_windowed_program_3d_menu_settings(program);
        program.menu_status_message = ifx settings_were_saved then "Sound setting saved." else "Could not save data/vulkan_cfg.ini.";
    }
    if UI.ui_button_colored("Back", VULKAN_MENU_GREY_NORMAL, VULKAN_MENU_GREY_HOVER, VULKAN_MENU_GREY_ACTIVE) {
        program.current_menu = program.menu_return_to;
    }
    UI.ui_end_row();

    pop_vulkan_windowed_program_3d_centered_menu_layout();
    draw_vulkan_windowed_program_3d_menu_page_footer(program);
}

render_vulkan_windowed_program_3d_user_settings_menu :: (
    program: *Vulkan_Windowed_Program_3D
) {
    content_y := draw_vulkan_windowed_program_3d_menu_page_header("User Settings");
    push_vulkan_windowed_program_3d_centered_menu_layout(430, content_y, 32, 3, 14);
    UI.ui_push_style_float(.PADDING_PX, 3);

    UI.ui_slider_float("Sensitivity", *program.desired_camera_sensitivity, 0.01, 4.0);
    UI.ui_checkbox("Crosshair", *program.crosshair.enabled);

    crosshair_type_selection := cast(s32) program.crosshair.kind;
    if UI.ui_dropdown(
        "Crosshair Type",
        vulkan_windowed_program_3d_crosshair_type_labels(),
        *crosshair_type_selection
    ) {
        program.crosshair.kind = cast(Vulkan_Windowed_Program_3D_Crosshair_Type) crosshair_type_selection;
        if program.crosshair.kind == .CUSTOM {
            program.menu_status_message = "Custom OBJ crosshairs are not connected to the Vulkan UI path yet.";
        }
    }

    UI.ui_slider_float("Crosshair R", *program.crosshair.color.x, 0.0, 1.0);
    UI.ui_slider_float("Crosshair G", *program.crosshair.color.y, 0.0, 1.0);
    UI.ui_slider_float("Crosshair B", *program.crosshair.color.z, 0.0, 1.0);
    UI.ui_slider_float("Crosshair Opacity", *program.crosshair.color.w, 0.0, 1.0);
    UI.ui_slider_float("Crosshair Size", *program.crosshair.size, 0.25, 4.0);

    UI.ui_label("Crosshair Preview");
    preview_rect := UI.ui_allocate_rect(100, 64);
    UI.ui_cmd_rect(preview_rect, .{0.02, 0.02, 0.025, 0.92});
    UI.ui_cmd_rect_outline(preview_rect, .{0.7, 0.7, 0.75, 0.85});
    preview_crosshair := program.crosshair;
    preview_crosshair.enabled = true;
    draw_vulkan_windowed_program_3d_crosshair(
        preview_rect.x + preview_rect.w * 0.5,
        preview_rect.y + preview_rect.h * 0.5,
        preview_crosshair
    );

    if UI.ui_button("Reload Custom Crosshair") {
        program.menu_status_message = "Custom OBJ crosshairs are not connected to the Vulkan UI path yet.";
    }

    UI.ui_begin_row();
    if UI.ui_button_colored("Apply", VULKAN_MENU_GREEN_NORMAL, VULKAN_MENU_GREEN_HOVER, VULKAN_MENU_GREEN_ACTIVE) {
        apply_vulkan_windowed_program_3d_user_settings(program);
    }
    if UI.ui_button_colored("Save", VULKAN_MENU_GOLD_NORMAL, VULKAN_MENU_GOLD_HOVER, VULKAN_MENU_GOLD_ACTIVE) {
        apply_vulkan_windowed_program_3d_user_settings(program);
        settings_were_saved := save_vulkan_windowed_program_3d_menu_settings(program);
        program.menu_status_message = ifx settings_were_saved then "User settings applied and saved." else "Could not save data/vulkan_cfg.ini.";
    }
    if UI.ui_button_colored("Back", VULKAN_MENU_GREY_NORMAL, VULKAN_MENU_GREY_HOVER, VULKAN_MENU_GREY_ACTIVE) {
        program.current_menu = program.menu_return_to;
    }
    UI.ui_end_row();

    UI.ui_pop_style_float(.PADDING_PX);
    pop_vulkan_windowed_program_3d_centered_menu_layout();
    draw_vulkan_windowed_program_3d_menu_page_footer(program);
}

render_vulkan_windowed_program_3d_menus :: (
    program: *Vulkan_Windowed_Program_3D
) {
    if program.menu_return_to == .IN_GAME || program.current_menu == .IN_GAME {
        UI.ui_cmd_rect(.{0, 0, UI.ui_ctx.window_w, UI.ui_ctx.window_h}, .{0.0, 0.0, 0.0, 0.75});
    } else {
        UI.ui_cmd_rect(.{0, 0, UI.ui_ctx.window_w, UI.ui_ctx.window_h}, .{0.025, 0.035, 0.055, 1.0});
    }

    if program.current_menu == {
        case .MAIN;              render_vulkan_windowed_program_3d_main_menu(program);
        case .OPEN_MODEL;        render_vulkan_windowed_program_3d_open_model_menu(program);
        case .GRAPHICS_SETTINGS; render_vulkan_windowed_program_3d_graphics_settings_menu(program);
        case .USER_SETTINGS;     render_vulkan_windowed_program_3d_user_settings_menu(program);
        case .SOUND_SETTINGS;    render_vulkan_windowed_program_3d_sound_settings_menu(program);
        case .IN_GAME;           render_vulkan_windowed_program_3d_in_game_menu(program);
    }
}

render_vulkan_windowed_program_3d_frame_statistics :: (program: *Vulkan_Windowed_Program_3D) {
    average_frame_seconds := max(program.average_frame_seconds, 0.000001);
    average_frames_per_second := cast(int) (1.0 / average_frame_seconds);
    average_frame_milliseconds := cast(int) (average_frame_seconds * 1000.0);

    stats_window_width: float32 = 150;
    stats_window_height: float32 = 80;
    stats_window_x := UI.ui_ctx.window_w - stats_window_width - 10;
    if UI.ui_begin_window(
        "Frame Timing",
        stats_window_x,
        5,
        stats_window_width,
        stats_window_height
    ) {
        UI.ui_label(tprint(
            "%fps / %ms",
            average_frames_per_second,
            average_frame_milliseconds
        ));
        UI.ui_end_window();
    }
}

build_vulkan_windowed_program_3d_ui_draw_data :: (program: *Vulkan_Windowed_Program_3D) {
    mouse_x, mouse_y, mouse_position_ok := get_mouse_pointer_position(program.renderer.window, false);
    if !mouse_position_ok {
        mouse_x = 0;
        mouse_y = 0;
    }

    UI.ui_begin_frame(
        cast(float32) mouse_x,
        cast(float32) mouse_y,
        program.ui_mouse_left_down,
        program.ui_mouse_right_down,
        program.ui_scroll_y,
        cast(float32) program.window_width,
        cast(float32) program.window_height,
        cast(float64) program.delta_time
    );

    if program.current_menu == .NONE {
        for hud_text: program.persistent_hud_text {
            UI.ui_cmd_text(
                hud_text.text,
                hud_text.left_edge_x_pixels,
                hud_text.baseline_y_pixels,
                hud_text.font_size_pixels,
                hud_text.color
            );
        }
        UI.ui_cmd_text(
            "WASD + mouse | Space/Shift up/down | E/Q fast/slow | M cursor",
            30,
            104,
            16,
            .{0.68, 0.74, 0.82, 0.78}
        );
        draw_vulkan_windowed_program_3d_crosshair(
            UI.ui_ctx.window_w * 0.5,
            UI.ui_ctx.window_h * 0.5,
            program.crosshair
        );
        render_vulkan_windowed_program_3d_frame_statistics(program);
    } else {
        render_vulkan_windowed_program_3d_menus(program);
    }

    UI.ui_end_frame();
}

update_vulkan_windowed_program_3d_camera_matrices :: (program: *Vulkan_Windowed_Program_3D) {
    world_to_camera := get_world_to_camera_matrix(*program.camera);
    camera_to_clip := make_world_projection_matrix(
        radians_to_turns(program.camera_vertical_field_of_view_radians),
        aspect_ratio(*program.renderer),
        program.camera_near_clip,
        program.camera_far_clip,
        depth_range = .ZERO_TO_ONE
    );
    for *component: camera_to_clip.coef[1] component.* *= -1.0;
    set_camera_matrices(*program.vertex_color_pipeline, world_to_camera, camera_to_clip);
    set_blinn_phong_camera_and_lighting(
        *program.blinn_phong_pipeline,
        world_to_camera,
        camera_to_clip,
        program.camera.position,
        program.directional_light_direction,
        program.directional_light_color,
        program.directional_light_intensity
    );
    set_pbr_camera_and_lighting(
        *program.pbr_pipeline,
        world_to_camera,
        camera_to_clip,
        program.camera.position,
        program.directional_light_direction,
        program.directional_light_color,
        program.directional_light_intensity
    );
}

upload_active_vulkan_windowed_program_3d_scene_data_to_gpu :: (
    program: *Vulkan_Windowed_Program_3D,
    frame_index: u32
) {
    if program.rendering_intent == .VERTEX_COLOR {
        upload_vertex_color_scene_data_to_gpu(*program.vertex_color_pipeline, frame_index);
    } else if program.rendering_intent == .BLINN_PHONG {
        upload_blinn_phong_scene_data_to_gpu(*program.blinn_phong_pipeline, frame_index);
    } else if program.rendering_intent == .PBR {
        upload_pbr_scene_data_to_gpu(*program.pbr_pipeline, frame_index);
    }
}

record_active_vulkan_windowed_program_3d_scene_draw_commands :: (
    program: *Vulkan_Windowed_Program_3D,
    frame: Frame
) -> success: bool {
    if program.rendering_intent == .VERTEX_COLOR {
        return record_vertex_color_draw_commands(*program.vertex_color_pipeline, frame);
    }
    if program.rendering_intent == .BLINN_PHONG {
        return record_blinn_phong_draw_commands(*program.blinn_phong_pipeline, frame);
    }
    if program.rendering_intent == .PBR
        return record_pbr_draw_commands(*program.pbr_pipeline, frame);
    return true;
}

vulkan_windowed_program_3d_should_render_scene_behind_current_menu :: (
    program: *Vulkan_Windowed_Program_3D
) -> should_render_scene: bool {
    return program.current_menu == .NONE ||
           program.current_menu == .IN_GAME ||
           program.menu_return_to == .IN_GAME;
}

render_scene :: (program: *Vulkan_Windowed_Program_3D) -> success: bool {
    defer {
        end_vulkan_looping_program_frame(*program.looping_program);
    }

    if !window_is_drawable(*program.renderer) {
        sleep_milliseconds(16);
        return true;
    }

    if program.renderer.framebuffer_resized {
        if !recreate_vulkan_windowed_program_3d_swapchain_and_graphics_pipelines(program) return false;
    }

    if program.ui_is_initialized {
        Font.begin_frame(program.ui_glyph_masks);
        build_vulkan_windowed_program_3d_ui_draw_data(program);
        if !UI_Renderer.upload(*program.ui_pipeline.glyph_atlas) return false;
    }

    frame, begin_status := begin_frame(*program.renderer);
    if begin_status == .SWAPCHAIN_OUT_OF_DATE {
        return recreate_vulkan_windowed_program_3d_swapchain_and_graphics_pipelines(program);
    }
    if begin_status != .READY return false;

    update_vulkan_windowed_program_3d_camera_matrices(program);
    if program.rendering_intent != .PBR_LIGHTMAPPED
        upload_active_vulkan_windowed_program_3d_scene_data_to_gpu(program, frame.index);

    render_lightmapped := program.rendering_intent == .PBR_LIGHTMAPPED &&
        program.pbr_lightmapped_record_proc != null &&
        vulkan_windowed_program_3d_should_render_scene_behind_current_menu(program);
    if render_lightmapped {
        if !begin_frame_command_buffer(frame) return false;
        world_to_camera := get_world_to_camera_matrix(*program.camera);
        camera_to_clip := make_world_projection_matrix(
            radians_to_turns(program.camera_vertical_field_of_view_radians),
            aspect_ratio(*program.renderer),
            program.camera_near_clip,
            program.camera_far_clip,
            depth_range = .ZERO_TO_ONE);
        for *component: camera_to_clip.coef[1] component.* *= -1.0;
        lightmapped_frame := Vulkan_Windowed_Program_3D_PBR_Lightmapped_Frame.{
            renderer = *program.renderer,
            frame = frame,
            world_to_camera = world_to_camera,
            camera_to_clip = camera_to_clip,
            camera_position = program.camera.position,
            camera_forward = get_forward(*program.camera),
            camera_right = get_right(*program.camera),
            camera_up = get_up(*program.camera),
            vertical_field_of_view_radians = program.camera_vertical_field_of_view_radians,
            near_clip = program.camera_near_clip,
            aspect_ratio = aspect_ratio(*program.renderer)
        };
        if !program.pbr_lightmapped_record_proc(
            program.pbr_lightmapped_user_data, *lightmapped_frame) return false;
        if program.ui_pipeline_is_initialized
            begin_frame_overlay_render_pass(*program.renderer, frame);
    } else {
        if !begin_frame_command_buffer_and_render_pass(*program.renderer, frame) return false;
        if vulkan_windowed_program_3d_should_render_scene_behind_current_menu(program) {
            if !record_active_vulkan_windowed_program_3d_scene_draw_commands(program, frame) return false;
        }
    }
    if program.ui_pipeline_is_initialized {
        ui_draw_buffers, ui_overlay_draw_buffers := UI.ui_get_draw_buffers();
        if !UI_Renderer.record_ui_draw_data_with_vulkan(
            *program.ui_pipeline,
            frame,
            ui_draw_buffers,
            ui_overlay_draw_buffers
        ) return false;
    }
    if render_lightmapped && !program.ui_pipeline_is_initialized {
        if !end_frame_command_buffer(frame) return false;
    } else {
        if !end_frame_render_pass_and_command_buffer(frame) return false;
    }

    end_status := end_frame(*program.renderer, frame);
    if end_status == .RECREATE_SWAPCHAIN {
        return recreate_vulkan_windowed_program_3d_swapchain_and_graphics_pipelines(program);
    }
    return end_status == .COMPLETE;
}
