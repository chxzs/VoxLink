import AppKit
let fm=FileManager.default
try fm.createDirectory(atPath:"VoxLink.iconset",withIntermediateDirectories:true)
func rgb(_ v:Int,_ a:CGFloat=1)->NSColor {NSColor(srgbRed:CGFloat(v>>16)/255,green:CGFloat((v>>8)&255)/255,blue:CGFloat(v&255)/255,alpha:a)}
func draw(_ n:Int)->Data {
 let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
 NSGraphicsContext.saveGraphicsState()
 NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
 let ctx=NSGraphicsContext.current!.cgContext
 ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
 let tile=NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:188,yRadius:188)
 ctx.saveGState()
 ctx.setShadow(offset:CGSize(width:0,height:-CGFloat(n)*0.018),blur:CGFloat(n)*0.035,color:rgb(0x05102b,0.36).cgColor)
 rgb(0x122254).setFill();tile.fill();ctx.restoreGState()
 NSGradient(colors:[rgb(0x161043),rgb(0x3437af),rgb(0x1487ec),rgb(0x69edfc)])!.draw(in:tile,angle:56)
 ctx.saveGState();tile.addClip()
 let halo=NSGradient(colors:[rgb(0x6425ff,0.87),rgb(0x6722ff,0)])!
 halo.draw(fromCenter:NSPoint(x:125,y:365),radius:0,toCenter:NSPoint(x:125,y:365),radius:650,options:[])
 rgb(0xffffff,0.07).setFill()
 NSBezierPath(ovalIn:NSRect(x:-250,y:520,width:1550,height:1100)).fill()
 ctx.restoreGState()
 rgb(0xffffff,0.26).setStroke();tile.lineWidth=5;tile.stroke()
 func capsule(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ colors:[Int]){
 let path=NSBezierPath(roundedRect:NSRect(x:x-w/2,y:y-h/2,width:w,height:h),xRadius:w/2,yRadius:w/2)
 ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:-CGFloat(n)*0.009),blur:CGFloat(n)*0.018,color:rgb(0x060f52,0.35).cgColor)
 rgb(colors[0]).setFill();path.fill();ctx.restoreGState()
 NSGradient(colors:colors.map{rgb($0)})!.draw(in:path,angle:90)
 }
 for (j,h) in [142,314,512,350,174].enumerated(){
 capsule(256+CGFloat(j)*128,512,86,CGFloat(h),j>2 ? [0x38eddf,0xc2fffa] : [0xddeaff,0xffffff])
 }
 NSGraphicsContext.restoreGraphicsState()
 return rep.representation(using:.png,properties:[:])!
}
let catalog = URL(fileURLWithPath: "Assets.xcassets", isDirectory: true)
let icons = catalog.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
try fm.createDirectory(at: icons, withIntermediateDirectories: true)
let info: [String: Any] = ["author": "xcode", "version": 1]
var images = [[String: String]]()
for n in [16,32,128,256,512] {for s in 1...2 {
 let d=draw(n*s)
 let size = "\(n)x\(n)"
 let filename = "icon_\(size)" + (s == 2 ? "@2x" : "") + ".png"
 try d.write(to: URL(fileURLWithPath: "VoxLink.iconset/" + filename))
 try d.write(to: icons.appendingPathComponent(filename))
 images.append(["idiom": "mac", "size": size, "scale": "\(s)x", "filename": filename])
}}
try JSONSerialization.data(withJSONObject: ["info": info]).write(to: catalog.appendingPathComponent("Contents.json"))
try JSONSerialization.data(withJSONObject: ["info": info, "images": images]).write(to: icons.appendingPathComponent("Contents.json"))
