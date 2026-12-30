import CoreGraphics
import ImageIO
import Foundation
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for multiplier in [1,2] {
        let size=n*multiplier
        let context=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale=CGFloat(size)/1024
        context.scaleBy(x:scale,y:scale)
        func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ r:Double){
            context.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil))
            context.fillPath()
        }
        context.setFillColor(red:0.08,green:0.085,blue:0.1,alpha:1)
        rect(58,58,908,908,207)
        for (index,h) in [126.0,274.0,510.0,302.0,570.0,382.0,184.0].enumerated() {
            if index==4 {context.setFillColor(red:1,green:0.45,blue:0.14,alpha:1)} else{context.setFillColor(gray:0.95,alpha:1)}
            rect(182+Double(index)*100,512-h/2,60,h,30)
        }
        let name="icon_\(n)x\(n)"+(multiplier==1 ? "" : "@2x")+".png"
        let dst=CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(dst,context.makeImage()!,nil);CGImageDestinationFinalize(dst)
    }
}
func element(_ key:String,_ payload:Data)->Data {
    var size=UInt32(payload.count+8).bigEndian
    return Data(key.utf8)+withUnsafeBytes(of:&size){Data($0)}+payload
}
var collection=Data()
for (name,base) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")] {
    let data=try Data(contentsOf:folder.appendingPathComponent("icon_\(base).png"))
    collection.append(element(name,data))
}
try element("icns",collection).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
