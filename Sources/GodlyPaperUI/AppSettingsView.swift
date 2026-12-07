import GPCore
import ServiceManagement
import SwiftUI
import WallpaperEngine

struct AppSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PauseControllerBox.self) private var pauseBox
    @State private var loginItemStatus = SMAppService.mainApp.status
    @State private var loginItemError: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Power") {
                Picker("On battery", selection: $settings.batteryPolicy) {
                    Text("Keep playing").tag(BatteryPolicy.keepPlaying)
                    Text("Pause in Low Power Mode").tag(BatteryPolicy.pauseOnLowPowerOnly)
                    Text("Pause whenever on battery").tag(BatteryPolicy.pauseOnBattery)
                }
                Toggle("Pause when covered by windows", isOn: $settings.pauseWhenCovered)
            }
            Section("System integration") {
                Toggle("Show a still frame in Mission Control && lock screen",
                       isOn: $settings.setSystemStillFrame)
                Toggle("Launch at login", isOn: loginItemBinding)
                if loginItemStatus == .requiresApproval {
                    LabeledContent("Login item awaiting approval") {
                        Button("Open System Settings") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                }
                if let loginItemError {
                    Text(loginItemError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.shortVersion)
                Link("GodlyPaper on GitHub (GPL-3.0)",
                     destination: URL(string: "https://github.com/fsilva-it/godlypaper")!)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onChange(of: settings.batteryPolicy) { syncPolicy() }
        .onChange(of: settings.pauseWhenCovered) { syncPolicy() }
    }

    private func syncPolicy() {
        pauseBox.controller.policy = .init(
            battery: settings.batteryPolicy,
            pauseWhenCovered: settings.pauseWhenCovered
        )
    }

    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { loginItemStatus == .enabled },
            set: { enable in
                do {
                    if enable {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    loginItemError = nil
                } catch {
                    loginItemError = error.localizedDescription
                }
                loginItemStatus = SMAppService.mainApp.status
            }
        )
    }
}

/// Boxed for environment injection alongside the other stores.
@MainActor
@Observable
public final class PauseControllerBox {
    public let controller: PauseController
    public init(_ controller: PauseController) {
        self.controller = controller
    }
}

extension Bundle {
    var shortVersion: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
    }
}
