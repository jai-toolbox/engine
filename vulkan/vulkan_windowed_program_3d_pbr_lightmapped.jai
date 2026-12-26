#scope_file
#scope_export

// A renderer-specific windowed program for applications whose scene is always
// PBR lightmapped. It owns the ordinary window/camera/menu/presentation stack
// but fixes the rendering intent, so configuration or the graphics menu cannot
// silently switch the application to an unrelated renderer.
Vulkan_Windowed_Program_3D_PBR_Lightmapped :: struct {
    using #as program_3d: Vulkan_Windowed_Program_3D;
}

init :: (
    program: *Vulkan_Windowed_Program_3D_PBR_Lightmapped,
    window_name: string,
    window_width: s32 = 1280,
    window_height: s32 = 720,
    ui_font_path: string = "data/fonts/inter/Inter-Regular.ttf",
    initialize_ui: bool = true
) -> success: bool {
    program.rendering_intent_is_locked = true;
    program.desired_rendering_intent = .PBR_LIGHTMAPPED;
    program.rendering_intent = .PBR_LIGHTMAPPED;
    return init(*program.program_3d,
        window_name,
        window_width,
        window_height,
        ui_font_path,
        initialize_ui);
}

set_vulkan_windowed_program_3d_pbr_lightmapped_backend :: (
    program: *Vulkan_Windowed_Program_3D_PBR_Lightmapped,
    user_data: *void,
    record_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Record_Proc,
    resize_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Resize_Proc = null,
    deinit_proc: Vulkan_Windowed_Program_3D_PBR_Lightmapped_Deinit_Proc = null
) {
    set_vulkan_windowed_program_3d_pbr_lightmapped_backend(
        *program.program_3d,
        user_data,
        record_proc,
        resize_proc,
        deinit_proc,
        activate=true);
}

per_frame_update :: (
    program: *Vulkan_Windowed_Program_3D_PBR_Lightmapped
) -> should_continue: bool {
    return per_frame_update(*program.program_3d);
}

render_scene :: (
    program: *Vulkan_Windowed_Program_3D_PBR_Lightmapped
) -> success: bool {
    return render_scene(*program.program_3d);
}

deinit :: (program: *Vulkan_Windowed_Program_3D_PBR_Lightmapped) {
    deinit(*program.program_3d);
}
