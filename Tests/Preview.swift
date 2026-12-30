import SwiftUI
import AVFoundation
import AppKit
@main struct TestWindow {
    @MainActor static func main() throws {
        let signedWave="https://suno-data-uploads.s3.amazonaws.com/studio/uploads/01234567-89ab-cdef-0123-456789abcdef.wav?response-content-type=audio%2Fwav&Signature=stub%3D"
        precondition(sunoURL(signedWave,download:true)?.absoluteString==signedWave)
        precondition(sunoURL(signedWave)==nil)
        precondition(sunoURL(signedWave.replacingOccurrences(of:"/studio/",with:"/unknown/"),download:true)==nil)
        print("PASS Suno Studio signed WAV preserved and restricted to downloads")

        _=NSApplication.shared
        let s=Session(), remote=Remote()
        let folder=URL(fileURLWithPath:CommandLine.arguments[1])
        let test=folder.appendingPathComponent("Percussion.wav")
        defer{try? FileManager.default.removeItem(at:test)}
        for k in 0..<17 {
            s.tab=k%3
            if k==3 {
                do {
                    let fmt=AVAudioFormat(standardFormatWithSampleRate:48000,channels:1)!
                    var cfg=fmt.settings;cfg[AVLinearPCMIsNonInterleaved]=false
                    let buf=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:720000)!
                    buf.frameLength=720000
                    for i in 0..<720000 {buf.floatChannelData![0][i]=0}
                    for j in 0..<32 {
                        let offset=j*22500+(j%4==0 && j>0 ? j*35:0)
                        for k in 0..<6500 {buf.floatChannelData![0][offset+k]=Float(exp(-Double(k)/1900)*(j%4==0 ? 0.7:0.27))}
                    }
                    let f=try AVAudioFile(forWriting:test,settings:cfg)
                    try f.write(from:buf); if #available(macOS 15.0,*) {f.close()}
                }
                s.guide=try AudioScan(test);s.files=[test];s.names=["Percussion"];s.outPoint="15";s.mode = .drift;s.detect();s.note=""
            }
            if k==4 {
                remote.active=true;remote.balance=30;remote.downloads=4
                remote.message="Connected  •  session only"
                remote.tracks=[SongRow(id:"local",title:"Loop test",seconds:15,stream:nil,page:nil,status:"ready")]
                remote.selectionPrompt="Dry house drums, tight kick and crisp hats. Leave room for the bass."
                remote.offered=[Tool(name:"sounds-create",label:"Create loop / sound",help:"",schema:"{}",fields:[]),Tool(name:"audio-create",label:"Create music",help:"",schema:"{}",fields:[])]
            }
            if k==5 || k==6 || k==7 || k==8 {s.tab=0}
            if k==5{
                s.results=[test,folder.appendingPathComponent("Bass.wav"),folder.appendingPathComponent("Keys.wav")]
                s.files=s.results;s.names=["Percussion","Bass","Keys"]
                s.estimate=Estimate(tempo:128,confidence:97,start:0,end:15,bars:8,mode:"drift",pins:[],ok:true,detail:"")
            }
            if k==7 {s.routing=true}
            if k==8 {s.manualTiming=true;s.results=[]}
            if k==9 || k==10 {
                s.tab=1;remote.libraryMode=true
                remote.tracks=["Percussion","Drum loop","Keys"].enumerated().map{i,title in
                    SongRow(id:String(i),title:title,seconds:Double(15+i*15),stream:"https://cdn1.suno.ai/synthetic.mp3",page:nil,status:"ready")
                }
                if k==10 {
                    remote.expanded=true;remote.message="Draft ready. Review it before sending."
                    remote.offered=[Tool(name:"sounds-create",label:"Create loop",help:"Use the current selection.",schema:"{}",fields:[])]
                    remote.choice="sounds-create";remote.raw=true
                }
            }
            if k>=11{
                s.tab=1;remote.libraryMode=false;remote.expanded=false;remote.message="";remote.proposal=nil;remote.raw=false
                remote.offered=[Tool(name:"sounds-create",label:"Create loop / sound",help:"",schema:"{}",fields:[]),Tool(name:"audio-create",label:"Create music",help:"",schema:"{}",fields:[])]
            }
            if k==11{remote.selectionPrompt="Dry drums and crisp offbeat hats."}
            if k==12{
                remote.receive(try JSONDecoder().decode(Answer.self,from:Data(#"{"event":"review","ticket":"demo","kind":"loop","review":"Seamless instrumental loop, 128 BPM, 8 bars in 4/4. Dry house drums, tight kick and crisp hats. Leave room for the bass.\n\nBPM   128\nDuration seconds   15\nSound type   loop"}"#.utf8)))
            }
            if k==13||k==14{remote.kind=2;remote.selectionPrompt="موسيقى هادئة بإيقاع خفيف وباص دافئ";s.pinned=false}
            if k==15 {remote.kind=1;remote.canCheck=true;remote.message="Processing in Suno. Check progress below."}
            if k==16 {remote.kind=0;remote.canCheck=false;remote.selectionPrompt="";s.pinned=true}
            s.large=k==13;s.compact=k==6||k==11
            let w:CGFloat=s.compact ? 446:s.large ? 644:(k==8 || k==14) ? 406:432, h:CGFloat=s.compact ? 54:s.large ? 694:(k==8 || k==14) ? 383:470
            let host=NSHostingView(rootView:BarlineView(s:s,remote:remote).environment(\.colorScheme,.dark).frame(width:w,height:h))
            host.appearance=NSAppearance(named:.darkAqua)
            host.frame=NSRect(x:0,y:0,width:w,height:h)
            host.layoutSubtreeIfNeeded()
            guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(w)*2,pixelsHigh:Int(h)*2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else {throw BarError("No bitmap")}
            bitmap.size=host.bounds.size
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:folder.appendingPathComponent("screen\(k).png"))
        }
    }
}
