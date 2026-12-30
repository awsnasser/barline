import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

func num(_ x:Double) -> String {
    guard x.isFinite else {return ""}
    var s=String(format:"%.6f",x)
    while s.last=="0" {s.removeLast()}
    if s.last=="." {s.removeLast()}
    return s
}
func number(_ text: String) -> Double {
    let value=Double(text.replacingOccurrences(of:",",with:".")) ?? -1
    return value.isFinite ? value : -1
}
final class Session:ObservableObject {
    let wire=FLWire()
    @Published var tab=0
    @Published var compact=false {didSet{if oldValue != compact{resize?(compact)}}}
    var resize:((Bool)->Void)?
    @Published var pinned=true {didSet{if oldValue != pinned{setPinned?(pinned)}}}
    var setPinned:((Bool)->Void)?
    @Published var large=false {didSet{if oldValue != large && !compact {resize?(false)}}}
    // Keep the top edge fixed and constrain each preset to the active screen.
    static func frame(from current:NSRect,desired:NSSize,on screen:NSRect)->NSRect{
        let w=min(screen.width,desired.width),h=min(screen.height,desired.height)
        return NSRect(x:max(screen.minX,min(screen.maxX-w,current.minX)),y:max(screen.minY,min(screen.maxY-h,current.maxY-h)),width:w,height:h)
    }
    @Published var manualTiming=false
    @Published var routing=false
    var primary:String {
        if scanning{return "Working…"}
        if guide==nil{return "Choose files"}
        if !results.isEmpty{return package==nil ? "Send to FL":"Open project"}
        return manualTiming ? "Render WAV":"Sync & render"
    }
    func performPrimary(){
        guard !scanning else{return}
        if guide==nil{pick();return}
        if !results.isEmpty{if package != nil{openProject()}else{sendToFL()};return}
        if manualTiming {render()} else {smart(renderWhenReady:true)}
    }
    func resetFiles(){
        guard !scanning else{return}
        clear();files=[];names=[];guide=nil;estimate=nil;pins=[]
        inPoint="0";outPoint="";manualTiming=false;routing=false
        pad=false;mode = .fit;note=""
    }
    func showTiming(){
        manualTiming.toggle()
        if !manualTiming && results.isEmpty {estimate=nil;note=""}
    }
    var guidance:String {
        if !valid{return "Check the tempo and range."}
        if error || scanning {return note}
        if guide == nil {return note}
        if !results.isEmpty {return ""}
        if let e=estimate {return e.detail}
        return note
    }
    @Published var hovering=false
    @Published var live:FLPosition?
    @Published var midiAvailable=true
    var lastMessage=Date.distantPast
    @Published var bpm="128" {didSet{gridChanged()}}
    @Published var bars="8" {didSet{gridChanged()}}
    @Published var start="1" {didSet{gridChanged()}}
    @Published var meter=4 {didSet{gridChanged()}}
    @Published var scanning=false
    @Published var files:[URL]=[]
    @Published var guide:AudioScan?
    @Published var inPoint="0" {didSet{gridChanged()}}
    @Published var outPoint="" {didSet{gridChanged()}}
    @Published var mode=Align.fit {didSet{pins=[];clear()}}
    @Published var pad=false {didSet{clear()}}
    @Published var pins=[Pin]() {didSet{clear()}}
    @Published var results:[URL]=[]
    @Published var estimate:Estimate?
    @Published var names:[String]=[] {didSet{package=nil}}
    @Published var package:URL?
    @Published var compareSide=0
    private var pair=[AVAudioPlayer]()
    private var compareTask:DispatchWorkItem?
    @Published var note=""
    @Published var setup=""
    @Published var current:URL?
    @Published var inbox:URL?
    @Published var arrivals:[URL]=[]
    @Published var error=false {didSet{if error && compact{compact=false}}}
    @Published var manualPin="2"
    private var player:AVAudioPlayer?
    private var seen=[URL:Date](), settling=[URL:(Date,Int)]()
    private var clock:Timer?
    private var rev=0
    var target: Region {
        Region(bpm:number(bpm),start:(number(start)-1)*Double(meter),beats:number(bars)*Double(meter),meter:meter)
    }
    var valid:Bool {(try? target.valid()) != nil}
    var busy:Bool {scanning}
    var music:URL{FileManager.default.urls(for:.musicDirectory,in:.userDomainMask)[0].appendingPathComponent("Barline/Returns",isDirectory:true)}
    var scriptDir:URL{FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Image-Line/FL Studio/Settings/Hardware/Barline",isDirectory:true)}
    func begin(){
        wire.report={ [weak self] data in
            guard let self=self else {return}
            self.lastMessage=Date()
            if self.live != data {self.live=data}
        }
        midiAvailable=wire.connect()
        clock=Timer.scheduledTimer(withTimeInterval:1.5,repeats:true){[weak self] _ in
            guard let self=self else {return}
            if self.live != nil && Date().timeIntervalSince(self.lastMessage)>5 { self.live=nil }
            if self.current != nil && self.player?.isPlaying != true {self.current=nil}
            if self.inbox != nil {self.scanInbox()}
        }
    }
    func adopt() {
        guard let l=live,l.song,l.beatsPerBar<=16 else {note="Select Song mode, a constant tempo and a range in FL.";return}
        meter=l.beatsPerBar;bpm=num(l.bpm)
        if l.length>0 { bars=num(l.length/Double(meter));start=num(l.start/Double(meter)+1) }
        else {start=num(floor(l.position/Double(meter))+1)}
        note=l.length>0 ? "Range captured. It stays fixed while you work." : "No range selected. Using the playhead bar and current length."
        error=false
    }
    func installScript(){
        guard let src=Bundle.main.url(forResource:"device_Barline",withExtension:"py") else {setup="Controller file missing.";return}
        let fm=FileManager.default, dst=scriptDir.appendingPathComponent(src.lastPathComponent)
        do {
            if fm.fileExists(atPath:dst.path) {
                if !fm.contentsEqual(atPath:src.path,andPath:dst.path){throw BarError("A different controller already exists. No file changed.")}
            } else {
                try fm.createDirectory(at:scriptDir,withIntermediateDirectories:true)
                try fm.copyItem(at:src,to:dst)
            }
            setup="Controller file in place. Refresh MIDI devices in FL Studio."
        } catch {setup=error.localizedDescription}
    }
    func clear() {rev+=1; results=[]; package=nil; error=false; player?.stop();player=nil;current=nil;stopCompare()}
    func gridChanged() {estimate=nil;pins=[];clear();if !scanning{note=""}}
    func stopPlayback(){player?.stop();player=nil;current=nil;stopCompare()}
    func play(_ url:URL){
        stopCompare()
        if current == url && player?.isPlaying == true {player?.stop();current=nil;return}
        do {
            player?.stop();let p=try AVAudioPlayer(contentsOf:url);player=p
            if pad && results.contains(url) && valid {p.currentTime=max(0,target.start*60/target.bpm-0.1)}
            if p.play() {current=url} else {throw BarError("No audio output available.")}
        } catch {self.error=true; note=error.localizedDescription}
    }
    func load(_ list:[URL], prefer:URL?=nil, onLoaded:(()->Void)?=nil){
        guard !scanning else {return}
        let raw=list.filter{$0.isFileURL && AudioImport.formats.contains($0.pathExtension.lowercased())}.sorted{$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}
        guard !raw.isEmpty,raw.count==list.count,raw.count<=48 else {note="Choose 1–48 WAV, MP3 or M4A files.";error=true;return}
        let root=music.deletingLastPathComponent().appendingPathComponent("Decoded",isDirectory:true)
        let ref=prefer.flatMap{raw.firstIndex(of:$0)} ?? raw.firstIndex(where:{$0.lastPathComponent.lowercased().contains("drum") || $0.lastPathComponent.lowercased().contains("kick")}) ?? 0
        scanning=true;clear();guide=nil;files=[];names=[];manualTiming=false;routing=false;estimate=nil;tab=0;note="Reading audio…"
        DispatchQueue.global(qos:.userInitiated).async {
            do{
                let group=try AudioImport.prepare(raw,root:root)
                let url=group[ref]
                let scan=try AudioScan(url)
                for f in group {
                    let track=try AudioScan.open(f)
                    if track.length != scan.frames || track.processingFormat.sampleRate != scan.rate {throw BarError("Use the same sample rate and export range for all stems.")}
                }
                DispatchQueue.main.async {
                    self.mode = .fit;self.guide=scan;self.files=group;self.names=raw.map{StudioEngine.clean($0.lastPathComponent)};self.inPoint="0";self.outPoint=num(scan.seconds);self.scanning=false
                    self.note=""
                    onLoaded?()
                }
            } catch {DispatchQueue.main.async{self.scanning=false;self.error=true;self.note=error.localizedDescription}}
        }
    }
    func sourceBounds(_ scan:AudioScan)throws -> (Int,Int) {
        let a=number(inPoint),b=(mode == .trim ? scan.seconds:number(outPoint))
        guard a>=0 && a<scan.seconds && b>0 && b<=scan.seconds+0.00001 && b>a else {throw BarError("Check the source boundaries in seconds.")}
        let first=Int((a*scan.rate).rounded()), last=min(scan.frames,Int((b*scan.rate).rounded()))
        guard first<last else {throw BarError("Choose a range of at least one source sample.")}
        return (first,last)
    }
    func detect(){
        guard let scan=guide,valid,let (a,b)=try? sourceBounds(scan) else {note="Check the range and source times first.";return}
        pins=scan.detect(in:target,from:a,to:b)
        note=pins.isEmpty ? "No reliable bar attacks detected. Use Fit length or add markers." : "\(pins.count) bar markers proposed. Click the waveform to set a marker for the chosen bar."
    }
    func addPin(fraction:Double){
        guard let scan=guide,mode == .drift,valid, let (a,b)=try? sourceBounds(scan) else{return}
        let beat=(number(manualPin)-1)*Double(meter),sample=Int(Double(scan.frames)*fraction)
        guard beat>0 && beat<target.beats && sample>a && sample<b else{note="Choose an interior bar and click its attack in the waveform.";return}
        pins.removeAll{$0.beat==beat}
        pins.append(Pin(beat:beat,sample:sample)); pins.sort{$0.beat<$1.beat}
        note="Bar \(manualPin) pinned to \(num(Double(sample)/scan.rate)) s."
    }
    func smart(follow:Bool=false,renderWhenReady:Bool=false) {
        guard !scanning,let scan=guide,valid else{return}
        let grid=target, version=rev
        scanning=true; note="Checking the beat…"
        DispatchQueue.global(qos:.userInitiated).async {
            do{
                let measured=try StudioEngine.estimate(scan,grid)
                var result=measured
                if follow {
                    var source=grid;source.bpm=measured.tempo;source.beats=Double(grid.meter*measured.bars)
                    result=try StudioEngine.estimate(scan,source)
                }
                let e=result
                DispatchQueue.main.async {
                    self.scanning=false
                    guard self.rev==version else{return}
                    self.error=false
                    if follow {self.bpm=num(measured.tempo); self.bars=String(measured.bars)}
                    if e.ok {
                        self.inPoint=num(e.start);self.outPoint=num(e.end)
                        self.mode=e.mode=="drift" ? .drift:e.mode=="trim" ? .trim:.fit
                        if self.mode == .drift {self.pins=e.pins.map{Pin(beat:$0[0],sample:Int($0[1]))}}
                    }
                    self.estimate=e;self.note=e.detail
                    if !e.ok {self.compact=false;if renderWhenReady {self.manualTiming=true}}
                    if renderWhenReady && e.ok {self.render()}
                }
            } catch {DispatchQueue.main.async{self.scanning=false;self.note=error.localizedDescription;self.error=true;if renderWhenReady {self.manualTiming=true}}}
        }
    }
    func stopCompare(){
        compareTask?.cancel();compareTask=nil
        pair.forEach{$0.stop()};pair=[];compareSide=0
    }
    func compare(_ side:Int){
        guard (1...2).contains(side),!scanning,let guide=guide,let i=files.firstIndex(of:guide.url),results.indices.contains(i) else{return}
        if compareSide==side {stopCompare();return}
        do{
            player?.stop();current=nil
            let a=try sourceBounds(guide)
            if pair.isEmpty {
                pair=[try AVAudioPlayer(contentsOf:guide.url),try AVAudioPlayer(contentsOf:results[i])]
                pair.forEach{_=$0.prepareToPlay()}
            }
            let map=CompareMap(range:target,mode:mode,start:Double(a.0)/guide.rate,end:Double(a.1)/guide.rate,rate:guide.rate,pins:pins)
            let padding=pad ? target.start*60/target.bpm:0
            var cursor=compareSide==1 ? map.position(pair[0].currentTime,original:true):compareSide==2 ? pair[1].currentTime-padding:0
            let end=map.points.last!
            if cursor<0 || cursor>=end.0-0.02 {cursor=0}
            compareTask?.cancel();pair.forEach{$0.pause()}
            let next=pair[side-1]
            let destination=side==1 ? map.position(cursor,original:false):padding+cursor
            next.currentTime=destination
            guard next.play() else{throw BarError("Audio output unavailable.")}
            compareSide=side
            let remaining=side==1 ? end.1-destination:end.0-cursor
            let stop=DispatchWorkItem{[weak self] in self?.stopCompare()}
            compareTask=stop
            DispatchQueue.main.asyncAfter(deadline:.now()+max(0,remaining),execute:stop)
        }catch{stopCompare();self.note=error.localizedDescription;self.error=true}
    }
    func selectReference(_ url:URL){
        guard !scanning,files.contains(url),guide?.url != url else{return}
        scanning=true;estimate=nil;pins=[];clear()
        DispatchQueue.global(qos:.userInitiated).async{
            do {
                let sample=try AudioScan(url)
                DispatchQueue.main.async{
                    self.guide=sample;self.scanning=false
                    self.note="";self.manualTiming=false;self.mode = .fit;self.inPoint="0";self.outPoint=num(sample.seconds)
                }
            }catch{DispatchQueue.main.async{self.scanning=false;self.error=true;self.note=error.localizedDescription}}
        }
    }
    func sendToFL(){
        guard !scanning,!results.isEmpty else{return}
        stopCompare()
        var empty=StudioEngine.template()
        if empty==nil {
            let p=NSOpenPanel();p.message="Locate the original FL Studio template in Data/Templates/Empty/Empty.flp."
            guard p.runModal() == .OK else{return}
            empty=p.url
        }
        guard let template=empty else{return}
        let tracks=results, labels=names, grid=target, padded=pad, version=rev
        scanning=true; note="Building the FL project…"
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let url=try StudioEngine.pack(tracks,template:template,range:grid,padded:padded,names:labels)
                DispatchQueue.main.async{
                    self.scanning=false
                    guard self.rev==version else{return}
                    self.package=url;self.error=false;self.note=""
                    self.openProject()
                }
            }catch{DispatchQueue.main.async{self.scanning=false;self.error=true;self.note=error.localizedDescription}}
        }
    }
    func openProject(){
        guard let url=package else{return}
        guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.image-line.flstudio") else{NSWorkspace.shared.activateFileViewerSelecting([url]);return}
        let alert=NSAlert();alert.messageText="Open as a separate FL Studio project?"
        alert.informativeText="Save your current FL work before switching. Barline has already saved the new package in Returns."
        alert.addButton(withTitle:"Show in Finder");alert.addButton(withTitle:"Open in FL Studio")
        if alert.runModal() == .alertSecondButtonReturn{
            NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()){_,err in
                if let error=err{DispatchQueue.main.async{self.note=error.localizedDescription;self.error=true}}
            }
        } else {NSWorkspace.shared.activateFileViewerSelecting([url])}
    }
    func render(){
        guard !scanning, let scan=guide else {return}
        do {
            let (a,b)=try sourceBounds(scan), root=music, r=target, group=files, which=mode, markers=pins, padding=pad
            try r.valid()
            if which == .drift && markers.isEmpty {throw BarError("Detect or add bar markers first, or use Fit length.")}
            clear();scanning=true;note="Rendering audio…"
            let generation=rev
            DispatchQueue.global(qos:.userInitiated).async {
                do {
                    let op=try GridRender(scan:scan,region:r,align:which,from:a,to:b,pins:markers,padding:padding)
                    let files=try op.render(group,root:root)
                    DispatchQueue.main.async {
                        self.scanning=false
                        guard self.rev==generation else {self.note="Settings changed. Previous render retained in Music/Barline.";return}
                        self.results=files;self.routing=false;self.manualTiming=false
                        self.note=""
                    }
                } catch {DispatchQueue.main.async {self.scanning=false;self.error=true;self.note=error.localizedDescription}}
            }
        } catch {self.error=true;note=error.localizedDescription}
    }
    func pick(folder:Bool=false){
        let picker=NSOpenPanel();picker.canChooseDirectories=folder;picker.canChooseFiles = !folder
        picker.allowsMultipleSelection = !folder
        if !folder {picker.allowedContentTypes=[.wav,.mp3,.mpeg4Audio]}
        picker.prompt=folder ? "Watch exports" : "Add audio"
        picker.message=folder ? "Choose a dedicated Suno export folder. New WAV, MP3 and M4A files appear here. No uploads." : "Choose a WAV, MP3 or M4A loop or aligned stems. Select all stems together."
        guard picker.runModal() == .OK,let first=picker.urls.first else{return}
        if folder {stopWatch();inbox=first;scanInbox(initial:true)}
        else {load(picker.urls)}
    }
    func loadArrivals(){
        guard !scanning, !arrivals.isEmpty else {return}
        let pending=arrivals, folder=inbox, timestamps=seen
        load(pending) { [weak self] in
            guard let self=self, self.inbox==folder else {return}
            self.arrivals.removeAll{pending.contains($0) && timestamps[$0]==self.seen[$0]}
        }
    }
    func stopWatch(){inbox=nil;settling=[:];seen=[:];arrivals=[]}
    func scanInbox(initial:Bool=false){
        guard let folder=inbox,let all=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles]) else{return}
        // Each watch is scoped to one directory. Different volume aliases may
        // denote the same directory on macOS.
        var present=Set<String>()
        for file in all where AudioImport.formats.contains(file.pathExtension.lowercased()) {
            guard let attrs=try? file.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                  attrs.isRegularFile==true,attrs.isSymbolicLink != true,let date=attrs.contentModificationDate,let bytes=attrs.fileSize else {continue}
            present.insert(file.lastPathComponent)
            if initial {seen[file]=date;continue}
            if seen[file]==date {continue}
            if let old=settling[file], old.0==date && old.1==bytes && bytes>44 && Date().timeIntervalSince(date)>2 {
                seen[file]=date;settling.removeValue(forKey:file)
                if !arrivals.contains(file) {arrivals.append(file)}
            } else {settling[file]=(date,bytes)}
        }
        arrivals.removeAll{!present.contains($0.lastPathComponent)}
        seen=seen.filter{present.contains($0.key.lastPathComponent)}
        settling=settling.filter{present.contains($0.key.lastPathComponent)}
    }
}
