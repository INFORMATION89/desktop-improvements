using Microsoft.Win32;
using DesktopImprovements.Interop;

namespace DesktopImprovements.Services;

/// <summary>
/// Launch-at-login via HKCU\...\Run, using the same desired-state plan as the
/// macOS SMAppService implementation. A stale path (app moved) is rewritten.
/// </summary>
public static class LoginItem
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string ValueName = "DesktopImprovements";

    public static string ExecutablePath => Environment.ProcessPath ?? "";

    public static (bool Registered, bool PathMatches) Query()
    {
        using var key = Registry.CurrentUser.OpenSubKey(RunKey);
        var value = key?.GetValue(ValueName) as string;
        if (string.IsNullOrWhiteSpace(value))
        {
            return (false, false);
        }
        var normalized = value.Trim().Trim('"');
        return (true, string.Equals(normalized, ExecutablePath, StringComparison.OrdinalIgnoreCase));
    }

    public static void Reconcile(bool desired)
    {
        var (registered, pathMatches) = Query();
        var status = registered ? 0u : 3u; // 0 = enabled, 3 = not found
        var action = CoreInterop.LoginPlan(desired, status, pathMatches);

        using var key = Registry.CurrentUser.CreateSubKey(RunKey);
        switch (action)
        {
            case 1: // register
            case 4: // re-register (stale path)
                key.SetValue(ValueName, $"\"{ExecutablePath}\"");
                break;
            case 2: // unregister
                key.DeleteValue(ValueName, throwOnMissingValue: false);
                break;
        }
    }
}
