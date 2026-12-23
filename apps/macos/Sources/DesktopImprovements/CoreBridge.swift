import Foundation
import DICore

// Thin Swift wrapper around the Rust C ABI. All owned strings are released with
// di_string_free before they leave this file.

func takeString(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
    guard let pointer else { return "" }
    defer { di_string_free(pointer) }
    return String(cString: pointer)
}

private func withOptionalCString<R>(
    _ value: String?,
    _ body: (UnsafePointer<CChar>?) -> R
) -> R {
    if let value {
        return value.withCString { body($0) }
    }
    return body(nil)
}

struct ConfigLoadResult: Decodable {
    let ok: Bool
    let path: String?
    let config: AppConfig?
    let error: String?
}

struct BrowserTarget: Decodable, Equatable {
    let browser: String
    let bundleId: String?
    let profile: String?
}

struct SolarTimes: Decodable {
    let sunrise: Int
    let sunset: Int
}

struct BagStep: Decodable {
    let path: String
    let bag: [String]
}

enum Core {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    static var version: String { takeString(di_version()) }

    static func loadConfig(path: String) -> ConfigLoadResult {
        let raw = path.withCString { takeString(di_config_load_json($0)) }
        guard let data = raw.data(using: .utf8),
              let result = try? decoder.decode(ConfigLoadResult.self, from: data)
        else {
            return ConfigLoadResult(
                ok: false,
                path: path,
                config: nil,
                error: "The core returned an unreadable config response."
            )
        }
        return result
    }

    static func saveConfig(_ config: AppConfig, path: String) -> String? {
        guard let data = try? encoder.encode(config),
              let json = String(data: data, encoding: .utf8)
        else {
            return "Could not encode the configuration."
        }
        let raw = path.withCString { pathPointer in
            json.withCString { jsonPointer in
                takeString(di_config_save(pathPointer, jsonPointer))
            }
        }
        struct SaveResult: Decodable {
            let ok: Bool
            let error: String?
        }
        if let data = raw.data(using: .utf8),
           let result = try? decoder.decode(SaveResult.self, from: data) {
            return result.ok ? nil : (result.error ?? "Unknown save error.")
        }
        return raw
    }

    static func expandEmoji(_ text: String, symbols: Bool, gifs: Bool) -> String {
        text.withCString { takeString(di_emoji_expand($0, symbols, gifs)) }
    }

    static func routeBrowser(
        url: String,
        rules: [BrowserRuleSettings],
        defaultBrowser: String?
    ) -> BrowserTarget? {
        guard let data = try? encoder.encode(rules),
              let rulesJSON = String(data: data, encoding: .utf8)
        else { return nil }

        let raw = url.withCString { urlPointer in
            rulesJSON.withCString { rulesPointer in
                withOptionalCString(defaultBrowser) { defaultPointer in
                    takeString(di_browser_route(urlPointer, rulesPointer, defaultPointer))
                }
            }
        }
        guard raw != "null", let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(BrowserTarget.self, from: data)
    }

    static func loginPlan(
        desired: Bool,
        status: LoginItemManager.Status,
        pathMatches: Bool
    ) -> LoginItemManager.Action {
        LoginItemManager.Action(code: di_login_plan(desired, status.code, pathMatches))
    }

    static func solarTimes(
        latitude: Double,
        longitude: Double,
        dayOfYear: UInt32,
        utcOffsetMinutes: Int32
    ) -> SolarTimes? {
        let raw = takeString(
            di_solar_times(latitude, longitude, dayOfYear, utcOffsetMinutes)
        )
        guard raw != "null", let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(SolarTimes.self, from: data)
    }

    static func bagNext(
        files: [String],
        bag: [String],
        last: String?,
        seed: UInt64
    ) -> BagStep? {
        guard let filesData = try? encoder.encode(files),
              let bagData = try? encoder.encode(bag),
              let filesJSON = String(data: filesData, encoding: .utf8),
              let bagJSON = String(data: bagData, encoding: .utf8)
        else { return nil }

        let raw = filesJSON.withCString { filesPointer in
            bagJSON.withCString { bagPointer in
                withOptionalCString(last) { lastPointer in
                    takeString(
                        di_wallpaper_bag_next(filesPointer, bagPointer, lastPointer, seed)
                    )
                }
            }
        }
        guard raw != "null", let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(BagStep.self, from: data)
    }

    private static func decodeConfig(_ text: String) -> AppConfig? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? decoder.decode(AppConfig.self, from: data)
    }
}
