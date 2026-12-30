import Foundation
import ScreenCaptureKit
import UniformTypeIdentifiers
import ImageIO
import AppKit

@MainActor
func recordMenu(window:NSWindow, settings:UserDefaults, state:HeaderState) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    guard let target=content.windows.first(where:{$0.windowID == CGWindowID(window.windowNumber) && $0.owningApplication?.processID == getpid()}) else {throw CocoaError(.fileReadNoSuchFile)}
    let filter=SCContentFilter(desktopIndependentWindow:target)
    let config=SCStreamConfiguration()
    config.width=Int(window.frame.width)
    config.height=Int(window.frame.height)
    config.ignoreShadowsSingleWindow=true
    config.showsCursor=false
    config.scalesToFit=true
    var frames=[(CGImage,Double)]()
    func grab(_ hold:Double) async throws {
        let frame=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        frames.append((frame,hold))
    }
    state.visible=false
    try await Task.sleep(for:.milliseconds(230))
    for mode in ["open","lan","finish","auto","direct","fallback","restore","close"] {
        if mode=="open" {state.visible=true}
        else if mode=="close" {state.visible=false}
        else if mode=="finish" {state.value.switching=false;state.value.route="局域网"}
        else if mode=="fallback" {state.value.switching=false}
        else if mode=="restore" {state.value.switching=false;state.value.route="Wi-Fi 直连"}
        else {settings.set(mode,forKey:"routeMode");state.value.switching = mode != "auto"}
        let epoch=ProcessInfo.processInfo.systemUptime
        repeat {
            let start=ProcessInfo.processInfo.systemUptime
            try await grab(0.04)
            let dt=ProcessInfo.processInfo.systemUptime-start
            if dt < 0.04 { try await Task.sleep(for:.seconds(0.04-dt)) }
            frames[frames.count-1].1 = max(0.04,dt)
        } while ProcessInfo.processInfo.systemUptime-epoch < (mode=="close" ? 0.14 : 0.46)
        if mode != "close" {try await grab(0.75)}
    }

    let url=URL(fileURLWithPath:"preview/menu.gif")
    guard let out=CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,frames.count,nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationSetProperties(out,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for (image,delay) in frames {
        CGImageDestinationAddImage(out,image,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    print("Captured preview frames:",frames.count)
}
