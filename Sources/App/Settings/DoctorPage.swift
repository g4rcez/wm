import Common
import Platform
import SwiftUI

/// What `wm doctor` finds, and a button that runs `wm doctor fix`. Both run the `wm` next to this daemon, so the page and the terminal
/// say the same. A fix may restart wm: the helper then opens this page in the new one.
@MainActor
final class DoctorModel: ObservableObject {
    enum State { case checking, fixing, done(DoctorReport), failed }

    @Published private(set) var state = State.checking

    /// `brew upgrade` deletes the folder that this wm runs from: the stable path then holds the new `wm`, which finds this
    /// daemon out of date and restarts it.
    private var cli: URL? {
        successorCLI(
            bundlePath: Bundle.main.bundlePath, isAppBundle: Bundle.main.bundleURL.pathExtension == "app",
            executableDirectory: Bundle.main.executableURL?.deletingLastPathComponent().path
        ).map { URL(fileURLWithPath: $0) }
    }

    func refresh() async {
        if case .fixing = state { return }
        state = .checking
        guard let cli else { return state = .failed }
        // The exit code says that a check failed: the report is there all the same.
        let output = await Subprocess.output(cli.path, ["doctor", "fix", "--dry-run", "--json"], timeout: 30, anyExit: true)
        if case .fixing = state { return }
        state = output.flatMap { try? JSONDecoder().decode(DoctorReport.self, from: Data($0.utf8)) }.map(State.done) ?? .failed
    }

    func fix() {
        guard let cli else { return }
        // Not a pipe to this process: the fix may quit this wm, and a write to a closed pipe would end the helper half way.
        let log = defaultLogURL().deletingLastPathComponent().appendingPathComponent("doctor.log")
        _ = FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let output = (try? FileHandle(forWritingTo: log)) ?? FileHandle.nullDevice
        let process = Process()
        process.executableURL = cli
        // `--show` also puts the helper in its own session, so that it stays when this wm quits.
        process.arguments = ["doctor", "fix", "--show"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { [weak self] _ in Task { @MainActor in await self?.ended() } }
        state = .fixing
        do {
            try process.run()
        } catch {
            Log.write(.error, "cannot run wm doctor fix: \(error)", source: "doctor")
            Task { await ended() }
        }
    }

    private func ended() async {
        state = .checking
        await refresh()
    }
}

struct DoctorPage: View {
    @ObservedObject var doctor: DoctorModel

    private var isBusy: Bool {
        switch doctor.state {
        case .checking, .fixing: true
        case .done, .failed: false
        }
    }

    var body: some View {
        Form {
            Section { PageHeader(page: .doctor) }
            Section {
                LabeledContent {
                    if isBusy { ProgressView().controlSize(.small) }
                    // No button answers Return: a key that was meant for another window must not change the system.
                    Button("Check Again") { Task { await doctor.refresh() } }.disabled(isBusy)
                    if case .done(let report) = doctor.state {
                        Button("Copy Report") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(renderDoctor(report.checks), forType: .string)
                        }
                        Button("Fix Problems") { doctor.fix() }.disabled(report.fixes.isEmpty)
                    }
                } label: {
                    Text(summary).font(.headline)
                }
                if case .done(let report) = doctor.state, !plan(report).isEmpty { Text(plan(report)).foregroundStyle(.secondary) }
            }
            if case .done(let report) = doctor.state {
                Section {
                    // The problems come first: the list is longer than the window.
                    let sorted = [DoctorStatus.fail, .warn, .ok, .skip].flatMap { status in report.checks.filter { $0.status == status } }
                    ForEach(Array(sorted.enumerated()), id: \.offset) { CheckRow(check: $1) }
                }
            }
        }
        .formStyle(.grouped)
        .task { await doctor.refresh() }
    }

    private func problems(_ report: DoctorReport) -> Int { report.checks.filter { $0.status == .fail || $0.status == .warn }.count }

    private var summary: String {
        switch doctor.state {
        case .checking: return "Checking…"
        case .fixing: return "Fixing… If wm restarts, this window opens again."
        case .failed: return "wm could not run its checks. Run `wm doctor` in a terminal to see why."
        case .done(let report):
            let count = problems(report)
            return count == 0 ? "Everything works" : count == 1 ? "1 problem" : "\(count) problems"
        }
    }

    private func plan(_ report: DoctorReport) -> String {
        if !report.fixes.isEmpty { return "Fix Problems will:\n" + report.fixes.map { "• \($0)" }.joined(separator: "\n") }
        return problems(report) == 0 ? "" : "wm cannot repair these by itself: follow the hint of each one."
    }
}

private struct CheckRow: View {
    let check: DoctorCheck

    var body: some View {
        let (symbol, color): (String, SwiftUI.Color) = switch check.status {
        case .ok: ("checkmark.circle.fill", .green)
        case .warn: ("exclamationmark.triangle.fill", .orange)
        case .fail: ("xmark.octagon.fill", .red)
        case .skip: ("minus.circle", .secondary)
        }
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityLabel(check.status.rawValue)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.name).font(.headline)
                Text(check.detail)
                if let hint = check.hint, check.status != .ok { Text(hint).foregroundStyle(.secondary) }
            }
            .textSelection(.enabled)
        }
    }
}
