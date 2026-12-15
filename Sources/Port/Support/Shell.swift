import Foundation

/// Running other programs.
enum Shell {
    struct Failure: LocalizedError {
        let tool: String
        let code: Int32
        var errorDescription: String? { "\(tool) exited with code \(code)" }
    }

    static func process(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                        directory: URL? = nil, log: String? = nil, freshLog: Bool = false) -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }
        let output = log.flatMap { logHandle($0, fresh: freshLog) } ?? FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        return process
    }

    /// Runs to completion, throwing on a non-zero exit.
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                    directory: URL? = nil, log: String? = nil) async throws {
        let process = process(executable, arguments, environment: environment, directory: directory, log: log)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: Failure(tool: executable.lastPathComponent, code: finished.terminationStatus))
                }
            }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    static func run(_ path: String, _ arguments: [String], log: String? = nil) async throws {
        try await run(URL(fileURLWithPath: path), arguments, log: log)
    }

    /// Runs a quick command and returns what it printed.
    static func output(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private static func logHandle(_ name: String, fresh: Bool) -> FileHandle? {
        let url = Paths.logs.appendingPathComponent(name)
        if fresh || !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        return handle
    }
}
