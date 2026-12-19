//! Emoji / symbol shortcode expansion (the Mojito behaviour).
//!
//! Supported syntaxes:
//!
//! * `:smile:`   → emoji
//! * `::check::` → text symbol
//! * `:::name:::` → gif, when the shell has an asset for it
//! * `::::shrug::::` → ASCII art
//!
//! Unknown names are left untouched.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EmojiOptions {
    pub symbols: bool,
    pub gifs: bool,
}

impl Default for EmojiOptions {
    fn default() -> Self {
        Self {
            symbols: true,
            gifs: false,
        }
    }
}

pub const EMOJI: &[(&str, &str)] = &[
    ("+1", "👍"),
    ("-1", "👎"),
    ("100", "💯"),
    ("angry", "😠"),
    ("blush", "😊"),
    ("broken_heart", "💔"),
    ("clap", "👏"),
    ("cool", "😎"),
    ("cry", "😢"),
    ("eyes", "👀"),
    ("fire", "🔥"),
    ("grin", "😁"),
    ("heart", "❤️"),
    ("heart_eyes", "😍"),
    ("joy", "😂"),
    ("laughing", "😆"),
    ("mind_blown", "🤯"),
    ("muscle", "💪"),
    ("ok_hand", "👌"),
    ("party", "🥳"),
    ("pray", "🙏"),
    ("rocket", "🚀"),
    ("sad", "🙁"),
    ("salute", "🫡"),
    ("shrug", "🤷"),
    ("skull", "💀"),
    ("sleeping", "😴"),
    ("smile", "😄"),
    ("sparkles", "✨"),
    ("star", "⭐"),
    ("sunglasses", "😎"),
    ("thinking", "🤔"),
    ("thumbsdown", "👎"),
    ("thumbsup", "👍"),
    ("tada", "🎉"),
    ("wave", "👋"),
    ("wink", "😉"),
    ("warning", "⚠️"),
    ("woman_technologist", "👩‍💻"),
    ("man_technologist", "👨‍💻"),
    ("zap", "⚡"),
    ("coffee", "☕"),
    ("bug", "🐛"),
    ("cat", "🐱"),
    ("dog", "🐶"),
    ("apple", "🍎"),
    ("pizza", "🍕"),
    ("beer", "🍺"),
    ("check", "✅"),
    ("x", "❌"),
    ("lock", "🔒"),
    ("key", "🔑"),
    ("gear", "⚙️"),
    ("terminal", "⌨️"),
    ("computer", "💻"),
    ("phone", "📱"),
    ("mail", "📧"),
    ("calendar", "📅"),
    ("pin", "📌"),
    ("book", "📚"),
    ("bulb", "💡"),
    ("memo", "📝"),
    ("hourglass", "⏳"),
    ("clock", "🕐"),
    ("globe", "🌍"),
    ("moon", "🌙"),
    ("sun", "☀️"),
    ("cloud", "☁️"),
    ("rainbow", "🌈"),
    ("snowflake", "❄️"),
];

pub const SYMBOLS: &[(&str, &str)] = &[
    ("arrow", "→"),
    ("arrow_left", "←"),
    ("arrow_up", "↑"),
    ("arrow_down", "↓"),
    ("check", "✓"),
    ("cross", "✗"),
    ("bullet", "•"),
    ("dash", "–"),
    ("emdash", "—"),
    ("ellipsis", "…"),
    ("lambda", "λ"),
    ("infinity", "∞"),
    ("pi", "π"),
    ("sum", "∑"),
    ("delta", "Δ"),
    ("copyright", "©"),
    ("registered", "®"),
    ("trademark", "™"),
    ("section", "§"),
    ("degree", "°"),
    ("plusminus", "±"),
    ("times", "×"),
    ("divide", "÷"),
    ("le", "≤"),
    ("ge", "≥"),
    ("ne", "≠"),
    ("approx", "≈"),
];

/// Gif shortcodes have no bundled assets in the core; the shell may register
/// its own table. Unknown `:::name:::` tokens are preserved.
pub const GIFS: &[(&str, &str)] = &[];

