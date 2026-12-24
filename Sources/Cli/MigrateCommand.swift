import Common
import Foundation
import Scripting

/// `wm migrate espanso [folder] [--dry-run] [--force]`: the config of Espanso as Lua, next to `init.lua`.
func runMigrateCommand(_ arguments: [String]) -> Never {
    let usage = "usage: wm migrate espanso [folder] [--dry-run] [--force]"
    let flags = Set(arguments.filter { $0.hasPrefix("--") }), words = arguments.filter { !$0.hasPrefix("--") }
    if let unknown = flags.subtracting(["--dry-run", "--force"]).sorted().first { die("unknown option \(unknown)", hint: usage, code: 2) }
    guard words.first == "espanso", words.count <= 2 else { die("migrate needs espanso", hint: usage, code: 2) }
    let folder = words.count == 2 ? URL(fileURLWithPath: (words[1] as NSString).expandingTildeInPath) : defaultEspansoFolder()
    let config = defaultConfigURL()

    let plan: EspansoMigration
    do { plan = try planEspansoMigration(from: folder, config: config) } catch { die("\(error)", hint: usage) }
    func report() {
        for problem in plan.problems { printError("warn: \(problem)\n") }
    }
    if flags.contains("--dry-run") {
        print(plan.files[0].text, terminator: "")
        // Their text can be private, so it does not go to the terminal.
        for file in plan.files.dropFirst() { printError("wm: would also write \(file.matches) matches to \(file.url.path)\n") }
        if let line = plan.initLine { printError("wm: would add to \(config.path): \(line)\n") }
        report()
        exit(0)
    }
    do { try plan.apply(config: config, force: flags.contains("--force")) } catch {
        let text = "\(error)"
        let hint = text.hasSuffix("exists already") ? "--force replaces it, and --dry-run shows the new text"
            : text.hasPrefix("there is no config") ? "run `wm init` to make one" : "nothing was changed"
        die(text, hint: hint)
    }
    for file in plan.files { print("wrote \(file.url.path) (\(file.matches) matches)") }
    if let line = plan.initLine { print("added to \(config.path): \(line)") }
    report()
    print("Now quit Espanso, or each trigger expands twice: espanso stop && espanso service unregister")
    exit(0)
}
