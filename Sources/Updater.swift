import Foundation

/// Gets new versions of Hush from GitHub. It connects only when someone chooses Check for Updates.
enum Updater {
    private static let repository = "thejalaj/Hush"
    static let app = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Hush.app")

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func latestVersion() async throws -> String {
        let data = try await download("https://raw.githubusercontent.com/\(repository)/main/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        guard let version = info?["CFBundleShortVersionString"] as? String else { throw Problem("GitHub sent an answer Hush could not read.") }
        return version
    }

    /// Downloads the source, builds it, and replaces the installed app. If the build fails, the installed app is untouched.
    static func install() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("Hush-\(UUID().uuidString)")
        let source = folder.appendingPathComponent("source")
        try files.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }

        let archive = folder.appendingPathComponent("source.tar.gz")
        try await download("https://github.com/\(repository)/archive/refs/heads/main.tar.gz").write(to: archive)
        let log = folder.appendingPathComponent("log.txt")
        try await run("/usr/bin/tar", ["-xzf", archive.path, "-C", source.path, "--strip-components", "1"], log: log)
        try await run("/bin/bash", [source.appendingPathComponent("build.sh").path, "--no-launch"], log: log)
    }

    private static func download(_ address: String) async throws -> Data {
        guard let url = URL(string: address) else { throw Problem("Bad address.") }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Problem("GitHub answered with error \(status). Try again later.") }
        return data
    }

    private static func run(_ tool: String, _ arguments: [String], log: URL) async throws {
        _ = FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        let status: Int32 = try await withCheckedThrowingContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                done.resume(throwing: error)
            }
        }
        guard status == 0 else {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            throw Problem(String(text.suffix(600)))
        }
    }
}
