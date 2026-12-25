import Foundation

/// `Port --epic <what> [file]`: tries the parts that don't need an account, with PORT_HOME set to a folder made for it.
/// `list`, `installed`, `launch` and `log` read a file of what the program printed; `fetch` downloads the program and
/// runs it; `numbers` gives names their numbers; `disconnect` clears
/// away what disconnecting does.
enum EpicCheck {
    static func run(_ arguments: [String]) async {
        let data = arguments.dropFirst().first.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) } ?? Data()
        switch arguments.first {
        case "list": EpicLibrary.read(data).map { $0.forEach { print($0.app, $0.id, $0.name, $0.version, $0.folder, $0.developer ?? "-", $0.poster?.lastPathComponent ?? "-", $0.banner?.lastPathComponent ?? "-", $0.logo?.lastPathComponent ?? "-", EpicLibrary.cantRun($0.name), separator: " | ") } } ?? print("not a list")
        case "installed": EpicLibrary.readInstalls(data).map { $0.forEach { print($0) } } ?? print("not a record")
        case "launch": print(StoreLaunch(epic: data, for: arguments.dropFirst(2).first ?? "").map { "\(StoreLaunch.windowsPath($0.program.path))\nin \($0.directory.path)\n\($0.arguments(adding: ["-port"]))" } ?? "not a launch")
        case "log": String(decoding: data, as: UTF8.self).split(separator: "\n").forEach { line in EpicProgress(String(line)).map { print($0) } }
            print("problem:", EpicProblem(in: .init(code: 1, answer: Data(), log: String(decoding: data, as: UTF8.self))))
        case "numbers": arguments.dropFirst().forEach { print($0, EpicLibrary.numbers.number(for: $0), StoreKind(of: EpicLibrary.numbers.number(for: $0)), EpicLibrary.numbers.name(for: EpicLibrary.numbers.number(for: $0)) ?? "-") }
        case "disconnect":
            guard ProcessInfo.processInfo.environment["PORT_HOME"] != nil else { return print("Set PORT_HOME to rehearse this.") }
            await EpicStore().disconnect()
        case "fetch":
            guard ProcessInfo.processInfo.environment["PORT_HOME"] != nil else { return print("Set PORT_HOME to rehearse this.") }
            do {
                try await EpicProgram.fetch()
                for command in [["--version"], ["list-installed", "--json"], ["list", "--platform", "Windows", "--json"], ["auth", "--code", "0000"]] {
                    let output = try await EpicProgram.run(command)
                    print(command[0], output.code, String(decoding: output.answer, as: UTF8.self).prefix(100), "->", EpicProblem(in: output))
                }
                let page = await EpicStore.signInPage
                print(page.absoluteString)
            } catch { print("failed:", error.localizedDescription) }
        default: print("list, installed, launch, log, numbers, disconnect or fetch")
        }
    }
}
