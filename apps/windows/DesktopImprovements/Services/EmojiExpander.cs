using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace DesktopImprovements.Services;

/// <summary>
/// Global `:shortcode:` expansion through a low-level keyboard hook. Typed text
/// is buffered; when a complete token appears it is replaced with the expanded
/// emoji via SendInput. Synthetic input is tagged so the hook ignores it.
/// </summary>
public sealed class EmojiExpander : IDisposable
{
    private const int WH_KEYBOARD_LL = 13;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_SYSKEYDOWN = 0x0104;
    private const uint VK_BACK = 0x08;
    private const uint KEYEVENTF_KEYUP = 0x0002;
    private const uint KEYEVENTF_UNICODE = 0x0004;
    private const nint Marker = 0x4449454D; // "DIEM"

    private delegate nint HookProc(int code, nint wParam, nint lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct KbdLlHookStruct
    {
        public uint VkCode;
        public uint ScanCode;
        public uint Flags;
        public uint Time;
        public nint ExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Input
    {
        public uint Type;
        public InputUnion Data;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion
    {
        [FieldOffset(0)] public KeyboardInput Keyboard;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KeyboardInput
    {
        public ushort VirtualKey;
        public ushort ScanCode;
        public uint Flags;
        public uint Time;
        public nint ExtraInfo;
    }

    [DllImport("user32.dll")]
    private static extern nint SetWindowsHookEx(int idHook, HookProc callback, nint module, uint threadId);

    [DllImport("user32.dll")]
    private static extern bool UnhookWindowsHookEx(nint hook);

    [DllImport("user32.dll")]
    private static extern nint CallNextHookEx(nint hook, int code, nint wParam, nint lParam);

    [DllImport("user32.dll")]
    private static extern uint SendInput(uint count, Input[] inputs, int size);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int ToUnicodeEx(
        uint virtualKey, uint scanCode, byte[] keyState,
        [Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder buffer,
        int bufferSize, uint flags, nint layout);

    [DllImport("user32.dll")]
    private static extern bool GetKeyboardState(byte[] keyState);

    [DllImport("user32.dll")]
    private static extern nint GetKeyboardLayout(uint threadId);

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    private static extern nint GetModuleHandle(string? moduleName);

    private readonly HookProc _callback;
    private readonly Func<string, string> _expand;
    private readonly Func<bool> _enabled;
    private readonly StringBuilder _buffer = new();
    private nint _hook;

    public EmojiExpander(Func<string, string> expand, Func<bool> enabled)
    {
        _expand = expand;
        _enabled = enabled;
        _callback = Hook;
        _hook = SetWindowsHookEx(WH_KEYBOARD_LL, _callback, GetModuleHandle(null), 0);
    }

    public bool IsActive => _hook != 0;

    private nint Hook(int code, nint wParam, nint lParam)
    {
        if (code < 0 || !_enabled())
        {
            return CallNextHookEx(_hook, code, wParam, lParam);
        }

        if (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN)
        {
            var data = Marshal.PtrToStructure<KbdLlHookStruct>(lParam);
            if (data.ExtraInfo == Marker)
            {
                return CallNextHookEx(_hook, code, wParam, lParam);
            }

            var typed = ToText(data.VkCode, data.ScanCode);
            if (!string.IsNullOrEmpty(typed))
            {
                _buffer.Append(typed);
                if (_buffer.Length > 64)
                {
                    _buffer.Remove(0, _buffer.Length - 64);
                }
                if (typed == ":")
                {
                    ExpandIfPossible();
                }
            }
        }
        return CallNextHookEx(_hook, code, wParam, lParam);
    }

    private static string ToText(uint virtualKey, uint scanCode)
    {
        var keyState = new byte[256];
        if (!GetKeyboardState(keyState))
        {
            return string.Empty;
        }
        var buffer = new StringBuilder(8);
        var written = ToUnicodeEx(
            virtualKey, scanCode, keyState, buffer, buffer.Capacity, 0,
            GetKeyboardLayout(GetCurrentThreadId()));
        return written > 0 ? buffer.ToString(0, written) : string.Empty;
    }

    private void ExpandIfPossible()
    {
        var text = _buffer.ToString();
        var match = Regex.Match(text, @":[A-Za-z0-9_+\-.]+:$");
        if (!match.Success)
        {
            return;
        }

        var token = match.Value;
        var expanded = _expand(token);
        if (expanded == token)
        {
            return;
        }

        SendBackspaces(token.Length);
        SendUnicode(expanded);
        _buffer.Remove(match.Index, match.Length);
    }

    private static void SendBackspaces(int count)
    {
        var inputs = new Input[count * 2];
        for (var i = 0; i < count; i++)
        {
            inputs[i * 2] = Key(VK_BACK, 0, 0);
            inputs[i * 2 + 1] = Key(VK_BACK, 0, KEYEVENTF_KEYUP);
        }
        SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Input>());
    }

    private static void SendUnicode(string text)
    {
        var units = text.ToCharArray();
        var inputs = new Input[units.Length * 2];
        for (var i = 0; i < units.Length; i++)
        {
            inputs[i * 2] = Key(0, units[i], KEYEVENTF_UNICODE);
            inputs[i * 2 + 1] = Key(0, units[i], KEYEVENTF_UNICODE | KEYEVENTF_KEYUP);
        }
        SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Input>());
    }

    private static Input Key(ushort virtualKey, char scanCode, uint flags) => new()
    {
        Type = 1, // INPUT_KEYBOARD
        Data = new InputUnion
        {
            Keyboard = new KeyboardInput
            {
                VirtualKey = virtualKey,
                ScanCode = scanCode,
                Flags = flags,
                ExtraInfo = Marker,
            },
        },
    };

    public void Dispose()
    {
        if (_hook != 0)
        {
            UnhookWindowsHookEx(_hook);
            _hook = 0;
        }
    }
}
