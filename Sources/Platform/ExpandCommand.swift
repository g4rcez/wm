import Core
import Foundation

/// Runs the shell commands and the scripts of text expansions, in the home folder.
public actor ExpandCommand {
    private static let timeout = 30.0
    private let loginShell: String
    /// The `PATH` of the login shell, once it is known. The daemon has the short one of launchd.
    private var path: Task<String?, Never>?

    public init(loginShell: String? = ProcessInfo.processInfo.environment["SHELL"]) {
        self.loginShell = loginShell ?? "/bin/zsh"
    }

    /// Asks the login shell for its `PATH` now, so that the first command does not wait for it.
    public func prepare() { _ = loginPath() }

    private func loginPath() -> Task<String?, Never> {
        if let path { return path }
        let shell = loginShell
        let task = Task<String?, Never> {
            // The profile of the user may print something: the answer is the last line.
            await Subprocess.output(shell, ["-l", "-c", "printf '\\n%s' \"$PATH\""], timeout: 5)?.split(separator: "\n").last.map(String.init)
        }
        path = task
        return task
    }

    /// The program and its arguments. A match that names no shell gets the login shell, when it takes the usual syntax.
    static func arguments(of program: ExpandProcess.Program, loginShell: String) -> [String] {
        switch program {
        case .shell(let command, let shell):
            let login = URL(fileURLWithPath: loginShell).lastPathComponent
            return [shell ?? (["bash", "zsh", "nu"].contains(login) ? login : "sh"), "-c", command]
        case .script(let words):
            return words.map { $0.hasPrefix("~/") ? ($0 as NSString).expandingTildeInPath : $0 }
        }
    }

    /// What the program prints.
    public func run(_ process: ExpandProcess) async throws -> String {
        var environment = process.environment
        if let path = await loginPath().value { environment["PATH"] = path }
        let result = await Subprocess.run(
            "/usr/bin/env", Self.arguments(of: process.program, loginShell: loginShell), environment: environment,
            directory: NSHomeDirectory(), timeout: Self.timeout)
        // A command such as `grep` ends with an error and still prints what it found.
        guard result.status == 0 || !result.output.isEmpty else { throw ExpandError("the command ended with status \(result.status)") }
        return result.output
    }
}
