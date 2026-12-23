import AppKit
let args = CommandLine.arguments
let image=NSImage(size:NSSize(width:512,height:512))
image.lockFocus()
let rgb=Int(args[1],radix:16)!
let color=NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
let box=NSBezierPath(roundedRect:NSRect(x:42,y:42,width:428,height:428),xRadius:100,yRadius:100)
NSGradient(starting:color.blended(withFraction:0.2,of:.white)!,ending:color)!.draw(in:box,angle:-75)
// A rosette of overlapping curved ribbons, drawn entirely with AppKit.
let variant=Int(args[2])!
let countRibbons=4+variant
let center=NSPoint(x:256,y:256)
for i in 0..<countRibbons {
    let ribbon=NSBezierPath()
    ribbon.move(to:NSPoint(x:14,y:25))
    ribbon.curve(to:NSPoint(x:82,y:126),controlPoint1:NSPoint(x:20,y:90),controlPoint2:NSPoint(x:60,y:152))
    ribbon.curve(to:NSPoint(x:40,y:8),controlPoint1:NSPoint(x:113,y:90),controlPoint2:NSPoint(x:90,y:35))
    ribbon.close()
    let transform=NSAffineTransform()
    transform.translateX(by:center.x,yBy:center.y)
    transform.rotate(byDegrees:CGFloat(i)*360/CGFloat(countRibbons))
    ribbon.transform(using:transform as AffineTransform)
    NSColor.white.withAlphaComponent(0.55+0.45*CGFloat(i)/CGFloat(countRibbons)).setFill()
    ribbon.fill()
}
image.unlockFocus()
let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
let png=bitmap.representation(using:.png,properties:[:])!
func count(_ n:Int) -> Data {var x=UInt32(n).bigEndian;return Data(bytes:&x,count:4)}
var data=Data("icns".utf8)
data.append(count(16+png.count))
data.append(Data((bitmap.pixelsWide==1024 ? "ic10":"ic09").utf8))
data.append(count(8+png.count))
data.append(png)
try data.write(to:URL(fileURLWithPath:args[3]))
