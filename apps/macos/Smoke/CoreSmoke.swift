// Standalone FFI smoke test. No SwiftUI, no Xcode required.
//
// From apps/macos:
//   swiftc -parse-as-library \
//     -import-objc-header Sources/DICore/include/DICore.h \
//     Smoke/CoreSmoke.swift ../../target/release/libdesktop_improvements.a \
//     -o /tmp/di-smoke && /tmp/di-smoke
import Foundation

@main
struct CoreSmoke {
    static func main() {
        let version = take(di_version())
        precondition(!version.isEmpty, "missing version")

        let defaultJSON = take(di_config_default_json())
        precondition(defaultJSON.contains("\"focus\""), defaultJSON)

        let expanded = ":rocket: ::check::".withCString {
            take(di_emoji_expand($0, true, false))
        }
        precondition(expanded == "🚀 ✓", "unexpected expansion: \(expanded)")

        let rules = #"[{"pattern":"github.com","browser":"com.google.Chrome","profile":null}]"#
        let target = "https://github.com/openai".withCString { url in
            rules.withCString { rulesPointer in
                take(di_browser_route(url, rulesPointer, nil))
            }
        }
        precondition(target.contains("com.google.Chrome"), target)

        let state = di_focus_new(nil)
        let hit = #"{"pid":1,"window_id":2,"bundle_id":"com.example.App","title":"Doc"}"#
        let action = hit.withCString {
            take(di_focus_mouse_move(state, 0, 0, 10, $0))
        }
        precondition(action.contains("action"), action)
        precondition(di_focus_next_deadline(state, 10) >= 0)
        di_focus_free(state)

        precondition(di_login_plan(true, 0, true) == 0)
        precondition(di_login_plan(true, 2, true) == 3)

        print("FFI smoke test passed (core \(version))")
    }

    static func take(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        defer { di_string_free(pointer) }
        return String(cString: pointer)
    }
}
