// Native window decorations and window-manager actions for X11.
#scope_file
#import "Basic";
#import "Math";
WC :: #import "Window_Creation";
#if OS == .LINUX {
X :: #import "X11";
// Client-side decorations are opt-in per window. The window manager retains
// control of placement, snapping, resize constraints and restore geometry.
#scope_export
X11_Frame :: struct {
    state, horizontal, vertical, fullscreen, moveresize: X.Atom;
}

x11_enable_client_frame :: (window: WC.Window_Type) -> X11_Frame {
    d := X.x_global_display;
    atom :: (name: string) -> X.Atom { return X.XInternAtom(X.x_global_display, name.data, X.False); }
    motif := atom("_MOTIF_WM_HINTS");
    // Xlib expects native longs for format-32 property data.
    hints: [5] s64 = .[2, 0, 0, 0, 0];
    X.XChangeProperty(d, window, motif, motif, 32, X.PropModeReplace, cast(*u8) hints.data, 5);
    X.XFlush(d);
    return .{atom("_NET_WM_STATE"), atom("_NET_WM_STATE_MAXIMIZED_HORZ"),
             atom("_NET_WM_STATE_MAXIMIZED_VERT"), atom("_NET_WM_STATE_FULLSCREEN"), atom("_NET_WM_MOVERESIZE")};
}

x11_frame_state :: (window: WC.Window_Type, frame: X11_Frame) -> (maximized: bool, fullscreen: bool) {
    kind: X.Atom;
    format: s32;
    count, remaining: u64;
    bytes: *u8;
    status := X.XGetWindowProperty(X.x_global_display, window, frame.state, 0, 256, X.False,
        X.XA_ATOM, *kind, *format, *count, *remaining, *bytes);
    defer if bytes X.XFree(bytes);
    if status != 0 || !bytes || format != 32 || kind != X.XA_ATOM return false, false;
    horizontal, vertical, fullscreen := false, false, false;
    atoms := cast(*X.Atom) bytes;
    for i: 0..cast(int)count-1 {
        if atoms[i] == frame.horizontal horizontal = true;
        if atoms[i] == frame.vertical vertical = true;
        if atoms[i] == frame.fullscreen fullscreen = true;
    }
    return horizontal && vertical, fullscreen;
}

x11_minimize :: (window: WC.Window_Type) {
    d := X.x_global_display;
    X.XIconifyWindow(d, window, X.XDefaultScreen(d));
    X.XFlush(d);
}

x11_toggle_maximize :: (window: WC.Window_Type, frame: X11_Frame) {
    x11_frame_request(window, frame.state, .[2, xx frame.horizontal, xx frame.vertical, 1, 0]);
}

// EWMH directions 0..7 start at the top left and proceed clockwise. 8 moves.
x11_begin_move_resize :: (window: WC.Window_Type, frame: X11_Frame, direction: int) -> bool {
    root, child: X.Window;
    x, y, local_x, local_y: s32;
    mask: u32;
    d := X.x_global_display;
    if direction < 0 || direction > 8 return false;
    if !X.XQueryPointer(d, window, *root, *child, *x, *y, *local_x, *local_y, *mask) return false;
    if (mask & X.Button1Mask) == 0 return false;
    X.XUngrabPointer(d, 0);
    x11_frame_request(window, frame.moveresize, .[x, y, direction, 1, 1]);
    return true;
}

x11_resize_cursor :: (window: WC.Window_Type, direction: int) {
    d := X.x_global_display;
    if direction < 0 || direction >= 8 {
        X.XUndefineCursor(d, window);
        return;
    }
    // X11 cursorfont.h corners and sides in _NET_WM_MOVERESIZE order.
    shapes := u32.[134, 138, 136, 96, 14, 16, 12, 70];
    cursor := X.XCreateFontCursor(d, shapes[direction]);
    if cursor {
        X.XDefineCursor(d, window, cursor);
        X.XFreeCursor(d, cursor);
    }
}

x11_client_scale :: () -> float32 {
    // Desktop Xft preference in logical DPI. Some XWayland hosts instead
    // scale the complete surface and leave this resource at 96.
    value := X.XGetDefault(X.x_global_display, "Xft", "dpi");
    if !value return 1;
    dpi: int;
    for i: 0..3 {
        if value[i] < #char "0" || value[i] > #char "9" break;
        dpi = dpi * 10 + value[i] - #char "0";
    }
    return clamp(cast(float32)dpi / 96.0, 1.0, 3.0);
}

#scope_module
x11_frame_request :: (window: WC.Window_Type, message: X.Atom, values: [5] s64) {
    d := X.x_global_display;
    event: X.XEvent;
    event.type = X.ClientMessage;
    event.xclient.window = window;
    event.xclient.message_type = message;
    event.xclient.format = 32;
    event.xclient.data.l = values;
    X.XSendEvent(d, X.XDefaultRootWindow(d), X.False, X.SubstructureRedirectMask | X.SubstructureNotifyMask, *event);
    X.XFlush(d);
}

}
