import Foundation
let suite = "io.github.chxzs.voxlink.buffer.tests." + UUID().uuidString
let store = UserDefaults(suiteName:suite)!
defer {store.removePersistentDomain(forName:suite)}
precondition(BufferMode.load(store) == .balanced)
store.set(true,forKey:"stableAudio")
precondition(BufferMode.load(store) == .stable)
store.set(false,forKey:"stableAudio")
precondition(BufferMode.load(store) == .low)
for value in BufferMode.allCases {
    store.set(value.rawValue,forKey:"bufferMode")
    precondition(BufferMode.load(store) == value)
    precondition(BufferMode.from(["receive","--buffer="+value.rawValue,"direct"]) == value)
    precondition(BufferMode.decode(Data([8,4,value.command])) == value)
}
precondition(BufferMode.from(["receive","--stable","lan"]) == .stable)
precondition(BufferMode.decode(Data([0xff])) == nil)
print("Buffer preferences, migration and live commands passed")
