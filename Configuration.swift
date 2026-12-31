import Foundation

/// The receiver reads only the new directory. Only the main app migrates state.
struct VoxLinkConfiguration {
    static let current = VoxLinkConfiguration(home: FileManager.default.homeDirectoryForCurrentUser)
    let home: URL
    private var support: URL { home.appendingPathComponent("Library/Application Support") }
    private var oldDirectory: URL { support.appendingPathComponent("ProMic") }
    var directory: URL { support.appendingPathComponent("VoxLink") }
    private var agents: URL { home.appendingPathComponent("Library/LaunchAgents") }
    private let fm = FileManager.default

    func migrateStorage() throws {
        // Rename the entire private directory on the same volume. A later unpair
        // must never cause the previous key to be imported again.
        guard fm.fileExists(atPath: oldDirectory.path),
              !fm.fileExists(atPath: directory.path) else { return }
        let attributes = try fm.attributesOfItem(atPath: oldDirectory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let pair = oldDirectory.appendingPathComponent("pair")
        if fm.fileExists(atPath: pair.path) {
            let info = try fm.attributesOfItem(atPath: pair.path)
            guard info[.type] as? FileAttributeType == .typeRegular,
                  (info[.size] as? NSNumber)?.intValue == 32 else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        try fm.moveItem(at: oldDirectory, to: directory)
    }

    func migratePreferences(from old: [String: Any], into prefs: UserDefaults) {
        guard !prefs.bool(forKey: "migratedVoxLinkPreferences") else { return }
        let keys = ["autoRetry", "switchInput", "delay", "speechFirst", "routeMode",
                    "bufferMode", "stableAudio", "pairedComputer", "interfaceLanguage", "inputDeviceUID"]
        for key in keys where prefs.object(forKey: key) == nil {
            if let value = old[key] { prefs.set(value, forKey: key) }
        }
        prefs.set(true, forKey: "migratedVoxLinkPreferences")
    }

    // Only migrate the standalone installers' known per-user jobs. Never unload
    // the running process here. launchd will read the new label next login.
    func migrateLoginItems(app: URL, disabledList: () throws -> String = launchOverrides) throws {
        for role in ["send", "receive"] {
            let old = "local.promic." + role
            let new = "local.voxlink." + role
            let source = agents.appendingPathComponent(old + ".plist")
            let destination = agents.appendingPathComponent(new + ".plist")
            guard fm.fileExists(atPath: source.path) else { continue }
            let bytes = try Data(contentsOf: source)
            guard var job = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
                  job["Label"] as? String == old,
                  let args = job["ProgramArguments"] as? [String], job["Program"] == nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let executable = app.appendingPathComponent("Contents/MacOS/VoxLink").path
            let previous = app.deletingLastPathComponent().appendingPathComponent("ProMic.app")
            let oldExecutable = previous.appendingPathComponent("Contents/MacOS/ProMic").path
            if args == [executable] || args == [oldExecutable] {
                job["ProgramArguments"] = [executable]
            } else if args == ["/usr/bin/open", "-g", app.path] || args == ["/usr/bin/open", "-g", previous.path] {
                job["ProgramArguments"] = ["/usr/bin/open", "-g", app.path]
            } else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            job["Label"] = new
            for key in ["StandardOutPath", "StandardErrorPath"] {
                if let path = job[key] as? String, path.hasPrefix(oldDirectory.path + "/") {
                    job[key] = directory.path + path.dropFirst(oldDirectory.path.count)
                }
            }
            let list = try disabledList()
            if let disabled = Self.disabled(old, in: list) { job["Disabled"] = disabled }
            let output = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
            if fm.fileExists(atPath: destination.path) {
                guard try Data(contentsOf: destination) == output else { throw CocoaError(.fileWriteFileExists) }
            } else {
                try output.write(to: destination, options: .withoutOverwriting)
            }
            try fm.removeItem(at: source)
        }
    }

    static func disabled(_ label: String, in listing: String) -> Bool? {
        guard let line = listing.split(separator: "\n").first(where: { $0.contains("\"" + label + "\"") }) else { return nil }
        if line.contains("disabled") { return true }
        if line.contains("enabled") { return false }
        return nil
    }

    private static func launchOverrides() throws -> String {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = ["print-disabled", "gui/\(getuid())"]
        task.standardOutput = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return String(decoding: data, as: UTF8.self)
    }
}
