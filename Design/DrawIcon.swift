// Run from the project directory with swift Design/DrawIcon.swift.
import AppKit
import ImageIO

for mode in ["F50","F50Dark","F50Tint"] {
    let mono=mode=="F50Tint", dark=mode=="F50Dark"
    let space=CGColorSpace(name:CGColorSpace.sRGB)!
    let g=CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.translateBy(x:0,y:1024);g.scaleBy(x:1,y:-1)
    func c(_ rgb:Int,_ alpha:CGFloat=1)->CGColor{
        CGColor(colorSpace:space,components:[CGFloat(rgb>>16)/255,CGFloat((rgb>>8)&255)/255,CGFloat(rgb&255)/255,alpha])!
    }
    func rr(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->CGPath{
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    func paint(_ p:CGPath,_ col:CGColor){g.addPath(p);g.setFillColor(col);g.fillPath()}
    func gradient(_ path:CGPath,_ colors:[CGColor]){
        let rect=path.boundingBox
        g.saveGState();g.addPath(path);g.clip()
        g.drawLinearGradient(CGGradient(colorsSpace:space,colors:colors as CFArray,locations:nil)!,start:CGPoint(x:rect.midX,y:rect.minY),end:CGPoint(x:rect.midX,y:rect.maxY),options:[])
        g.restoreGState()
    }
    gradient(rr(0,0,1024,1024,0),mono ? [c(0x212121),c(0x000000)] : dark ? [c(0x171B31),c(0x07081A)]:[c(0x293958),c(0x10162C)])
    // A rounded wordmark with three ascending signal bars.
    let font=NSFont.systemFont(ofSize:415,weight:.black)
    let face=NSFont(descriptor:font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor,size:415)!
    let line=CTLineCreateWithAttributedString(NSAttributedString(string:"F50",attributes:[.font:face]))
    let bounds=CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
    g.saveGState()
    g.translateBy(x:512-bounds.midX,y:585+bounds.midY)
    g.scaleBy(x:1,y:-1)
    g.textMatrix = .identity
    g.setTextDrawingMode(.clip)
    CTLineDraw(line,g)
    gradient(rr(bounds.minX-8,bounds.minY-8,bounds.width+16,bounds.height+16,0),mono ? [c(0xCCCCCC),c(0xFFFFFF)]:[c(0x9BC7FF),c(0xFFFFFF)])
    g.restoreGState()
    for (i,rgb) in [0xFCACDC,0xBCDFFF,0xC5FA88].enumerated(){
        let height=CGFloat(73+i*52)
        paint(rr(595+CGFloat(i)*79,376-height,60,height,30),c(mono ? 0xFFFFFF:rgb))
    }
    let url=URL(fileURLWithPath:"App/Assets.xcassets/AppIcon.appiconset/"+mode+".png")
    let dst=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dst,g.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dst))
}
