//! URL → browser routing (the Browserino behaviour).
//!
//! Rules are evaluated in order against the full URL and its host, so users can
//! write either `github.com` or `https://github.com/*`. The first matching rule
//! wins; otherwise the configured default browser is used.

use crate::matcher::matches;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BrowserRule {
    pub pattern: String,
    pub browser: String,
    pub profile: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BrowserTarget {
    /// Bundle id on macOS, executable path on Windows, or a display name.
    pub browser: String,
    /// Set when `browser` looks like a bundle identifier.
    pub bundle_id: Option<String>,
    pub profile: Option<String>,
}

/// Extract the host from a URL without pulling in a URL parser.
pub fn host_of(url: &str) -> Option<&str> {
    let rest = match url.split_once("://") {
        Some((_, rest)) => rest,
        None => {
            // Schemeless input like "example.com/path" has a host, but opaque
            // schemes like "mailto:me@example.com" do not.
            if let Some((scheme, _)) = url.split_once(':') {
                let looks_like_scheme = !scheme.is_empty()
                    && scheme
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'));
                if looks_like_scheme {
                    return None;
                }
            }
            url
        }
    };
    let rest = rest.split(['/', '?', '#']).next().unwrap_or(rest);
    let host = rest.rsplit_once('@').map(|(_, host)| host).unwrap_or(rest);
    let host = host.split_once(':').map(|(host, _)| host).unwrap_or(host);
    if host.is_empty() {
        None
    } else {
        Some(host)
    }
}

pub fn target_from(browser: &str, profile: Option<String>) -> BrowserTarget {
    let looks_like_bundle_id =
        browser.contains('.') && !browser.contains('/') && !browser.contains('\\');
    BrowserTarget {
        browser: browser.to_string(),
        bundle_id: looks_like_bundle_id.then(|| browser.to_string()),
        profile,
    }
}

pub fn route(
    url: &str,
    rules: &[BrowserRule],
    default_browser: Option<&str>,
) -> Option<BrowserTarget> {
    let host = host_of(url).unwrap_or("");
    for rule in rules {
        if matches(&rule.pattern, url) || matches(&rule.pattern, host) {
            return Some(target_from(&rule.browser, rule.profile.clone()));
        }
    }
    default_browser.map(|browser| target_from(browser, None))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rule(pattern: &str, browser: &str) -> BrowserRule {
        BrowserRule {
            pattern: pattern.into(),
            browser: browser.into(),
            profile: None,
        }
    }

    #[test]
    fn parses_hosts() {
        assert_eq!(host_of("https://github.com/a/b"), Some("github.com"));
        assert_eq!(
            host_of("http://user:pass@example.com:8080/x"),
            Some("example.com")
        );
        assert_eq!(host_of("example.com/path"), Some("example.com"));
        assert_eq!(host_of("mailto:me@example.com"), None);
    }

    #[test]
    fn first_matching_rule_wins() {
        let rules = vec![
            rule("github.com", "com.google.Chrome"),
            rule("*", "com.apple.Safari"),
        ];
        let target = route("https://github.com/openai", &rules, None).expect("target");
        assert_eq!(target.browser, "com.google.Chrome");
        assert_eq!(target.bundle_id.as_deref(), Some("com.google.Chrome"));
    }

    #[test]
    fn falls_back_to_default() {
        let target = route("https://example.com", &[], Some("com.apple.Safari")).expect("target");
        assert_eq!(target.browser, "com.apple.Safari");
    }

    #[test]
    fn no_rule_and_no_default_is_none() {
        assert_eq!(route("https://example.com", &[], None), None);
    }

    #[test]
    fn carries_profile() {
        let rules = vec![BrowserRule {
            pattern: "github.com".into(),
            browser: "com.google.Chrome".into(),
            profile: Some("Work".into()),
        }];
        let target = route("https://github.com", &rules, None).expect("target");
        assert_eq!(target.profile.as_deref(), Some("Work"));
    }
}
