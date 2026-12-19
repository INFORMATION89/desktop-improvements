using System.Diagnostics;
using DesktopImprovements.Interop;

namespace DesktopImprovements.Services;

/// <summary>URL routing shared with the macOS Browserino-style rules.</summary>
public static class BrowserRouter
{
    public static void Open(string url, string? browserPath = null)
    {
        if (!string.IsNullOrWhiteSpace(browserPath) && File.Exists(browserPath))
        {
            Process.Start(new ProcessStartInfo(browserPath, $"\"{url}\"")
            {
                UseShellExecute = false,
            });
            return;
        }
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    /// <summary>Resolve a URL to a browser target using the Rust rule engine.</summary>
    public static string Route(string url, string rulesJson, string? defaultBrowser) =>
        CoreInterop.BrowserRoute(url, rulesJson, defaultBrowser);
}
