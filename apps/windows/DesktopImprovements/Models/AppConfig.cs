using System.Text.Json;
using DesktopImprovements.Interop;

namespace DesktopImprovements.Models;

/// <summary>
/// Mirrors di_core::config::Config. System.Text.Json's snake_case policy maps
/// DelayMs to delay_ms, so the same TOML/JSON schema is shared with macOS.
/// </summary>
public sealed class AppConfig
{
    public static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        PropertyNameCaseInsensitive = true,
        WriteIndented = false,
    };

    public FocusConfig Focus { get; set; } = new();
    public BrowserConfig Browser { get; set; } = new();
    public EmojiConfig Emoji { get; set; } = new();
    public LoginConfig Login { get; set; } = new();

    public static AppConfig Load(string path)
    {
        var raw = CoreInterop.ConfigLoadJson(path);
        try
        {
            using var document = JsonDocument.Parse(raw);
            if (document.RootElement.TryGetProperty("config", out var config))
            {
                return config.Deserialize<AppConfig>(JsonOptions) ?? new AppConfig();
            }
        }
        catch (JsonException)
        {
            // Fall through to defaults; the UI still works.
        }
        return new AppConfig();
    }

    public void Save(string path)
    {
        CoreInterop.ConfigSave(path, JsonSerializer.Serialize(this, JsonOptions));
    }
}

public sealed class FocusConfig
{
    public bool Enabled { get; set; } = true;
    public ulong DelayMs { get; set; }
    public ulong SettleMs { get; set; } = 16;
    public ulong CooldownMs { get; set; } = 120;
    public bool RequireMouseStop { get; set; } = true;
    public bool ClickToFocus { get; set; }
    public double MouseDelta { get; set; }
    public List<string> IgnoreApps { get; set; } = new();
    public List<string> IgnoreTitles { get; set; } = new();
    public List<string> StayFocusedBundleIds { get; set; } = new();
    public double WarpX { get; set; }
    public double WarpY { get; set; }
    public bool RaiseWindow { get; set; } = true;
    public bool FocusWindow { get; set; } = true;
}

public sealed class BrowserConfig
{
    public bool Enabled { get; set; } = true;
    public string? DefaultBrowser { get; set; }
    public bool ShowPicker { get; set; } = true;
    public List<BrowserRule> Rules { get; set; } = new();
}

public sealed class BrowserRule
{
    public string Pattern { get; set; } = "";
    public string Browser { get; set; } = "";
    public string? Profile { get; set; }
}

public sealed class EmojiConfig
{
    public bool Enabled { get; set; } = true;
    public bool Symbols { get; set; } = true;
    public bool Gifs { get; set; }
}

public sealed class LoginConfig
{
    public bool LaunchAtLogin { get; set; }
}
