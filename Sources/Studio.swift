import Foundation
import AppKit
import JavaScriptCore
import SwiftUI
import AVFoundation

struct Estimate:Decodable {
    var tempo:Double, confidence:Int, start:Double, end:Double, bars:Int
    var mode:String, pins:[[Double]], ok:Bool, detail:String
}
// The A and B playheads follow the same musical position through each warp marker.
struct CompareMap {
    let points:[(Double,Double)]
    init(range:Region,mode:Align,start:Double,end:Double,rate:Double,pins:[Pin]){
        var pairs=[(0.0,start)]
        if mode == .drift {
            for pin in pins.sorted(by:{$0.beat<$1.beat}) {
                pairs.append((pin.beat*60/range.bpm,Double(pin.sample)/rate))
            }
        }
        let target=mode == .trim ? min(range.duration,end-start):range.duration
        pairs.append((target,mode == .trim ? start+target:end))
        points=pairs
    }
    func position(_ time:Double,original:Bool)->Double{
        let pts=original ? points.map{($0.1,$0.0)}:points
        for (a,b) in zip(pts,pts.dropFirst()) where time<=b.0 {
            return a.1+max(0,time-a.0)*(b.1-a.1)/max(0.0000001,b.0-a.0)
        }
        return pts.last?.1 ?? 0
    }
}
enum StudioEngine {
    static func call(_ name:String,_ values:[String:Any])throws->Any {
        let script=Bundle.main.url(forResource:"engine",withExtension:"js") ?? URL(fileURLWithPath:"Shared/engine.js")
        guard let ctx=JSContext() else {throw BarError("Timing engine unavailable.")}
        var issue:String?
        ctx.exceptionHandler={_,e in issue=e?.toString()}
        ctx.evaluateScript(try String(contentsOf:script,encoding:.utf8))
        let response=ctx.objectForKeyedSubscript("BarlineEngine")?.invokeMethod(name,withArguments:[values])
        if let err=issue {throw BarError(err)}
        guard let result=response?.toObject() else {throw BarError("No response from the Barline engine.")}
        return result
    }
    static func estimate(_ scan:AudioScan,_ r:Region)throws->Estimate {
        try r.valid()
        let events=scan.transients.map{[Double($0.0),Double($0.1)]}
        let data=try call("analyse",["events":events,"liveStart":scan.liveStart,"rate":scan.rate,"seconds":scan.seconds,"bpm":r.bpm,"beats":r.beats,"meter":r.meter])
        return try JSONDecoder().decode(Estimate.self,from:JSONSerialization.data(withJSONObject:data))
    }
    static func template()->URL? {
        let fm=FileManager.default
        var candidates=[URL]()
        if let installed=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.image-line.flstudio"){candidates.append(installed)}
        for root in fm.urls(for:.applicationDirectory,in:.allDomainsMask) {
            let apps=(try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? []
            candidates += apps.filter{$0.lastPathComponent.hasPrefix("FL Studio") && $0.pathExtension=="app"}.sorted{$0.lastPathComponent>$1.lastPathComponent}
        }
        for app in candidates {
            let url=app.appendingPathComponent("Contents/Resources/FL/Data/Templates/Empty/Empty.flp")
            if fm.fileExists(atPath:url.path){return url}
        }
        return nil
    }
    static func clean(_ filename:String)->String {
        let full=(filename as NSString).deletingPathExtension
        let s=full.components(separatedBy:" • ").first ?? full
        let name=s.replacingOccurrences(of:"^[0-9]{2} ",with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty ? "Stem":String(name.prefix(55))
    }
    static func pack(_ files:[URL], template:URL, range:Region, padded:Bool, names:[String])throws->URL {
        try range.valid()
        let fm=FileManager.default
        guard let first=files.first,files.count<=48,names.count==files.count,template.lastPathComponent.lowercased()=="empty.flp",
              let sz=try template.resourceValues(forKeys:[.fileSizeKey]).fileSize,sz<2_000_000 else {throw BarError("Choose FL Studio’s original Empty.flp.")}
        let host=first.deletingLastPathComponent(), id=String(UUID().uuidString.prefix(8))
        let dir=host.appendingPathComponent(".packing-"+id,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer{try? fm.removeItem(at:dir)}
        let title="Barline "+String(format:"%g",range.bpm)+" BPM"
        let dest=host.appendingPathComponent(title+" "+id+".zip")
        var entries=[[String:String]](), paths=["Barline.flp"]
        var expected:Int64?
        for (index,src) in files.enumerated(){
            let input=try AudioScan.open(src)
            if expected==nil {expected=input.length}
            guard input.length==expected,abs(input.processingFormat.sampleRate * (range.duration+(padded ? range.start*60/range.bpm:0))-Double(input.length))<1.1 else {
                throw BarError("The render no longer matches this range. Render the stems again.")
            }
            let plain=names[index].trimmingCharacters(in:.whitespacesAndNewlines)
            let name=plain.isEmpty ? clean(src.lastPathComponent) : String(plain.prefix(48))
            let ascii=name.folding(options:[.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"[^A-Za-z0-9 _-]+",with:"",options:.regularExpression)
            let file=String(format:"%02d ",index+1)+(ascii.isEmpty ? "Stem":String(ascii.prefix(48)))+".wav"
            let dst=dir.appendingPathComponent(file)
            do {try fm.linkItem(at:src,to:dst)} catch {try fm.copyItem(at:src,to:dst)}
            entries.append(["name":name,"file":file]); paths.append(file)
        }
        let result=try call("project",["template":Array(try Data(contentsOf:template)), "files":entries,"bpm":range.bpm,"beats":range.beats,"meter":range.meter,"start":range.start,"padded":padded,"title":title])
        guard let bytes=result as? [NSNumber],bytes.count>128 else {throw BarError("FL project could not be prepared.")}
        try Data(bytes.map{$0.uint8Value}).write(to:dir.appendingPathComponent(paths[0]),options:.atomic)
        let zip=Process()
        zip.executableURL=URL(fileURLWithPath:"/usr/bin/zip");zip.currentDirectoryURL=dir
        zip.arguments=["-q","-0","-X","Barline.zip"]+paths
        try zip.run();zip.waitUntilExit()
        guard zip.terminationStatus==0 else{throw BarError("Cannot package the project. Check free space.")}
        try fm.moveItem(at:dir.appendingPathComponent("Barline.zip"),to:dest)
        return dest
    }
}

struct StemDrag:NSViewRepresentable {
    let files:[URL]
    final class Drag:NSView,NSDraggingSource {
        var urls=[URL]()
        override func mouseDown(with event:NSEvent) {}
        override func mouseDragged(with event:NSEvent) {
            guard !urls.isEmpty else{return}
            let point=convert(event.locationInWindow,from:nil)
            let items=urls.enumerated().map{index,url->NSDraggingItem in
                let item=NSDraggingItem(pasteboardWriter:url as NSURL)
                let icon=NSWorkspace.shared.icon(forFile:url.path)
                item.setDraggingFrame(NSRect(x:point.x+CGFloat(index%6)*3,y:point.y-CGFloat(index%6)*3,width:34,height:34),contents:icon)
                return item
            }
            beginDraggingSession(with:items,event:event,source:self)
        }
        func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation{.copy}
    }
    func makeNSView(context:Context)->Drag {let view=Drag();view.urls=files;return view}
    func updateNSView(_ view:Drag,context:Context){view.urls=files}
}
enum AudioImport {
    static let formats:Set<String>=["wav","wave","mp3","m4a"]
    // Decode compressed audio once before sample-indexed editing.
    static func prepare(_ urls:[URL],root:URL)throws->[URL] {
        let fm=FileManager.default, dir=root.appendingPathComponent("Import-"+UUID().uuidString,isDirectory:true)
        var outputs=[URL]()
        do {
            for (i,url) in urls.enumerated(){
                guard formats.contains(url.pathExtension.lowercased()) else {throw BarError("Use WAV, MP3 or M4A files.")}
                if ["wav","wave"].contains(url.pathExtension.lowercased()){outputs.append(url);continue}
                try fm.createDirectory(at:dir,withIntermediateDirectories:true)
                let f=try AudioScan.open(url)
                let label=String(url.deletingPathExtension().lastPathComponent.prefix(44))
                let outURL=dir.appendingPathComponent(String(format:"%02d ",i+1)+label+".wav")
                let channels=Int(f.processingFormat.channelCount)
                let cfg:[String:Any]=[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:f.processingFormat.sampleRate,AVNumberOfChannelsKey:channels,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false]
                do {try autoreleasepool{
                    let out=try AVAudioFile(forWriting:outURL,settings:cfg,commonFormat:.pcmFormatFloat32,interleaved:false)
                    guard let buf=AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:32768) else{throw BarError("Decode buffer unavailable.")}
                    var frames=0
                    while true {
                        buf.frameLength=0;try f.read(into:buf)
                        if buf.frameLength==0{break}
                        frames+=Int(buf.frameLength)
                        guard frames<=AudioScan.cap else{throw BarError("Audio too long to decode.")}
                        try out.write(from:buf)
                    }
                    guard frames>128 else{throw BarError("No decodable audio in this file.")}
                    if #available(macOS 15.0,*) {out.close()}
                }} catch {
                    guard let bin=["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg","/opt/local/bin/ffmpeg"].first(where:fm.isExecutableFile) else {
                        throw BarError("The Mac codec could not read this file. Install FFmpeg or export a PCM WAV.")
                    }
                    let proc=Process()
                    proc.executableURL=URL(fileURLWithPath:bin)
                    proc.arguments=["-y","-nostdin","-v","error","-protocol_whitelist","file","-f",url.pathExtension.lowercased()=="m4a" ? "mov":"mp3","-i",url.path,"-map","0:a:0","-t",String(Double(AudioScan.cap+1)/f.processingFormat.sampleRate),"-map_metadata","-1","-c:a","pcm_f32le",outURL.path]
                    proc.standardError=FileHandle.nullDevice
                    try proc.run();proc.waitUntilExit()
                    guard proc.terminationStatus==0 else{throw BarError("The file could not be decoded. Choose a local, unprotected file.")}
                }
                _=try AudioScan.open(outURL);outputs.append(outURL)
            }
            return outputs
        } catch {try? fm.removeItem(at:dir);throw error}
    }
}
