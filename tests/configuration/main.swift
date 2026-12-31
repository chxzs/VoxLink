import Foundation

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: root) }
let suite = "io.github.chxzs.voxlink.test." + UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
let synthetic = Data(repeating: 42, count: 32)

func fixture(_ name: String) throws -> (VoxLinkConfiguration, URL, URL) {
    let home = root.appendingPathComponent(name)
    let storage = home.appendingPathComponent("Library/Application Support/ProMic")
    let jobs = home.appendingPathComponent("Library/LaunchAgents")
    try fm.createDirectory(at: storage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.createDirectory(at: jobs, withIntermediateDirectories: true)
    return (VoxLinkConfiguration(home: home), storage, jobs)
}
for role in ["send", "receive"] {
    let (config, old, jobs) = try fixture("test " + role)
    let sender = role == "send"
    let app = config.home.appendingPathComponent("Applications/VoxLink.app")
    let oldKey = old.appendingPathComponent("pair")
    try synthetic.write(to: oldKey)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: oldKey.path)
    if sender { try Data().write(to: old.appendingPathComponent("sender")) }
    try Data("fixture".utf8).write(to: old.appendingPathComponent("legacyPeer"))
    let label = "local.promic." + role
    let source = jobs.appendingPathComponent(label + ".plist")
    let target = jobs.appendingPathComponent("local.voxlink." + role + ".plist")
    let args = sender ? ["/usr/bin/open", "-g", app.path] : [app.path + "/Contents/MacOS/VoxLink"]
    let job: [String:Any] = ["Label":label,"ProgramArguments":args,"RunAtLoad":true,
                           "StandardErrorPath":old.path + "/error.log","KeepAlive":["SuccessfulExit":false]]
    try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: source)
    try config.migrateStorage()
    try config.migrateLoginItems(app: app) { "\"\(label)\" => " + (sender ? "enabled" : "disabled") }
    let key = config.directory.appendingPathComponent("pair")
    let content = try Data(contentsOf: key)
    let permissions = try fm.attributesOfItem(atPath: key.path)[.posixPermissions] as? NSNumber
    precondition(content == synthetic && permissions?.intValue == 0o600)
    precondition(!fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: source.path))
    precondition(fm.fileExists(atPath: config.directory.appendingPathComponent("sender").path) == sender)
    precondition(fm.fileExists(atPath: config.directory.appendingPathComponent("legacyPeer").path))
    let updated = try PropertyListSerialization.propertyList(from: Data(contentsOf: target), format: nil) as! [String:Any]
    precondition(updated["Label"] as? String == "local.voxlink." + role)
    precondition(updated["Disabled"] as? Bool == !sender)
    precondition(updated["ProgramArguments"] as? [String] == args)
    precondition(updated["StandardErrorPath"] as? String == config.directory.path + "/error.log")
    precondition(updated["KeepAlive"] as? [String:Bool] == ["SuccessfulExit": false])
    try config.migrateStorage()
    try config.migrateLoginItems(app: app) { fatalError("already migrated") }
    try fm.createDirectory(at: old, withIntermediateDirectories: true)
    try Data(repeating: 12, count: 32).write(to: oldKey)
    try config.migrateStorage()
    let unchanged = try Data(contentsOf: key)
    precondition(unchanged == synthetic)
    try fm.removeItem(at: key)
    try config.migrateStorage()
    precondition(!fm.fileExists(atPath: key.path))
    print("PASS",role,"pair, login, logs, conflicts and unpair")
}
let (config, old, _) = try fixture("bad")
try Data([0]).write(to: old.appendingPathComponent("pair"))
do { try config.migrateStorage(); fatalError("invalid key") } catch {}
precondition(fm.fileExists(atPath: old.path))
prefs.set("lan", forKey: "routeMode")
let previous: [String:Any] = ["routeMode":"auto","autoRetry":false,"interfaceLanguage":"zh-Hant","other":1]
config.migratePreferences(from: previous, into: prefs)
precondition(prefs.string(forKey: "routeMode") == "lan" && prefs.object(forKey: "other") == nil)
precondition(prefs.object(forKey: "autoRetry") as? Bool == false && prefs.string(forKey: "interfaceLanguage") == "zh-Hant")
prefs.removeObject(forKey: "interfaceLanguage")
config.migratePreferences(from: previous, into: prefs)
precondition(prefs.object(forKey: "interfaceLanguage") == nil)
print("PASS preferences, repeated launch and invalid key")

let fresh = VoxLinkConfiguration(home: root.appendingPathComponent("fresh"))
try fresh.migrateStorage()
try fresh.migrateLoginItems(app: root) { fatalError("unexpected job") }
precondition(!fm.fileExists(atPath: fresh.directory.path))
let (conflict, _, agents) = try fixture("conflict")
let app = conflict.home.appendingPathComponent("Applications/VoxLink.app")
let oldJob = agents.appendingPathComponent("local.promic.send.plist")
let newJob = agents.appendingPathComponent("local.voxlink.send.plist")
let legacy: [String:Any] = ["Label":"local.promic.send","ProgramArguments":["/usr/bin/open","-g",app.path]]
try PropertyListSerialization.data(fromPropertyList: legacy, format: .xml, options: 0).write(to: oldJob)
let customJob = Data("untouched".utf8)
try customJob.write(to: newJob)
do { try conflict.migrateLoginItems(app: app) { "" }; fatalError("overwrote login item") } catch {}
let preserved = try Data(contentsOf: newJob)
precondition(preserved == customJob && fm.fileExists(atPath: oldJob.path))
print("PASS fresh install and conflicting login items")
