#module_parameters()(REQUESTED_RENDERER := Renderer.OPENGL) {
    Renderer :: enum {
        OPENGL;
        VULKAN;
        WEBGL;
    }
}

RENDERER :: #run resolve_renderer(REQUESTED_RENDERER);

#scope_file

resolve_renderer :: (requested: Renderer) -> Renderer {
    #if OS == .WASM {
        return .WEBGL;
    } else {
        if requested == .WEBGL return .OPENGL;
        return requested;
    }
}
