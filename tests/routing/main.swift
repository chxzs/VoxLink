import Foundation

let loopback = AudioRouting.loopback
var device = "headset"
var writes = [String]()
func select(_ uid: String) -> Bool {
    writes.append(uid)
    device = uid
    return true
}
var routing = InputOverride()
routing.start(enabled:false, current:{device}, select:select)
precondition(writes.isEmpty)
routing.start(enabled:true, current:{device}, select:select)
routing.start(enabled:true, current:{device}, select:select)
precondition(writes == [loopback])
routing.restore(current:{device}, select:select)
routing.restore(current:{device}, select:select)
precondition(writes == [loopback,"headset"])
routing = InputOverride()
routing.start(enabled:true, current:{device}, select:select)
device = "manual"
routing.restore(current:{device}, select:select)
precondition(device == "manual")
routing = InputOverride()
routing.start(enabled:true, current:{device}, select:{_ in false})
routing.restore(current:{loopback}, select:select)
precondition(writes.count == 3)
routing = InputOverride()
routing.start(enabled:true, current:{loopback}, select:select)
routing.restore(current:{loopback}, select:select)
precondition(writes.count == 3)
print("PASS optional input switching, restore once, manual override, failed switch and existing loopback")
if CommandLine.arguments.contains("--probe") {
    precondition(AudioRouting.id(for: loopback) != nil)
    guard let uid=AudioRouting.currentInput(), AudioRouting.id(for:uid) != nil else {exit(2)}
    precondition(AudioRouting.id(for:"voxlink-nonexistent-"+UUID().uuidString) == nil)
    print("PASS Core Audio read-only probe, BlackHole 2ch, current input and missing device")
}
