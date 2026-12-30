import Foundation

enum BufferMode: String, CaseIterable {
    case low, balanced, stable

    var minimum: Int {
        switch self {
        case .low: return 2
        case .balanced: return 4
        case .stable: return 8
        }
    }
    var title: String {
        switch self {
        case .low: return "低延迟"
        case .balanced: return "智能平衡"
        case .stable: return "抗网络波动"
        }
    }
    var description: String {
        switch self {
        case .low: return "网络稳定时响应更快，遇到抖动时可能短暂停顿。"
        case .balanced: return "推荐日常语音输入，网络波动时自动增加缓冲。"
        case .stable: return "预留更多音频，减少卡顿，声音会稍晚到达。"
        }
    }
    static func load(_ prefs: UserDefaults) -> BufferMode {
        if let raw = prefs.string(forKey: "bufferMode"), let mode = Self(rawValue: raw) { return mode }
        if prefs.object(forKey: "stableAudio") != nil {
            return prefs.bool(forKey: "stableAudio") ? .stable : .low
        }
        return .balanced
    }
    static func from(_ arguments: [String]) -> BufferMode {
        for mode in allCases where arguments.contains("--buffer=" + mode.rawValue) { return mode }
        return arguments.contains("--stable") ? .stable : .balanced
    }
    // One byte per command on a private parent-child pipe. Coalesced updates use the newest value.
    var command: UInt8 { UInt8(minimum) }
    static func decode(_ data: Data) -> BufferMode? {
        guard let byte = data.last else { return nil }
        return allCases.first { $0.command == byte }
    }
}
