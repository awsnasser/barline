import Foundation
import AVFoundation

@main struct AudioTest {
    static func check(_ v:Bool,_ msg:String) {if !v { fatalError("FAIL "+msg) } }
    static func main() throws {
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:tmp)}
        let wire=FLPosition([240,125]+Array("BL1,128125,96,384,1536,4608,1540,1,0".utf8)+[247])
        check(wire?.bpm==128.125 && wire?.start==16 && wire?.length==32 && wire?.beatsPerBar==4,"FL packet")
        check(FLPosition([240,125,247])==nil,"garbled MIDI")
        for rate in [44100.0,48000.0] {
            let bpm=128.0, beat=rate*60/bpm, start=Int(0.084*rate), length=Int((beat*32).rounded()), n=start+length
            let offsets=[0,0.042,-0.032,0.061,-0.050,0.078,-0.015,0.037]
            let hits=(0..<8).map{start+Int((Double($0*4)*beat+offsets[$0]*rate).rounded())}
            func file(_ name:String,_ gain:Float,_ count:Int,tone:Bool=false) throws -> URL {
                let url=tmp.appendingPathComponent(name+".wav")
                let fmt=AVAudioFormat(standardFormatWithSampleRate:rate,channels:2)!
                let a=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:UInt32(count))!
                a.frameLength=UInt32(count)
                for c in 0...1 {
                    let p=a.floatChannelData![c]
                    for j in 0..<count { p[j]=tone ? 0.25*Float(sin(2*Double.pi*440*Double(j)/rate)) : 0 }
                    if !tone {for h in hits where h<count {p[h]=gain*(c==0 ? 1 : -0.5)}}
                }
                var settings=fmt.settings; settings[AVLinearPCMIsNonInterleaved]=false; let f=try AVAudioFile(forWriting:url,settings:settings)
                try f.write(from:a);return url
            }
            let a=try file("ref",0.75,n), b=try file("stem",-0.375,n)
            let scan=try AudioScan(a), r=Region(bpm:bpm,start:16,beats:32,meter:4)
            check(scan.transients.first?.0==start,"leading offset")
            let pins=scan.detect(in:r,from:start,to:n)
            check(pins.count==7 && pins.map{$0.sample}==Array(hits.dropFirst()),"detected bars")
            let plan=try GridRender(scan:scan,region:r,align:.drift,from:start,to:n,pins:pins,padding:true)
            let files=try plan.render([a,b],root:tmp)
            let x=try AudioScan.read(AudioScan.open(files[0])), y=try AudioScan.read(AudioScan.open(files[1]))
            check(x.frameLength==UInt32((48*beat).rounded()),"sample count")
            let ref=x.floatChannelData![0], other=y.floatChannelData![0]
            var count=0
            for i in 0..<Int(x.frameLength) {
                if abs(ref[i])>0.1 {count+=1}
                check(ref[i] == -2*other[i] && ref[i] == -2*x.floatChannelData![1][i],"stem & channel relationships")
            }
            for i in 0..<8 {
                let pt=Int((Double(16+4*i)*beat).rounded())
                check(ref[pt] > 0.70,"missing bar \(i)")
            }
            check(count==8,"duplicate or missing attacks")
            let cut=try GridRender(scan:scan,region:r,align:.trim,from:start,to:n,pins:[],padding:false)
            let cutFile=try cut.render([a],root:tmp)[0]
            let c=try AudioScan.read(AudioScan.open(cutFile))
            check(c.frameLength==length && c.floatChannelData![0][0]==0.75,"trim count")
            let tone=try file("tone",1,n,tone:true)
            let tc=try AudioScan(tone), fr=Region(bpm:132.4,start:0,beats:32,meter:4)
            let speed=try GridRender(scan:tc,region:fr,align:.fit,from:0,to:n,pins:[],padding:false)
            let pitch=try AudioScan.read(AudioScan.open(speed.render([tone],root:tmp)[0]))
            var zero=0; let s=pitch.floatChannelData![0]
            for i in 1..<Int(pitch.frameLength) where s[i]>=0 && s[i-1]<0 {zero+=1}
            check(abs(Double(zero)/fr.duration-440)<1.0,"pitch on tone")
            var blocked=false
            do {_=try plan.render([a,try file("diff",1,n-1)],root:tmp)} catch {blocked=true}
            check(blocked,"inconsistent group length")
            print("PASS",Int(rate),"Hz | 84 ms lead | 8 hits up to 78 ms drift | 0 sample offset at tested anchors | stereo + 2 linked files | pitch",Double(zero)/fr.duration,"Hz | mixed lengths rejected")
        }
    }
}