/// ASCII art, written as `::::name::::`.
pub const ASCII: &[(&str, &str)] = &[
    ("shrug", r"¯\_(ツ)_/¯"),
    ("flip", "(╯°□°)╯︵ ┻━┻"),
    ("table", "┬─┬ノ( º _ ºノ)"),
    ("lenny", "( ͡° ͜ʖ ͡°)"),
    ("bear", "ʕ•ᴥ•ʔ"),
    ("happy", "(＾▽＾)"),
    ("sad", "(╥﹏╥)"),
    ("cry", "(ಥ﹏ಥ)"),
    ("sparkle", "(✨_✨)"),
    ("cat", "(=^･ω･^=)"),
    ("wave", "( ´ ▽ ` )ﾉ"),
    ("dance", "⌐■_■"),
];

pub fn expand(input: &str, options: EmojiOptions) -> String {
    expand_with(input, options, EMOJI, SYMBOLS, GIFS, ASCII)
}

fn expand_with(
    input: &str,
    options: EmojiOptions,
    emoji: &'static [(&'static str, &'static str)],
    symbols: &'static [(&'static str, &'static str)],
    gifs: &'static [(&'static str, &'static str)],
    ascii: &'static [(&'static str, &'static str)],
) -> String {
    let chars: Vec<char> = input.chars().collect();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;

    while i < chars.len() {
        if chars[i] != ':' {
            out.push(chars[i]);
            i += 1;
            continue;
        }

        let mut open = 0;
        while i + open < chars.len() && chars[i + open] == ':' {
            open += 1;
        }
        let name_start = i + open;

        let mut j = name_start;
        let mut closing: Option<(usize, usize)> = None;
        while j < chars.len() {
            if chars[j] == ':' {
                let mut run = 0;
                while j + run < chars.len() && chars[j + run] == ':' {
                    run += 1;
                }
                if run == open && j > name_start {
                    closing = Some((j, run));
                    break;
                }
                j += run;
            } else {
                j += 1;
            }
        }

        if let Some((name_end, close)) = closing {
            let name: String = chars[name_start..name_end].iter().collect();
            if valid_name(&name) {
                let replacement = match open {
                    1 => lookup(&name, emoji),
                    2 if options.symbols => lookup(&name, symbols),
                    3 if options.gifs => lookup(&name, gifs),
                    4 => lookup(&name, ascii),
                    _ => None,
                };
                if let Some(value) = replacement {
                    out.push_str(value);
                    i = name_end + close;
                    continue;
                }
            }
        }

        out.push(':');
        i += 1;
    }

    out
}

fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 32
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '+' | '.'))
}

fn lookup(name: &str, table: &'static [(&'static str, &'static str)]) -> Option<&'static str> {
    table
        .iter()
        .find(|(key, _)| key.eq_ignore_ascii_case(name))
        .map(|(_, value)| *value)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn opts() -> EmojiOptions {
        EmojiOptions {
            symbols: true,
            gifs: false,
        }
    }

    #[test]
    fn expands_emoji() {
        assert_eq!(expand("hello :wave: world", opts()), "hello 👋 world");
    }

    #[test]
    fn expands_multiple() {
        assert_eq!(expand(":rocket: :tada:", opts()), "🚀 🎉");
    }

    #[test]
    fn expands_symbols_only_when_enabled() {
        assert_eq!(expand("::check::", opts()), "✓");
        let no_symbols = EmojiOptions {
            symbols: false,
            gifs: false,
        };
        assert_eq!(expand("::check::", no_symbols), "::check::");
    }

    #[test]
    fn leaves_unknown_shortcodes_alone() {
        assert_eq!(expand(":not_a_real_emoji:", opts()), ":not_a_real_emoji:");
        assert_eq!(expand("https://example.com", opts()), "https://example.com");
    }

    #[test]
    fn gifs_are_opt_in() {
        assert_eq!(expand(":::party:::", opts()), ":::party:::");
    }

    #[test]
    fn expands_ascii_art() {
        assert_eq!(expand("::::shrug::::", opts()), r"¯\_(ツ)_/¯");
        assert_eq!(expand("::::bear::::", opts()), "ʕ•ᴥ•ʔ");
    }

    #[test]
    fn does_not_cross_whitespace_into_a_match() {
        // The `:hello world:` span contains a space, so it is not a shortcode.
        assert_eq!(expand(":hello world:", opts()), ":hello world:");
    }
}
