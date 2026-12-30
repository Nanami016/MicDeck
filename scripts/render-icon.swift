// MicDeck Carbon icon: original geometry, reproducing the selected four-bar design.
import AppKit
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let sizes: [(String,Int)] = [("icon_16x16.png",16),("icon_16x16@2x.png",32),("icon_32x32.png",32),("icon_32x32@2x.png",64),("icon_128x128.png",128),("icon_128x128@2x.png",256),("icon_256x256.png",256),("icon_256x256@2x.png",512),("icon_512x512.png",512),("icon_512x512@2x.png",1024)]
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: alpha)
}
func fill(_ rect: NSRect, radius: CGFloat, color c: NSColor) {
    c.setFill(); NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill()
}
for (name,pixels) in sizes {
    let n = CGFloat(pixels)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    NSGraphicsContext.current?.cgContext.clear(CGRect(x:0,y:0,width:n,height:n))
    let background = NSRect(x:0,y:0,width:n,height:n).insetBy(dx:n*0.045,dy:n*0.045)
    fill(background.offsetBy(dx:0,dy:-n*0.02),radius:n*0.205,color:color(0x000000,0.13))
    fill(background,radius:n*0.205,color:color(0x191919))
    let border=NSBezierPath(roundedRect:background,xRadius:n*0.205,yRadius:n*0.205)
    color(0x373737).setStroke();border.lineWidth=max(0.5,n*0.006);border.stroke()
    let unit=n/25
    let bars: [(CGFloat,CGFloat,CGFloat,CGFloat)] = [(3,7,2,4.5),(6.5,3,2,12),(10,5.5,2,7.5),(13,7.5,2,3)]
    for (x,y,w,h) in bars { fill(NSRect(x:n/2+(x-9)*unit,y:n/2+(9-y-h)*unit,width:w*unit,height:h*unit),radius:max(0.3,n*0.0065),color:color(0xFFF000)) }
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name))
}
