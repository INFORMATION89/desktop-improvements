//! Tiny case-insensitive matcher used for app/window ignore lists and URL rules.
//!
//! Patterns support `*` (any sequence) and `?` (any single character). A pattern
//! without wildcards is treated as a substring, which is what users expect when
//! they type `Slack` or `github.com` into a list.

/// Glob match with `*` and `?`, case-insensitive, anchored at both ends.
pub fn glob_match(pattern: &str, text: &str) -> bool {
    let pattern: Vec<char> = pattern.to_lowercase().chars().collect();
    let text: Vec<char> = text.to_lowercase().chars().collect();

    let (mut p, mut t) = (0usize, 0usize);
    let mut star: Option<usize> = None;
    let mut star_text = 0usize;

    while t < text.len() {
        if p < pattern.len() && (pattern[p] == '?' || pattern[p] == text[t]) {
            p += 1;
            t += 1;
        } else if p < pattern.len() && pattern[p] == '*' {
            star = Some(p);
            star_text = t;
            p += 1;
        } else if let Some(star_pos) = star {
            p = star_pos + 1;
            star_text += 1;
            t = star_text;
        } else {
            return false;
        }
    }

    while p < pattern.len() && pattern[p] == '*' {
        p += 1;
    }
    p == pattern.len()
}

/// User-facing match: glob when the pattern has wildcards, substring otherwise.
pub fn matches(pattern: &str, text: &str) -> bool {
    if pattern.contains('*') || pattern.contains('?') {
        glob_match(pattern, text)
    } else {
        text.to_lowercase().contains(&pattern.to_lowercase())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn globs() {
        assert!(glob_match("com.apple.*", "com.apple.Safari"));
        assert!(glob_match("*github.com*", "https://github.com/foo/bar"));
        assert!(glob_match("Slack", "slack"));
        assert!(glob_match("?erminal", "Terminal"));
        assert!(!glob_match("com.apple.*", "com.google.Chrome"));
    }

    #[test]
    fn plain_patterns_are_substrings() {
        assert!(matches("Slack", "com.tinyspeck.slackmacgap"));
        assert!(matches("github.com", "https://github.com/openai"));
        assert!(!matches("gitlab.com", "https://github.com/openai"));
    }
}
