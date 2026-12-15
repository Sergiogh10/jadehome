import Foundation

/// Lee la configuración inyectada por los .xcconfig (Debug → local, Release → Hostinger).
struct AppConfig: Sendable {
    let apiBaseURL: URL
    let clientKey: String

    static let current: AppConfig = {
        let info = Bundle.main.infoDictionary ?? [:]
        let scheme = info["JHApiScheme"] as? String ?? "https"
        let host = info["JHApiHost"] as? String ?? "jh-api.viajesukiyo.com"
        let key = info["JHClientKey"] as? String ?? ""
        // El valor `host` puede incluir puerto (localhost:3000).
        let url = URL(string: "\(scheme)://\(host)") ?? URL(string: "https://jh-api.viajesukiyo.com")!
        return AppConfig(apiBaseURL: url, clientKey: key)
    }()
}
