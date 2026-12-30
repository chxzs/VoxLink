import SwiftUI

struct MicChoice: Codable, Identifiable, Equatable {
    let id: String
    let name: String
}

struct MicList: Codable, Equatable {
    var choices: [MicChoice] = []
    var systemID = ""
    // An empty selection follows the sender's system input.
    var selection = ""
    var error = ""
    var computerName: String?
    var effectiveID: String { selection.isEmpty ? systemID : selection }
    var name: String? { choices.first { $0.id == effectiveID }?.name }
    func accepts(_ id: String) -> Bool {
        choices.contains { $0.id == (id.isEmpty ? systemID : id) }
    }
}

final class MicModel: ObservableObject {
    @Published var list = MicList()
    @Published var switching = false
    var request: ((String?, @escaping (MicList?) -> Void) -> Void)?
    private var pending = false
    private var version = 0

    func reset() {
        version += 1
        request = nil
        pending = false
        switching = false
        list = MicList()
    }

    func load(_ id: String? = nil) {
        guard let request, !switching, !pending || id != nil else { return }
        if let id, id == list.selection && list.error.isEmpty { return }
        version += 1
        let ticket = version
        pending = true
        if id != nil { switching = true }
        request(id) { [weak self] value in
            guard let self, self.version == ticket else { return }
            self.pending = false
            if self.switching { self.switching = false }
            let next = value ?? MicList(error: "未连接到发送端")
            if self.list != next { self.list = next }
        }
    }
}

let microphones = MicModel()

struct InputPicker: View {
    @ObservedObject var model = microphones
    let sender: Bool
    var compact = false
    private var data: MicList { model.list }
    private var caption: String {
        if model.switching { return L("正在切换…") }
        if !data.error.isEmpty { return L(data.error) }
        return data.name ?? (data.choices.isEmpty ? L("获取麦克风…") : L("设备已断开"))
    }
    var body: some View {
        Menu {
            Button { model.load("") } label: {
                if data.selection.isEmpty { Label(L("跟随系统默认"), systemImage:"checkmark") }
                else { Text(L("跟随系统默认")) }
            }.disabled(!data.accepts(""))
            Divider()
            ForEach(data.choices) { input in
                Button { model.load(input.id) } label: {
                    if input.id == data.selection { Label(input.name,systemImage:"checkmark") }
                    else { Text(input.name) }
                }
            }
            Divider()
            Button(L("刷新设备列表")) { model.load() }
        } label: {
            HStack(spacing:6) {
                Text(caption).lineLimit(1).truncationMode(.middle)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:10,weight:.medium))
            }
            .font(.system(size:compact ? 12 : 13,weight:.medium))
            .foregroundStyle(data.error.isEmpty ? Color.primary : Color.secondary)
            .padding(.horizontal,9).frame(height:24)
            .background(.primary.opacity(0.075),in:RoundedRectangle(cornerRadius:7))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize(horizontal:false,vertical:true)
        .disabled(model.switching)
        .accessibilityLabel(L("输入麦克风")).accessibilityValue(caption)
        .help(sender ? L("选择 VoxLink 使用的麦克风，不更改系统默认输入。") : L("选择发送端的麦克风。耳机需连接到发送端。"))
        .onAppear { model.load() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(5)) } catch { break }
                if !sender { model.load() }
            }
        }
    }
}
