using System.Diagnostics;
using System.Text.Json;
using DesktopImprovements.Interop;
using DesktopImprovements.Models;
using DesktopImprovements.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;

namespace DesktopImprovements;

public sealed partial class MainWindow : Window
{
    private readonly string _configPath;
    private readonly FocusEngine _focus;
    private readonly EmojiExpander _emoji;
    private AppConfig _config;
    private bool _loading = true;

    public MainWindow()
    {
        InitializeComponent();

        _configPath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "DesktopImprovements",
            "config.toml");
        _config = AppConfig.Load(_configPath);

        _focus = new FocusEngine(
            JsonSerializer.Serialize(_config.Focus, AppConfig.JsonOptions));
        _emoji = new EmojiExpander(
            token => CoreInterop.EmojiExpand(
                token, _config.Emoji.Symbols, _config.Emoji.Gifs),
            () => _config.Emoji.Enabled);

        LoadIntoUi();
        LoginItem.Reconcile(_config.Login.LaunchAtLogin);
        _loading = false;

        UpdateStatus();
        AppWindow.Resize(new Windows.Graphics.SizeInt32(780, 640));
        Closed += (_, _) =>
        {
            _focus.Dispose();
            _emoji.Dispose();
        };
    }

    // MARK: - UI <-> config

    private void LoadIntoUi()
    {
        _loading = true;
        FocusEnabled.IsOn = _config.Focus.Enabled;
        RequireMouseStop.IsOn = _config.Focus.RequireMouseStop;
        RaiseWindow.IsOn = _config.Focus.RaiseWindow;
        FocusWindow.IsOn = _config.Focus.FocusWindow;
        ClickToFocus.IsOn = _config.Focus.ClickToFocus;
        SettleSlider.Value = _config.Focus.SettleMs;
        DelaySlider.Value = _config.Focus.DelayMs;
        CooldownSlider.Value = _config.Focus.CooldownMs;
        IgnoreApps.Text = string.Join('\n', _config.Focus.IgnoreApps);

        BrowserEnabled.IsOn = _config.Browser.Enabled;
        DefaultBrowser.Text = _config.Browser.DefaultBrowser ?? "";

        EmojiEnabled.IsOn = _config.Emoji.Enabled;
        EmojiSymbols.IsOn = _config.Emoji.Symbols;
        EmojiGifs.IsOn = _config.Emoji.Gifs;

        LaunchAtLogin.IsOn = _config.Login.LaunchAtLogin;

        RefreshRules();
        UpdateSliders();
        UpdateEmojiPreview();
    }

    private void ApplyFromUi()
    {
        if (_loading)
        {
            return;
        }

        _config.Focus.Enabled = FocusEnabled.IsOn;
        _config.Focus.RequireMouseStop = RequireMouseStop.IsOn;
        _config.Focus.RaiseWindow = RaiseWindow.IsOn;
        _config.Focus.FocusWindow = FocusWindow.IsOn;
        _config.Focus.ClickToFocus = ClickToFocus.IsOn;
        _config.Focus.SettleMs = (ulong)SettleSlider.Value;
        _config.Focus.DelayMs = (ulong)DelaySlider.Value;
        _config.Focus.CooldownMs = (ulong)CooldownSlider.Value;
        _config.Focus.IgnoreApps = IgnoreApps.Text
            .Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .ToList();

        _config.Browser.Enabled = BrowserEnabled.IsOn;
        _config.Browser.DefaultBrowser = string.IsNullOrWhiteSpace(DefaultBrowser.Text)
            ? null
            : DefaultBrowser.Text.Trim();

        _config.Emoji.Enabled = EmojiEnabled.IsOn;
        _config.Emoji.Symbols = EmojiSymbols.IsOn;
        _config.Emoji.Gifs = EmojiGifs.IsOn;

        _config.Login.LaunchAtLogin = LaunchAtLogin.IsOn;

        _config.Save(_configPath);
        _focus.Apply(JsonSerializer.Serialize(_config.Focus, AppConfig.JsonOptions));
        LoginItem.Reconcile(_config.Login.LaunchAtLogin);
        UpdateStatus();
    }

    private void UpdateSliders()
    {
        SettleValue.Text = $"{SettleSlider.Value:0} ms";
        DelayValue.Text = $"{DelaySlider.Value:0} ms";
        CooldownValue.Text = $"{CooldownSlider.Value:0} ms";
    }

    private void UpdateStatus()
    {
        FocusStatus.Text = _focus.IsRunning
            ? "Focus engine: running on a 16 ms dispatcher timer"
            : "Focus engine: stopped";

        var (registered, pathMatches) = LoginItem.Query();
        LoginStatus.Text = !registered
            ? "Not registered to launch at login"
            : pathMatches
                ? "Registered to launch at login"
                : "Registered, but points at an old path (it will be repaired)";

        VersionText.Text = $"Core {CoreInterop.Version()}";
        ConfigPathText.Text = _configPath;
    }

    private void RefreshRules()
    {
        RulesList.ItemsSource = _config.Browser.Rules
            .Select(rule => string.IsNullOrEmpty(rule.Profile)
                ? $"{rule.Pattern}  ->  {rule.Browser}"
                : $"{rule.Pattern}  ->  {rule.Browser} ({rule.Profile})")
            .ToList();
    }

    private void UpdateEmojiPreview()
    {
        EmojiPreview.Text = CoreInterop.EmojiExpand(
            EmojiSample.Text ?? "",
            _config.Emoji.Symbols,
            _config.Emoji.Gifs);
    }

    // MARK: - Event handlers

    private void OnSettingChanged(object sender, RoutedEventArgs e) => ApplyFromUi();

    private void OnSliderChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        UpdateSliders();
        ApplyFromUi();
    }

    private void OnTextChanged(object sender, TextChangedEventArgs e) => ApplyFromUi();

    private void OnEmojiSampleChanged(object sender, TextChangedEventArgs e) => UpdateEmojiPreview();

    private void OnAddRule(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(RulePattern.Text) ||
            string.IsNullOrWhiteSpace(RuleBrowser.Text))
        {
            return;
        }
        _config.Browser.Rules.Add(new BrowserRule
        {
            Pattern = RulePattern.Text.Trim(),
            Browser = RuleBrowser.Text.Trim(),
            Profile = string.IsNullOrWhiteSpace(RuleProfile.Text)
                ? null
                : RuleProfile.Text.Trim(),
        });
        RulePattern.Text = "";
        RuleBrowser.Text = "";
        RuleProfile.Text = "";
        ApplyFromUi();
        RefreshRules();
    }

    private void OnClearRules(object sender, RoutedEventArgs e)
    {
        _config.Browser.Rules.Clear();
        ApplyFromUi();
        RefreshRules();
    }

    private void OnOpenTestUrl(object sender, RoutedEventArgs e)
    {
        var target = BrowserRouter.RouteTarget(
            TestUrl.Text, _config.Browser.Rules, _config.Browser.DefaultBrowser);
        BrowserRouter.Open(
            TestUrl.Text,
            target?.Browser ?? _config.Browser.DefaultBrowser,
            target?.Profile);
    }

    private async void OnExpandClipboard(object sender, RoutedEventArgs e)
    {
        var clipboard = Windows.ApplicationModel.DataTransfer.Clipboard.GetContent();
        if (!clipboard.Contains(Windows.ApplicationModel.DataTransfer.StandardDataFormats.Text))
        {
            return;
        }
        var text = await clipboard.GetTextAsync();
        var expanded = CoreInterop.EmojiExpand(
            text, _config.Emoji.Symbols, _config.Emoji.Gifs);

        var package = new Windows.ApplicationModel.DataTransfer.DataPackage();
        package.SetText(expanded);
        Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(package);
    }

    private void OnOpenStartupSettings(object sender, RoutedEventArgs e)
    {
        Process.Start(new ProcessStartInfo("ms-settings:startupapps")
        {
            UseShellExecute = true,
        });
    }
}
