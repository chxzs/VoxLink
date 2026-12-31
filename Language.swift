import SwiftUI

enum AppLanguage: String, CaseIterable {
    case system, simplified="zh-Hans", traditional="zh-Hant", english="en"

    static func resolve(_ preferences:[String])->AppLanguage {
        for identifier in preferences {
            let language=Locale.Language(identifier:identifier)
            switch language.languageCode?.identifier {
            case "en":return .english
            case "zh","yue":return language.script?.identifier=="Hant" || language.languageCode?.identifier=="yue" ? .traditional : .simplified
            default:continue
            }
        }
        return .english
    }
    var label:String {
        switch self {
        case .system:return L("跟随系统")
        case .simplified:return "简体中文"
        case .traditional:return "繁體中文"
        case .english:return "English"
        }
    }
}

final class Languages:ObservableObject {
    static let shared=Languages()
    static let changed=Notification.Name("VoxLinkLanguageChanged")
    private let defaults:UserDefaults
    @Published private(set) var choice:AppLanguage
    private(set) var effective:AppLanguage
    init(_ defaults:UserDefaults = .standard) {
        self.defaults=defaults
        let preference=AppLanguage(rawValue:defaults.string(forKey:"interfaceLanguage") ?? "") ?? .system
        choice=preference
        effective=preference == .system ? AppLanguage.resolve(Locale.preferredLanguages) : preference
    }
    func select(_ language:AppLanguage) {
        let next=language == .system ? AppLanguage.resolve(Locale.preferredLanguages) : language
        guard language != choice || next != effective else{return}
        effective=next
        choice=language
        defaults.set(language.rawValue,forKey:"interfaceLanguage")
        NotificationCenter.default.post(name:Self.changed,object:nil)
    }
    func text(_ key:String)->String {
        guard effective != .simplified,let row=translations[key] else{return key}
        return effective == .english ? row.english : row.traditional
    }
}
func L(_ key:String)->String {Languages.shared.text(key)}

