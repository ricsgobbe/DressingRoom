import SwiftUI

struct SettingsView: View {
    private let appInfo = AppInfo.current

    var body: some View {
        NavigationStack {
            List {
                Section("About") {
                    LabeledContent("App", value: appInfo.name)
                    LabeledContent("Version", value: appInfo.version)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    SettingsView()
}
