#scope_module
#import "Basic";
#import "Math";
#import "Vulkan";
#import "tbx/math";
#import "tbx/vulkan";

Font :: #import "tbx/font";
UI_Renderer :: #import "tbx/ui/rendering";
Rendering :: #import "tbx/engine/renderer";
#assert(Rendering.RENDERER == .VULKAN);

#scope_export
#load "../../movement/god_mode.jai";
#load "vulkan_windowed_program_3d.jai";
#load "vulkan_windowed_program_3d_pbr_lightmapped.jai";
