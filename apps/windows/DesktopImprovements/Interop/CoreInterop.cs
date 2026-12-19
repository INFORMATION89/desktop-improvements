using System.Runtime.InteropServices;

namespace DesktopImprovements.Interop;

/// <summary>
/// P/Invoke surface of the Rust core (crates/di-ffi). Strings are UTF-8 and
/// every returned char* is released with di_string_free.
/// </summary>
internal static class CoreInterop
{
    private const string Library = "desktop_improvements";

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_version();

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void di_string_free(IntPtr pointer);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_config_default_json();

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_config_load_json(
        [MarshalAs(UnmanagedType.LPUTF8Str)] string path);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_config_save(
        [MarshalAs(UnmanagedType.LPUTF8Str)] string path,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string configJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_focus_new(
        [MarshalAs(UnmanagedType.LPUTF8Str)] string? configJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void di_focus_free(IntPtr state);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_focus_mouse_move(
        IntPtr state, double x, double y, ulong nowMs,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string hitJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_focus_tick(
        IntPtr state, ulong nowMs,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string hitJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_focus_mouse_down(
        IntPtr state, ulong nowMs,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string hitJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void di_focus_set_focused(
        IntPtr state, [MarshalAs(UnmanagedType.LPUTF8Str)] string hitJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void di_focus_set_suppressed(
        IntPtr state, [MarshalAs(UnmanagedType.I1)] bool suppressed);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void di_focus_set_config(
        IntPtr state, [MarshalAs(UnmanagedType.LPUTF8Str)] string configJson);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern long di_focus_next_deadline(IntPtr state, ulong nowMs);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_emoji_expand(
        [MarshalAs(UnmanagedType.LPUTF8Str)] string text,
        [MarshalAs(UnmanagedType.I1)] bool symbols,
        [MarshalAs(UnmanagedType.I1)] bool gifs);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr di_browser_route(
        [MarshalAs(UnmanagedType.LPUTF8Str)] string url,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string rulesJson,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string? defaultBrowser);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern uint di_login_plan(
        [MarshalAs(UnmanagedType.I1)] bool desired,
        uint status,
        [MarshalAs(UnmanagedType.I1)] bool pathMatches);

    public static string Version() => Take(di_version());

    public static string ConfigLoadJson(string path) => Take(di_config_load_json(path));

    public static string ConfigSave(string path, string json) =>
        Take(di_config_save(path, json));

    public static IntPtr FocusNew(string? configJson) => di_focus_new(configJson);

    public static void FocusFree(IntPtr state) => di_focus_free(state);

    public static string FocusMouseMove(
        IntPtr state, double x, double y, ulong nowMs, string hitJson) =>
        Take(di_focus_mouse_move(state, x, y, nowMs, hitJson));

    public static string FocusTick(IntPtr state, ulong nowMs, string hitJson) =>
        Take(di_focus_tick(state, nowMs, hitJson));

    public static string FocusMouseDown(IntPtr state, ulong nowMs, string hitJson) =>
        Take(di_focus_mouse_down(state, nowMs, hitJson));

    public static void FocusSetFocused(IntPtr state, string hitJson) =>
        di_focus_set_focused(state, hitJson);

    public static void FocusSetSuppressed(IntPtr state, bool suppressed) =>
        di_focus_set_suppressed(state, suppressed);

    public static void FocusSetConfig(IntPtr state, string configJson) =>
        di_focus_set_config(state, configJson);

    public static long FocusNextDeadline(IntPtr state, ulong nowMs) =>
        di_focus_next_deadline(state, nowMs);

    public static string EmojiExpand(string text, bool symbols, bool gifs) =>
        Take(di_emoji_expand(text, symbols, gifs));

    public static string BrowserRoute(string url, string rulesJson, string? defaultBrowser) =>
        Take(di_browser_route(url, rulesJson, defaultBrowser));

    public static uint LoginPlan(bool desired, uint status, bool pathMatches) =>
        di_login_plan(desired, status, pathMatches);

    private static string Take(IntPtr pointer)
    {
        if (pointer == IntPtr.Zero)
        {
            return string.Empty;
        }
        try
        {
            return Marshal.PtrToStringUTF8(pointer) ?? string.Empty;
        }
        finally
        {
            di_string_free(pointer);
        }
    }
}
