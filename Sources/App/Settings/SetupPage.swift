import ApplicationServices
import Common
import Scripting
import SwiftUI

/// The permissions, a starter config when there is none, and the Start button that lets wm manage windows the first time.
@MainActor
final class SetupModel: ObservableObject {
    @Published private(set) var trusted = false
    @Published private(set) var recording = false
    @Published private(set) var hasConfig = false
    /// `true` until the first Start, which is what lets wm manage windows.
    @Published private(set) var isGated = false
    @Published private(set) var failure: String?

    private let context: SettingsContext
    private let dragPanel = PermissionDragPanel()
    var configPath: String { context.configURL.path }

    init(_ context: SettingsContext) {
        self.context = context
        refresh()
    }

    func refresh() {
        trusted = AXIsProcessTrusted()
        recording = CGPreflightScreenCaptureAccess()
        hasConfig = FileManager.default.fileExists(atPath: configPath)
        isGated = !Onboarding.isDone()
    }

    /// The status follows what the user does in System Settings, for as long as the page is open.
    func watch() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: .seconds(1))
        }
        dragPanel.close()
    }

    func grantAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openSettingsUnless("Privacy_Accessibility", permission: "Accessibility") { AXIsProcessTrusted() }
    }

    func grantScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openSettingsUnless("Privacy_ScreenCapture", permission: "Screen Recording") { CGPreflightScreenCaptureAccess() }
    }

    /// macOS shows its permission prompt once for each app signature. After that, or when the prompt hides behind the
    /// window, the button would do nothing. So a pane of System Settings opens when the permission is still missing, with a
    /// panel to drag the wm icon into its list.
    private func openSettingsUnless(_ pane: String, permission: String, granted: @escaping @MainActor () -> Bool) {
        Task { [dragPanel] in
            try? await Task.sleep(for: .seconds(1))
            guard !granted(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
            NSWorkspace.shared.open(url)
            dragPanel.show(permission: permission, granted: granted)
        }
    }

    func writeConfig(_ template: InitTemplate, mod: String) {
        do {
            _ = try writeInitFiles(initFiles(template, mod: mod), to: context.configURL, force: false)
            failure = nil
        } catch {
            failure = "Cannot write \(configPath): \(error.localizedDescription)"
        }
        refresh()
    }

    func start() {
        context.start()
        refresh()
    }
}

struct SetupPage: View {
    @ObservedObject var setup: SetupModel
    @State private var template = InitTemplate.allCases[0]
    @State private var mod = InitTemplate.allCases[0].defaultMod

    var body: some View {
        Form {
            Section { PageHeader(page: .setup) }
            if setup.isGated {
                Section {
                    LabeledContent {
                        Button("Start managing windows") { setup.start() }.buttonStyle(.borderedProminent).disabled(!setup.trusted)
                    } label: {
                        Text("Start")
                        Text("wm moves your windows only after you press Start. Grant Accessibility first.")
                    }
                }
            }
            Section("Permissions") {
                permission("Accessibility", "Required: wm moves windows and reads keys with it.", setup.trusted) { setup.grantAccessibility() }
                permission(
                    "Screen Recording", "Optional: for the thumbnails of the switcher and the overview, and for `wm select` in apps that draw their own text.",
                    setup.recording) { setup.grantScreenRecording() }
            }
            Section("Config") {
                if setup.hasConfig {
                    LabeledContent {
                        Button("Open Folder") { NSWorkspace.shared.open(URL(fileURLWithPath: setup.configPath).deletingLastPathComponent()) }
                    } label: {
                        Text("init.lua")
                        Text(setup.configPath)
                    }
                } else {
                    Text("There is no config yet, so wm has no key binds. Pick a starter and write it to \(setup.configPath).")
                    Picker("Binds like", selection: $template) { ForEach(InitTemplate.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .onChange(of: template) { _, new in mod = new.defaultMod }
                    Picker("Main modifier key", selection: $mod) { ForEach(template.mods, id: \.self) { Text($0).tag($0) } }
                    Button("Write Config") { setup.writeConfig(template, mod: mod) }
                }
                if let failure = setup.failure { Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .task { await setup.watch() }
    }

    private func permission(_ name: String, _ note: LocalizedStringKey, _ granted: Bool, grant: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted { Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button("Grant…", action: grant) }
        } label: {
            Text(name)
            Text(note)
        }
    }
}