struct LanguagePicker:View {
    @ObservedObject private var languages=Languages.shared
    var body:some View {
        Menu {
            ForEach(AppLanguage.allCases,id:\.self) { language in
                Button {languages.select(language)} label:{
                    if languages.choice==language {Label(language.label,systemImage:"checkmark")}
                    else {Text(language.label)}
                }
            }
        } label:{
            HStack(spacing:5){
                Image(systemName:"globe")
                Text(languages.choice.label)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
            }.font(.system(size:13))
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize().accessibilityLabel(L("界面语言")).accessibilityValue(languages.choice.label)
        .help(L("界面语言")).accessibilityIdentifier("voxlink-language")
    }
}

// Keys are also the Simplified Chinese source text. Keep wire values and device names intact.
let translations:[String:(traditional:String,english:String)] = [
    "无法迁移配对数据。请保留原目录，检查文件权限后重新打开 VoxLink。":("無法移轉配對資料。請保留原始目錄，檢查檔案權限後重新打開 VoxLink。","Couldn’t migrate pairing data. Keep the original folder, check its permissions and reopen VoxLink."),
    "无法迁移登录项。请在系统设置中检查登录时启动。":("無法移轉登入項目。請在系統設定中檢查登入時開啟。","Couldn’t migrate the login item. Check Login Items in System Settings."),
    "跟随系统":("跟隨系統","System Default"),
    "界面语言":("介面語言","Language"),
    "低延迟":("低延遲","Fast"),
    "智能平衡":("智慧平衡","Balanced"),
    "抗网络波动":("抗網路波動","Stable"),
    "网络稳定时响应更快，遇到抖动时可能短暂停顿。":("網路穩定時反應更快，遇到抖動時可能短暫停頓。","Less delay on stable networks. Jitter may cause brief pauses."),
    "推荐日常语音输入，网络波动时自动增加缓冲。":("適合日常語音輸入，網路不穩時自動增加緩衝。","For dictation. Adds buffering when the network is unstable."),
    "预留更多音频，减少卡顿，声音会稍晚到达。":("預留更多音訊，減少停頓，聲音會稍晚到達。","Buffers more audio to reduce gaps at the cost of extra delay."),
    "局域网":("區域網路","LAN"),
    "正在连接":("正在連線","Connecting"),
    "系统默认麦克风":("系統預設麥克風","Default microphone"),
    "未能更改登录启动设置，请重试。":("無法更改登入時開啟的設定，請再試一次。","Couldn’t update the login item. Try again."),
    "正在共享":("正在共享","Sharing"),
    "正在接收":("正在接收","Receiving"),
    "断线缓存中":("斷線緩衝中","Buffering"),
    "等待连接":("等待連線","Waiting"),
    "恢复共享":("繼續共享","Resume"),
    "连接":("連線","Connect"),
    "暂停共享":("暫停共享","Pause Sharing"),
    "断开连接":("中斷連線","Disconnect"),
    "取消连接":("取消連線","Cancel"),
    "重新连接":("重新連線","Reconnect"),
    "重新比较网络路径，音频会短暂停顿。":("重新比較網路路徑，音訊會短暫中斷。","Compare routes again. Audio will pause briefly."),
    "Wi-Fi 直连":("Wi-Fi 直連","Direct Wi-Fi"),
    "估算延迟":("預估延遲","Latency"),
    "包含采集分包、网络和缓冲，不含语音识别耗时。":("包含擷取、封包、網路和緩衝時間，不含語音辨識。","Includes capture, packetization, network and buffering. Excludes speech recognition."),
    "音频峰值":("音訊峰值","Peak level"),
    "网络质量":("網路品質","Network"),
    "良好":("良好","Good"),
    "往返 / 抖动":("往返 / 抖動","RTT / Jitter"),
    "输入麦克风":("輸入麥克風","Microphone"),
    "已配对设备":("已配對裝置","Paired device"),
    "传输加密":("傳輸加密","Encryption"),
    "意外断开后自动重连":("意外斷線後自動重新連線","Reconnect automatically"),
    "首次重试":("首次重試","First retry"),
    " 秒":(" 秒"," s"),
    "首次重试间隔":("首次重試間隔","First retry delay"),
    "首次重试间隔。连续失败时会延长等待时间。":("首次重試間隔。連續失敗時會延長等待時間。","Time before the first retry. Later retries take longer."),
    "自动切换默认麦克风":("自動切換預設麥克風","Switch default microphone"),
    "下次连接时切换到 BlackHole，断开时尝试恢复之前的输入。":("下次連線時切換至 BlackHole，斷線時嘗試還原先前的輸入。","Switch to BlackHole on the next connection and try to restore the previous input on disconnect."),
    "登录时启动":("登入時開啟","Open at login"),
    "解除配对…":("取消配對…","Unpair…"),
    "停止共享并通知对方解除配对，操作前需要确认":("停止共享並通知對方取消配對，操作前需要確認","Confirm to stop sharing and ask the other Mac to unpair."),
    "声音设置":("聲音設定","Sound Settings"),
    "共享设置":("共享設定","Sharing"),
    "连接与输入":("連線與輸入","Connection & Input"),
    "隐藏 VoxLink":("隱藏 VoxLink","Hide VoxLink"),
    "退出 VoxLink":("結束 VoxLink","Quit VoxLink"),
    "编辑":("編輯","Edit"),
    "复制":("拷貝","Copy"),
    "全选":("全選","Select All"),
    "窗口":("視窗","Window"),
    "关闭控制台":("關閉控制台","Close Console"),
    "最小化":("縮到最小","Minimize"),
    "VoxLink 控制台":("VoxLink 控制台","VoxLink Console"),
    "共享端":("共享端","Sender"),
    "接收端":("接收端","Receiver"),
    "这台 Mac":("這台 Mac","This Mac"),
    "已配对 · ":("已配對 · ","Paired with "),
    "共享给 ":("共享給 ","Sharing with "),
    "接收自 ":("接收自 ","Receiving from "),
    "本机（%@）%@":("本機（%@）%@","This Mac (%@) · %@"),
    "对方（%@）%@":("對方（%@）%@","Other Mac (%@) · %@"),
    "配对编号 ":("配對編號 ","Pair ID "),
    "检测中":("檢測中","Testing"),
    "较差":("較差","Poor"),
    "波动":("不穩","Unstable"),
    "尚未配对":("尚未配對","Not paired"),
    "打开控制台，配对附近的 Mac。":("開啟控制台，與附近的 Mac 配對。","Open the console to pair a nearby Mac."),
    "网络":("網路",""),
    "音频路径估算，不含语音识别时间。":("預估音訊傳輸時間，不含語音辨識時間。","Estimated audio delay, excluding speech recognition."),
    "网络往返":("網路往返","RTT"),
    "抖动":("抖動","Jitter"),
    "最近一秒的音频峰值。":("最近一秒的音訊峰值。","Peak audio level over the last second."),
    "加密传输":("加密傳輸","Encrypted"),
    "未传输":("未傳輸","Idle"),
    "丢弃 %d 帧  ·  补静音 %d 帧":("捨棄 %d 幀  ·  補靜音 %d 幀","Dropped %d  ·  Silent %d"),
    "暂无音频":("尚無音訊","No audio"),
    "打开控制台":("開啟控制台","Open Console"),
    "开始配对":("開始配對","Pair a Mac"),
    "音频缓冲":("音訊緩衝","Audio buffer"),
    "切换无需重连":("切換無需重新連線","No reconnect needed"),
    "未连接到发送端":("尚未連線至共享端","Sender unavailable"),
    "正在切换…":("正在切換…","Switching…"),
    "获取麦克风…":("取得麥克風…","Loading inputs…"),
    "设备已断开":("裝置已中斷連線","Device disconnected"),
    "跟随系统默认":("使用系統預設","Use system default"),
    "刷新设备列表":("重新整理裝置列表","Refresh devices"),
    "选择 VoxLink 使用的麦克风，不更改系统默认输入。":("選擇 VoxLink 使用的麥克風，不會更改系統預設輸入。","Choose a microphone for VoxLink without changing the system input."),
    "选择发送端的麦克风。耳机需连接到发送端。":("選擇共享端的麥克風。耳機需連接至共享端。","Choose a microphone connected to the sender. Connect headsets to that Mac."),
    "自动选择":("自動選擇","Auto"),
    "优先 Wi-Fi 直连":("優先 Wi-Fi 直連","Prefer Direct Wi-Fi"),
    "仅局域网":("僅區域網路","LAN Only"),
    "麦克风不可用":("麥克風無法使用","No microphone"),
    "麦克风不可用，请重新选择":("麥克風無法使用，請重新選擇","Choose another microphone"),
    "设备已断开，请重新选择":("裝置已斷線，請重新選擇","Disconnected. Choose another input."),
    "切换失败，正在恢复原麦克风":("切換失敗，正在還原原本的麥克風","Restoring previous microphone…"),
    "切换失败，请重试":("切換失敗，請再試一次","Switch failed. Try again."),
    "共享服务不可用。请检查本地网络权限或其他 VoxLink 实例，然后重启应用。":("共享服務無法使用。請檢查區域網路權限或其他 VoxLink 執行個體，再重新開啟應用程式。","Check local network access and quit any other copies of VoxLink, then reopen the app."),
    "请在系统设置中允许 VoxLink 使用麦克风，然后重新启动。":("請在系統設定中允許 VoxLink 使用麥克風，再重新開啟應用程式。","Allow microphone access for VoxLink in System Settings, then reopen the app."),
    "两台 Mac 分别选择共享和接收。":("請在兩台 Mac 上分別選擇共享和接收。","Choose Share on one Mac and Receive on the other."),
    "已取消，可重新配对。":("已取消，可重新配對。","Canceled. You can pair again."),
    "配对已超时，请重试。":("配對逾時，請再試一次。","Pairing timed out. Try again."),
    "在另一台 Mac 上点「接收音频」，选择这里的设备编号。":("在另一台 Mac 上按一下「接收音訊」，選擇這裡的裝置編號。","On the other Mac, choose Receive Audio and select this device ID."),
    "无法发布配对请求，请检查本地网络权限。":("無法發出配對要求，請檢查區域網路權限。","Can’t advertise this Mac. Check local network access."),
    "无法开始配对。":("無法開始配對。","Couldn’t start pairing."),
    "请在另一台 Mac 上选择「共享麦克风」。":("請在另一台 Mac 上選擇「共享麥克風」。","Choose Share Microphone on the other Mac."),
    "选择与共享端显示一致的设备编号。":("選擇與共享端顯示相同的裝置編號。","Select the device ID shown on the sender."),
    "搜索失败，请检查本地网络权限。":("搜尋失敗，請檢查區域網路權限。","Discovery failed. Check local network access."),
    "正在建立配对…":("正在配對…","Pairing…"),
    "对方已取消或连接中断。":("對方已取消或連線中斷。","The other Mac canceled or disconnected."),
    "核对两台 Mac 的六位数。不同或不认识对方，请取消。":("核對兩台 Mac 上的六位數。若不一致或不認識對方，請取消。","Compare the six digits on both Macs. Cancel if they differ or you don’t recognize the other Mac."),
    "配对未通过。":("配對未通過。","Pairing failed."),
    "无法核对设备，请重试。":("無法驗證裝置，請再試一次。","Can’t verify the device. Try again."),
    "等待另一台 Mac 确认…":("等待另一台 Mac 確認…","Waiting for the other Mac to confirm…"),
    "已配对。":("已配對。","Paired."),
    "无法保存配对信息，请重试。":("無法儲存配對資訊，請再試一次。","Couldn’t save the pairing. Try again."),
    "音频缓冲模式":("音訊緩衝模式","Audio Buffer"),
    "最低目标 %d ms":("最低目標 %d ms","Minimum target %d ms"),
    "已复制":("已拷貝","Copied"),
    "复制失败":("拷貝失敗","Copy failed"),
    "复制配对码":("拷貝配對碼","Copy pairing code"),
    "复制设备编号":("拷貝裝置編號","Copy device ID"),
    "复制六位配对码":("拷貝六位數配對碼","Copy six-digit pairing code"),
    "复制完整设备编号":("拷貝完整裝置編號","Copy full device ID"),
    "核对配对码":("核對配對碼","Compare Pairing Codes"),
    "共享麦克风":("共享麥克風","Share Microphone"),
    "正在查找附近的 Mac":("正在尋找附近的 Mac","Looking for Nearby Macs"),
    "选择共享设备":("選擇共享裝置","Choose a Sender"),
    "配对附近的 Mac":("配對附近的 Mac","Pair a Nearby Mac"),
    "接收音频":("接收音訊","Receive Audio"),
    "等待对方确认":("等待對方確認","Waiting for confirmation"),
    "两边一致，确认配对":("兩邊一致，確認配對","Codes Match, Pair"),
    "取消配对":("取消配對","Cancel Pairing"),
    "配对请求 2 分钟内有效，双方确认后开始共享。":("配對要求在 2 分鐘內有效，雙方確認後開始共享。","Pairing expires in 2 minutes. Sharing starts after both Macs confirm."),
    "优先直连":("優先直連","Direct"),
    "连接时比较延迟和波动，自动选择直连或局域网。":("連線時比較延遲和抖動，自動選擇直連或區域網路。","Compare latency and jitter to choose Direct Wi-Fi or LAN."),
    "两台 Mac 优先用 Wi-Fi 直连，不可用时走局域网。":("兩台 Mac 優先使用 Wi-Fi 直連，無法直連時使用區域網路。","Try Direct Wi-Fi first, then fall back to LAN."),
    "只使用同一局域网，两台 Mac 不建立 Wi-Fi 直连。":("僅使用同一區域網路，不建立 Wi-Fi 直連。","Use the local network only. Never try Direct Wi-Fi."),
    "已断开":("已中斷","Disconnected"),
    "正在探测":("正在測試","Testing"),
    "当前 · ":("目前 · ","Using "),
    "正在测试可用路径，当前仍通过 %@ 传输":("正在測試可用路徑，目前仍透過 %@ 傳輸","Testing routes. Still using %@."),
    "偏好已保存，下次连接时生效":("偏好已儲存，下次連線時生效","Saved for the next connection."),
    "正在按「%@」连接配对的 Mac…":("正在以「%@」連線至配對的 Mac…","Connecting with %@…"),
    "未能直连，已使用局域网。点「重新连接」可重试":("無法直連，已使用區域網路。按「重新連線」可重試","Using LAN. Choose Reconnect to retry Direct Wi-Fi."),
    "切换会重新连接。":("切換會重新連線。","Changing this reconnects. "),
    "仅使用同一局域网":("僅使用同一區域網路","LAN only."),
    "根据延迟和波动选择路径":("依延遲和抖動選擇路徑","Compares delay and jitter."),
    "直连不可用时走局域网":("直連無法使用時改用區域網路","Falls back to LAN."),
    "连接时比较延迟和波动，选择更稳定的路径":("連線時比較延遲和抖動，選擇較穩定的路徑","Compares latency and jitter to pick the steadier route."),
    "两台 Mac 优先直连，不可用时切到局域网":("兩台 Mac 優先直連，無法直連時切換至區域網路","Prefers Direct Wi-Fi and falls back to LAN."),
    "只通过同一局域网传输，不尝试点对点直连":("僅透過同一區域網路傳輸，不嘗試點對點直連","Uses the local network only, without Direct Wi-Fi."),
    "连接偏好":("連線偏好","Connection"),
    "断线保护":("斷線保護","Dropout protection"),
    "语音完整优先":("語音完整優先","Preserve speech"),
    "由接收端选择，暂停共享即清空":("由接收端選擇，暫停共享即清除","Set by receiver. Pausing clears the buffer."),
    "断线后继续采集，最多缓存 60 秒":("斷線後繼續擷取，最多緩衝 60 秒","Keeps recording for up to 60 s offline."),
    "实时优先，断线不补发":("即時優先，斷線不補傳","Live only. No replay after a dropout."),
    "切换会重新连接。断网后 Pro 最多继续采集 60 秒，仅存于内存。恢复后会补播，声音可能延后。":("切換會重新連線。斷網後，共享端最多繼續擷取 60 秒，僅存於記憶體。恢復後會補播，聲音可能延後。","Changing this reconnects. During a dropout the sender records up to 60 seconds in memory. Replay may delay live audio."),
    "已配对的 Mac":("已配對的 Mac","Paired Mac"),
    "对方已解除配对，本机也已解除。":("對方已取消配對，本機也已取消。","The other Mac unpaired. This Mac is now unpaired too."),
    "无法接收解除配对请求，请检查本地网络权限。":("無法接收取消配對要求，請檢查區域網路權限。","Can’t receive unpair requests. Check local network access."),
    "无法打开共享服务，请检查配对与端口。":("無法開啟共享服務，請檢查配對與連接埠。","Can’t start sharing. Check the pairing and network port."),
    "等待已配对的接收端连接。":("等待已配對的接收端連線。","Waiting for the paired receiver to connect."),
    "点击恢复共享即可重新使用麦克风。":("按一下「繼續共享」即可重新使用麥克風。","Choose Resume to share your microphone again."),
    "正在本机缓存，暂停共享可立即停止并清空。":("正在本機緩衝，暫停共享可立即停止並清除。","Buffering on this Mac. Pause sharing to stop and clear the buffer."),
    "未能删除本机配对信息，请重试。":("無法刪除本機配對資訊，請再試一次。","Couldn’t remove this pairing. Try again."),
    "本机已解除配对，可以重新配对。":("本機已取消配對，可以重新配對。","This Mac is unpaired and ready to pair again."),
    "解除与%@的配对？":("要取消與%@的配對嗎？","Unpair from %@?"),
    "这会停止共享并清空本机音频缓存。将同时通知对方解除配对。如果对方离线，需要在另一台 Mac 上单独解除。":("這會停止共享並清除本機音訊緩衝，同時通知對方取消配對。如果對方離線，需在另一台 Mac 上另外取消配對。","Sharing will stop and this Mac’s audio buffer will be cleared. The other Mac will be notified. If it’s offline, unpair there too."),
    "取消":("取消","Cancel"),
    "解除配对":("取消配對","Unpair"),
    "对方未确认。如仍显示已配对，请在另一台 Mac 上解除。":("對方尚未確認。如仍顯示已配對，請在另一台 Mac 上取消配對。","No confirmation received. If the other Mac still shows a pairing, unpair it there."),
    "对方已确认解除配对。":("對方已確認取消配對。","Both Macs are now unpaired."),
    "对方无法删除记录，请在另一台 Mac 上重试。":("對方無法刪除紀錄，請在另一台 Mac 上再試一次。","Couldn’t remove the pairing on the other Mac. Try again there."),
    "正在后台通知对方，可直接开始新配对。":("正在背景通知對方，可直接開始新配對。","Notifying the other Mac. You can start a new pairing."),
    "打开控制台…":("開啟控制台…","Open Console…"),
    "连接方式":("連線方式","Connection"),
    "VoxLink · 尚未配对":("VoxLink · 尚未配對","VoxLink · Not paired"),
    "已启用 · 意外断线最多缓存 60 秒":("已啟用 · 意外斷線最多緩衝 60 秒","On · Buffers up to 60 s during dropouts"),
    "断线缓存中 · 剩余 %d 秒":("斷線緩衝中 · 剩餘 %d 秒","Buffering · %d s left"),
    "实时优先，断线不缓存":("即時優先，斷線不緩衝","Live only. No offline buffering."),
    "自动重连已关，无法自动补发":("自動重新連線已關閉，無法自動補傳","Auto-reconnect is off. No automatic replay."),
    "缓存过期或发送端已重启，部分语音未恢复":("緩衝已過期或共享端已重新啟動，部分語音未恢復","Some audio expired or the sender restarted."),
    "补播中 · 积压约 %.1f 秒":("補播中 · 落後約 %.1f 秒","Catching up · %.1f s behind"),
    "正在尝试连接 · 断线缓存上限 60 秒":("正在嘗試連線 · 斷線緩衝上限 60 秒","Reconnecting · Up to 60 s buffered"),
    "共享已暂停":("共享已暫停","Paused"),
    "正在共享给 ":("正在共享給 ","Sharing with "),
    "等待 %@ 连接":("等待 %@ 連線","Waiting for %@"),
    "连接已中断":("連線已中斷","Connection lost"),
    "已手动断开":("已手動中斷","Disconnected"),
    "等待重试":("等待重試","Waiting to retry"),
    "正在连接 ":("正在連線 ","Connecting to "),
    "共享端 · ":("共享端 · ","Sender · "),
    "自动重连已开启":("自動重新連線已開啟","Auto-reconnect on"),
    "自动重连已关闭":("自動重新連線已關閉","Auto-reconnect off"),
    "点击重新连接以恢复接收":("按一下「重新連線」以恢復接收","Reconnect to receive audio."),
    "将在 %d 秒后重试":("將在 %d 秒後重試","Retrying in %d s"),
    "请在接收端安装 BlackHole 2ch，然后重新连接。":("請在接收端安裝 BlackHole 2ch，然後重新連線。","Install BlackHole 2ch on the receiver, then reconnect."),
]
