import Foundation
let examples:[([String],AppLanguage)]=[
    (["zh-Hans-CN"],.simplified),(["zh-CN"],.simplified),(["zh-SG"],.simplified),
    (["zh-Hant"],.traditional),(["zh-TW"],.traditional),(["zh-HK"],.traditional),
    (["zh-MO"],.traditional),(["yue-HK"],.traditional),
    (["en-GB","zh-Hans"],.english),(["fr-FR","zh-TW"],.traditional),(["de"],.english)]
for (codes,expected) in examples {
    let result=AppLanguage.resolve(codes)
    guard result==expected else { print("FAIL",codes,result,expected);exit(1) }
}
print("PASS language priority and Chinese variants")
let name="local.voxlink.language.test."+UUID().uuidString
let prefs=UserDefaults(suiteName:name)!
defer {prefs.removePersistentDomain(forName:name)}
let languages=Languages(prefs)
precondition(languages.choice == .system)
for language in [AppLanguage.english,.traditional,.simplified,.system] {
    languages.select(language)
    let restored=Languages(prefs)
    precondition(restored.choice==language && restored.effective==languages.effective)
    precondition(restored.text("Studio MacBook Pro")=="Studio MacBook Pro")
    if language == .english {precondition(restored.text("接收端")=="Receiver")}
    if language == .traditional {precondition(restored.text("仅局域网")=="僅區域網路")}
}
print("PASS per-Mac preferences, relaunch, system reset and device names")
let format=try! NSRegularExpression(pattern:"%[.0-9]*[df@]")
func placeholders(_ value:String)->[String] {
    format.matches(in:value,range:NSRange(value.startIndex...,in:value)).map{(value as NSString).substring(with:$0.range)}
}
for (key,value) in translations {
    precondition(placeholders(key)==placeholders(value.english) && placeholders(key)==placeholders(value.traditional))
    precondition(value.english.range(of:"[一-龥]",options:.regularExpression)==nil)
}
print("PASS",translations.count,"translations and all format arguments")
