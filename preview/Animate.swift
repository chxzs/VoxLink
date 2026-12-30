import Foundation
import ScreenCaptureKit
import UniformTypeIdentifiers
import ImageIO
import AppKit

@MainActor
func recordSwitches(window:NSWindow, settings:UserDefaults) async throws {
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
    try await grab(0.75)
    for mode in ["balanced","stable","low"] {
        settings.set(mode,forKey:"bufferMode")
        let epoch=ProcessInfo.processInfo.systemUptime
        repeat {
            let start=ProcessInfo.processInfo.systemUptime
            try await grab(0.04)
            let dt=ProcessInfo.processInfo.systemUptime-start
            if dt < 0.04 { try await Task.sleep(for:.seconds(0.04-dt)) }
            frames[frames.count-1].1 = max(0.04,dt)
        } while ProcessInfo.processInfo.systemUptime-epoch < 0.46
        try await grab(0.85)
    }
    window.orderOut(nil)
    let url=URL(fileURLWithPath:"modes.gif")
    guard let out=CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,frames.count,nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationSetProperties(out,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for (image,delay) in frames {
        CGImageDestinationAddImage(out,image,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    print("Captured preview frames:",frames.count)
}
