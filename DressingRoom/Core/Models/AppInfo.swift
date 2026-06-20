import Foundation

struct AppInfo {
    let name: String
    let version: String

    static let current: AppInfo = {
        let dict = Bundle.main.infoDictionary
        return AppInfo(
            name: dict?["CFBundleName"] as? String ?? "DressingRoom",
            version: dict?["CFBundleShortVersionString"] as? String ?? "1.0"
        )
    }()
}
