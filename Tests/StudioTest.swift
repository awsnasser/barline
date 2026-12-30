import Foundation
import AVFoundation
@main struct StudioTest {
 static func main() throws {
    let provided=CommandLine.arguments.count>1
    let root=provided ? URL(fileURLWithPath:CommandLine.arguments[1]):FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer{if !provided {try? FileManager.default.removeItem(at:root)}}
    let input=root.appendingPathComponent("Reference.wav")
    let fmt=AVAudioFormat(standardFormatWithSampleRate:48000,channels:1)!
    let pcm=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:730000)!
    pcm.frameLength=730000
    let samples=pcm.floatChannelData![0]
    samples.initialize(repeating:0,count:730000)
    for k in 0..<32{samples[4032+k*22500]=k%4==0 ? 0.55:0.38}
    var cfg=fmt.settings;cfg[AVLinearPCMIsNonInterleaved]=false
    try autoreleasepool{let wav=try AVAudioFile(forWriting:input,settings:cfg);try wav.write(from:pcm);if #available(macOS 15.0,*){wav.close()}}
    let scan=try AudioScan(input),grid=Region(bpm:128,start:0,beats:32,meter:4)
    let e=try StudioEngine.estimate(scan,grid)
    print("Pulse",e.tempo,e.start,e.bars,e.mode,e.confidence)
    guard e.ok && e.tempo==128 && e.bars==8 && abs(e.start-0.084)<0.0002 && e.mode=="trim" else{throw BarError("Analysis mismatch")}
    print("PASS 128 BPM pulse with an 84 ms offset and 8 bars")
    let drift=CompareMap(range:grid,mode:.drift,start:0.084,end:15.084,rate:48000,pins:[Pin(beat:4,sample:96000)])
    guard drift.position(1.875,original:false)==2.0,abs(drift.position(2,original:true)-1.875)<1e-8 else {throw BarError("Comparison map mismatch")}
    for n in 0...100{
        let cursor=15*Double(n)/100
        let inverse=drift.position(drift.position(cursor,original:false),original:true)
        guard abs(inverse-cursor)<1e-8 else{throw BarError("Comparison map roundtrip")}
    }
    print("PASS A/B cursor switches through a displaced bar and back")
    if provided {
        let urls=["A.wav","B.mp3","C.m4a"].map{root.appendingPathComponent($0)}
        let converted=try AudioImport.prepare(urls,root:root)
        var rendered=[URL]()
        for f in converted {
            let guide=try AudioScan(f)
            print("Source",f.lastPathComponent,guide.frames,guide.rate)
            let plan=try GridRender(scan:guide,region:grid,align:.trim,from:0,to:guide.frames,pins:[],padding:false)
            let dir=root.appendingPathComponent("Media",isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let out=dir.appendingPathComponent("test-"+String(rendered.count)+".wav")
            try plan.process(f,output:out)
            rendered.append(out)
        }
        let pack=try StudioEngine.pack(rendered,template:URL(fileURLWithPath:CommandLine.arguments[2]),range:grid,padded:false,names:["Kick","Suno Hook","Hat"])
        print("PACK",pack.path)
    }
 }
}
