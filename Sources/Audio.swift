import Foundation
import AVFoundation

enum Align: String, CaseIterable, Identifiable {
    case trim = "Trim / pad", fit = "Fit length", drift = "Fix drift"
    var id: String { rawValue }
}
struct Region {
    var bpm:Double = 128, start:Double = 0, beats:Double = 32
    var meter:Int = 4
    var duration:Double { beats * 60 / bpm }
    func valid() throws {
        guard (10...999).contains(bpm), (0...100000).contains(start), beats > 0, duration >= 0.1,
              duration <= 900, (1...16).contains(meter) else {throw BarError("Choose a fixed tempo and a range of 0.1 seconds to 15 minutes.")}
    }
}
struct Pin: Equatable {
    var beat: Double
    var sample: Int
}
struct AudioScan {
    let url: URL
    let frames: Int
    let rate: Double
    let peaks: [Float]
    let liveStart:Bool
    let transients: [(Int,Float)]
    var seconds:Double { Double(frames)/rate }
    static let cap = 44_000_000
    static func open(_ url:URL) throws -> AVAudioFile {
        let f = try AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false)
        guard (1...2).contains(f.processingFormat.channelCount), (8000...192000).contains(f.processingFormat.sampleRate),
              f.length > 128, f.length<=cap else {throw BarError("Use mono or stereo PCM WAV, up to 44 million frames per file (about 15 min at 48 kHz).")}
        return f
    }
    static func read(_ f: AVAudioFile) throws -> AVAudioPCMBuffer {
        guard let a = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:AVAudioFrameCount(f.length)) else {throw BarError("Unable to allocate this clip.")}
        // A PCM reader can return a partial block, especially with 32-bit mono WAV.
        try f.read(into:a)
        while Int64(a.frameLength)<f.length {
            let remain=AVAudioFrameCount(f.length)-a.frameLength
            guard let tail=AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:min(remain,32768)) else {throw BarError("Cannot allocate the remaining audio.")}
            try f.read(into:tail)
            guard tail.frameLength>0, let src=tail.floatChannelData,let dst=a.floatChannelData else {throw BarError("Incomplete audio. Wait for the export to finish.")}
            for c in 0..<Int(f.processingFormat.channelCount) {
                dst[c].advanced(by:Int(a.frameLength)).update(from:src[c],count:Int(tail.frameLength))
            }
            a.frameLength+=tail.frameLength
        }
        guard a.floatChannelData != nil else {throw BarError("Use an uncompressed PCM WAV.")}
        return a
    }
    init(_ url:URL) throws {
        let f = try Self.open(url), buffer = try Self.read(f)
        self.url = url; let n = Int(f.length); frames=n; rate=f.processingFormat.sampleRate
        let p = buffer.floatChannelData!, right = Int(f.processingFormat.channelCount) - 1
        var waveform = [Float](repeating:0,count:1024), events = [(Int,Float)]()
        let hop = max(1,Int(rate*0.002))
        var floor: Float = 0, prev:Float = 0, peak:Float = 0
        for i in stride(from:0,to:n,by:hop) {
            var amp:Float = 0, edge:Float = 0, eventIndex = i
            for j in i..<min(i+hop,n) {
                let a = max(abs(p[0][j]),abs(p[right][j]))
                guard a.isFinite else {throw BarError("This audio contains invalid samples. Re-export it as WAV.")}
                amp = max(amp,a)
                if a-prev>edge { edge=a-prev; eventIndex=j }
                prev=a
                let k = j*waveform.count/n
                waveform[k] = max(waveform[k],a)
            }
            let strength = max(0,amp-floor*1.4)
            if strength>0.0002 && strength>0.18*amp {
                if let last=events.last, eventIndex-last.0 < hop*10 {
                    if last.1<strength { events[events.count-1] = (eventIndex,strength) }
                } else {events.append((eventIndex,strength))}
            }
            peak=max(peak,amp)
            floor = 0.87*floor+0.13*amp
        }
        liveStart=(0..<min(hop,n)).contains{max(abs(p[0][$0]),abs(p[right][$0]))>max(0.0005,peak*0.008)}
        transients = events.filter{ $0.1 >= peak * 0.038 }
        peaks = waveform.map{ sqrt($0/max(0.00001,peak)) }
    }
    // Each bar searches a narrow window, never allowing a nearby offbeat to move a full beat.
    func detect(in region:Region, from:Int, to:Int) -> [Pin] {
        guard region.beats > 1, region.meter>0, region.beats<=4096, from<to else {return []}
        let step = Double(to-from)/region.beats
        let window = min(step*0.21,0.115*rate)
        var pins:[Pin]=[], i=0
        for b in stride(from:Double(region.meter), to:region.beats-0.25, by:Double(region.meter)) {
            let centre = Double(from)+b*step
            while i<transients.count && Double(transients[i].0)<centre-window {i+=1}
            var j=i, best:Float=0, location:Int?
            while j<transients.count && Double(transients[j].0)<centre+window {
                let d = abs(Double(transients[j].0)-centre)/window
                let score = transients[j].1 * Float(1-0.52*d)
                if score>best {best=score; location=transients[j].0}
                j+=1
            }
            if let index=location { pins.append(Pin(beat:b,sample:index)) }
        }
        return pins
    }
}
struct Slice { let dest:Int; let source:Int }
struct GridRender {
    let frames:Int, pad:Int, rate:Double, hop:Int, fade:Int, n:Int
    var slices:[Slice]=[]
    let region:Region
    let align:Align
    let from:Int, limit:Int
    init(scan:AudioScan, region:Region, align:Align, from:Int, to:Int, pins:[Pin], padding:Bool) throws {
        try region.valid()
        let sr = scan.rate, n=scan.frames
        guard from>=0, from < n, to<=n, to>from else {throw BarError("Choose a valid source in and out point.")}
        self.n=n; rate=sr; self.region=region; self.align=align; self.from=from; limit=align == .trim ? n:to
        let padSamples = padding ? region.start*60/region.bpm*sr:0.0
        guard (region.duration*sr + padSamples) <= Double(AudioScan.cap) else {throw BarError("The padded file is too long. Use the selection without leading silence.")}
        pad=Int(padSamples.rounded())
        frames=Int((region.duration*sr + padSamples).rounded())-pad
        hop=Int(sr*0.032); fade=Int(sr*0.012)
        if align == .trim {return}
        // Source and output time are related by a monotone, piecewise-linear map.
        var marks = [(d:0,s:from)]
        if align == .drift {
            for m in pins.sorted(by:{$0.beat<$1.beat}) {
                guard m.beat>0, m.beat<region.beats, m.sample>from, m.sample<to else {throw BarError("A timing marker is outside the chosen source. Analyse again.")}
                marks.append((Int((Double(frames)*m.beat/region.beats).rounded()),m.sample))
            }
        }
        marks.append((frames,to))
        for i in 1..<marks.count {
            let a=marks[i-1], b=marks[i]
            let ratio=Double(b.s-a.s)/Double(b.d-a.d)
            guard b.d>a.d, (0.74...1.34).contains(ratio) else { throw BarError("Stretch outside the 0.74–1.34× range. Check the source endpoints, bar count and detected markers.") }
        }
        if marks.allSatisfy({$0.s-$0.d==from}) {return}
        let f=try AudioScan.open(scan.url)
        guard f.length==n, f.processingFormat.sampleRate==sr else {throw BarError("The file changed. Import again.")}
        let wave=try AudioScan.read(f)
        let ref=wave.floatChannelData![0], refR=wave.floatChannelData![Int(wave.format.channelCount)-1]
        var index=1, last=from
        // A single waveform-similarity overlap plan, shared by every channel and stem.
        for d in stride(from:0,to:frames,by:hop) {
            while marks[index].d<=d {index+=1}
            let a=marks[index-1], b=marks[index]
            let next = d+hop, centre = min(frames,d+hop/2)
            let predicted = a.s+Int((Double(centre-a.d)*Double(b.s-a.s)/Double(b.d-a.d)).rounded())-(centre-d)
            let radius=Int(sr*0.006)
            var s=predicted
            if d==0 {s=from}
            else if b.d<=next+fade+hop/3 {s=b.s-(b.d-d)}
            else if d-a.d<fade+hop/3 {s=a.s+(d-a.d)}
            else if last>=from && last+hop+fade<to {
                let prior=last+hop, low=max(from,predicted-radius), high=min(to-fade,predicted+radius)
                var best:Double = -10
                func score(_ sample:Int, every:Int) -> Double {
                    var x:Float=0,y:Float=0,xy:Float=0
                    for j in stride(from:0,to:fade,by:every) {
                        let a=ref[prior+j],b=ref[sample+j], c=refR[prior+j],e=refR[sample+j]
                        x+=a*a+c*c; y+=b*b+e*e; xy+=a*b+c*e
                    }
                    return Double(2*xy/(x+y+1e-12))-0.065*Double(abs(sample-predicted))/Double(radius)
                }
                if low<=high {
                    let strideSize = max(2,Int(sr/11000))
                    for trial in stride(from:low,through:high,by:strideSize) {
                        let q=score(trial,every:max(2,fade/90))
                        if q>best {s=trial; best=q}
                    }
                    best = -10
                    let lower=max(low,s-strideSize),upper=min(high,s+strideSize)
                    for trial in lower...upper {
                        let q=score(trial,every:max(1,fade/270))
                        if q>best {s=trial; best=q}
                    }
                }
            }
            s=max(from,min(to-1,s)); last=s
            slices.append(Slice(dest:d,source:s))
        }
    }
    func process(_ input:URL, output:URL) throws {
        let f=try AudioScan.open(input)
        guard f.length==n, f.processingFormat.sampleRate==rate else {throw BarError("All stems must share one sample rate and export range. Re-export them together in Suno Studio.")}
        let buffer=try AudioScan.read(f)
        let settings: [String: Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:f.processingFormat.channelCount, AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true, AVLinearPCMIsBigEndianKey:false]
        let out = try AVAudioFile(forWriting:output,settings:settings,commonFormat:.pcmFormatFloat32,interleaved:false)
        guard let chunk = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:32768) else {throw BarError("Audio buffer unavailable.")}
        let ramp = (0..<fade).map { Float(0.5-0.5*cos(.pi*Double($0+1)/Double(fade+1))) }
        for block in stride(from:0,to:pad+frames,by:32768) {
            let count = min(pad+frames-block,32768)
            chunk.frameLength = AVAudioFrameCount(count)
            for ch in 0..<Int(f.processingFormat.channelCount) {
                let src=buffer.floatChannelData![ch], dst=chunk.floatChannelData![ch]
                for i in 0..<count {
                    let d = block+i-pad
                    if d<0 {dst[i]=0;continue}
                    if slices.isEmpty {
                        dst[i] = from+d<n ? src[from+d] : 0
                    } else {
                        let k=d/hop, off=d-slices[k].dest, idx=slices[k].source+off
                        let sample:Float = idx<limit ? src[idx] : 0
                        if k>0 && off<fade {
                            let j=slices[k-1].source+hop+off
                            dst[i] = (j<limit ? src[j] : 0)*(1-ramp[off])+sample*ramp[off]
                        } else {dst[i]=sample}
                    }
                    if !dst[i].isFinite {throw BarError("Invalid sample in the source. Re-export this stem.")}
                }
            }
            try out.write(from:chunk)
        }
        if #available(macOS 15.0,*) {out.close()}
    }
    func render(_ urls:[URL], root:URL) throws -> [URL] {
        let fm=FileManager.default
        guard !urls.isEmpty,urls.count<=48 else {throw BarError("Select 1–48 WAV files.")}
        for u in urls {
            let f=try AudioScan.open(u)
            guard f.length==n, f.processingFormat.sampleRate==rate else {throw BarError("Stems must have equal length and sample rate. Use a single Multitrack export.")}
        }
        let key=UUID().uuidString, base="Barline "+key
        let dir=root.appendingPathComponent(base,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        var files=[URL]()
        do {
            for (i,u) in urls.enumerated() {
                let name=String(format:"%02d ",i+1)+String(u.deletingPathExtension().lastPathComponent.prefix(52))+" • "+String(format:"%g",region.bpm)+"bpm.wav"
                let file=dir.appendingPathComponent(name)
                try autoreleasepool {try process(u,output:file)}
                let check=try AudioScan.open(file)
                guard check.length==frames+pad else { throw BarError("Length check failed. No output was retained.") }
                files.append(file)
            }
            return files
        } catch {try? fm.removeItem(at:dir); throw error}
    }
}
