using System.Diagnostics;
using System.Text.Json;
using DesktopImprovements.Interop;
using DesktopImprovements.Models;

namespace DesktopImprovements.Services;

public sealed record BrowserTarget(string Browser, string? BundleId, string? Profile);

/// <summary>URL routing shared with the macOS Browserino-style rules.</summary>
public static class BrowserRouter
{
    public static void Open(string url, string? browserPath = null, string? profile = null)
    {
        if (!string.IsNullOrWhiteSpace(browserPath) && File.Exists(browserPath))
        {
            var arguments = string.IsNullOrWhiteSpace(profile)
                ? $"\"{url}\""
                : $"--profile-directory=\"{profile}\" --new-window \"{url}\"";
            Process.Start(new ProcessStartInfo(browserPath, arguments)
            {
                UseShellExecute = false,
            });
            return;
        }
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    /// <summary>Resolve a URL to a browser target using the Rust rule engine.</summary>
    public static BrowserTarget? RouteTarget(
        string url,
        IEnumerable<BrowserRule> rules,
        string? defaultBrowser)
    {
        var rulesJson = JsonSerializer.Serialize(rules, AppConfig.JsonOptions);
        var targetJson = CoreInterop.BrowserRoute(url, rulesJson, defaultBrowser);
        if (targetJson == "null")
        {
            return null;
        }
        return JsonSerializer.Deserialize<BrowserTarget>(targetJson, AppConfig.JsonOptions);
    }
}
