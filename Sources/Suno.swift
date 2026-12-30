import AppKit
import AVFoundation
import Foundation
import SwiftUI
struct Param: Decodable, Identifiable {
    let key,kind,help,value:String
    let options:[String]
    let required:Bool
    var id:String {key}
}
struct Tool: Decodable,Identifiable {
    let name,label,help,schema:String
    let fields:[Param]
    var id:String{name}
}
struct ClipID: Decodable,Identifiable {
    let label,value:String
    let downloadable:Bool?
    var id:String {value}
}
struct SongRow: Decodable,Identifiable {
    let id,title:String
    let seconds:Double
    let stream,page:String?
    let status:String
}
struct Balance: Decodable {
    let balance,downloads:Double?
    let requiresCredit:Bool?
}
struct Cost:Decodable {let label:String;let amount:Double}
struct Answer: Decodable {
    let action:String?
    let tracks:[SongRow]?
    let stats:Balance?
    let prices:[Cost]?
    let event:String
    let url, message, output:String?
    let tools:[Tool]?
    let links:[String]?
    let ids:[ClipID]?
    let failed:Bool?
    let ticket,review,kind:String?
    let generated,canCheck:Bool?
}
func sunoURL(_ s:String, download:Bool=false) -> URL? {
    guard let u=URL(string:s),u.scheme=="https",let h=u.host?.lowercased(),u.user==nil,u.password==nil,
          u.port==nil || u.port==443, (download && h=="suno-data-uploads.s3.amazonaws.com" && u.path.range(of:"^/studio/uploads/[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\\.(?:wav|mp3|m4a)$",options:.regularExpression) != nil) || h=="suno.com" || h.hasSuffix(".suno.com") || h=="suno.ai" || h.hasSuffix(".suno.ai") else {return nil}
    return u
}
final class SafeRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(sunoURL(request.url?.absoluteString ?? "",download:true) != nil ? request:nil)
    }
}
final class Remote: ObservableObject {
    @Published var busy=false
    @Published var balance:Double?
    @Published var downloads:Double?
    @Published var prices=[Cost]()
    @Published var priceDetails=""
    @Published var updated:Date?
    @Published var tracks=[SongRow]()
    @Published var search=""
    @Published var selectionPrompt=""
    @Published var kind=0 {didSet{if kind != oldValue{follow=kind==0}}}
    @Published var follow=true
    @Published var instrumental=true
    @Published var proposal:Answer?
    @Published var canCheck=false
    @Published var generated=false
    var kindKey:String {kind==1 ? "shot":kind==2 ? "song":"loop"}
    var kindName:String {kind==1 ? "One-shot":kind==2 ? "Song":"Loop"}
    var supportsKind:Bool{offered.contains{$0.label==(kind==2 ? "Create music":"Create loop / sound")}}
    var hasPrompt:Bool{!selectionPrompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    var showMessage:Bool{
        !["","Connected  •  session only","Credit snapshot updated.","Sign in with your existing Suno account.","Disconnected. Sign in to reconnect."].contains(message)
    }
    @Published var audition:String?
    @Published var needsCredit=false
    @Published var expanded=false
    @Published var libraryMode=false
    @Published var showRates=false
    private var previewPlayer:AVAudioPlayer?
    private var previewTask:Task<Void,Never>?
    private var mediaTask:Task<Void,Never>?
    private var epoch=UUID()
    private var playID=UUID()
    var audioPrice:String{
        let cost=prices.first{$0.label.split(separator:"/").map{$0.trimmingCharacters(in:.whitespaces)}.contains(where:{["sound","sounds","soundscreate"].contains($0)}) && $0.label.hasSuffix("defaultcost")}
        return cost.map{num($0.amount)+" cr / sound"} ?? "Cost varies"
    }
    @Published var active=false
    @Published var message="Sign in with your existing Suno account."
    @Published var offered:[Tool]=[]
    @Published var choice=""
    @Published var output=""
    @Published var args:[String:String]=[:]
    @Published var links:[String]=[]
    @Published var authorisedMedia=false
    @Published var ids:[ClipID]=[]
    private var gridCues=[String:String]()
    @Published var raw=false
    @Published var manual="{}"
    var tool:Tool? {offered.first{$0.name==choice}}
    private var child:Process?, sender:FileHandle?
    func shutdown(keepDraft:Bool=false){
        stopSong();epoch=UUID();mediaTask?.cancel();mediaTask=nil;authorisedMedia=false
        proposal=nil;canCheck=false;generated=false
        if !keepDraft{selectionPrompt="";kind=0;follow=true;instrumental=true}
        prices=[];priceDetails="";tracks=[];updated=nil;balance=nil;downloads=nil;search="";needsCredit=false;expanded=false;libraryMode=false;showRates=false
        let tmp=child; child=nil
        try? sender?.close(); sender=nil
        if tmp?.isRunning==true {tmp?.terminate()}
        gridCues.removeAll()
        offered=[]; choice=""; output=""; ids=[]; links=[]; args=[:];manual="{}";raw=false
        busy=false; active=false; message="Disconnected. Sign in to reconnect."
    }
    func connect(){
        guard !busy && !active else{return}
        shutdown(keepDraft:true)
        let nodePaths=["/usr/local/bin/node","/opt/homebrew/bin/node","/opt/local/bin/node"]
        guard let node=nodePaths.first(where:FileManager.default.isExecutableFile(atPath:)),
              let script=Bundle.main.url(forResource:"suno",withExtension:"cjs") else {
            message="Suno needs Node 22+ and the bundled connector. Local sync is available."; return
        }
        let p=Process(), ip=Pipe(), op=Pipe()
        p.executableURL=URL(fileURLWithPath:node);p.arguments=[script.path]
        p.environment=["PATH":"/usr/bin:/bin","HOME":NSHomeDirectory(),"LANG":"en_US.UTF-8"]
        p.standardInput=ip;p.standardOutput=op;p.standardError=FileHandle.nullDevice
        do {try p.run()} catch{ message=error.localizedDescription;return}
        child=p;sender=ip.fileHandleForWriting;busy=true;message="Connecting to Suno MCP…"
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer=Data()
            let reader=op.fileHandleForReading
            while true {
                let data=reader.availableData
                if data.isEmpty {break}
                buffer.append(data)
                while let index=buffer.firstIndex(of:10) {
                    let data=Data(buffer[..<index])
                    buffer.removeSubrange(...index)
                    guard let a=try? JSONDecoder().decode(Answer.self,from:data) else {continue}
                    DispatchQueue.main.async { [weak self] in if self?.child === p {self?.receive(a)} }
                }
            }
            DispatchQueue.main.async { [weak self] in
                if self?.child === p {self?.shutdown(keepDraft:self?.active==false);self?.message="The connector stopped. Check Node 22+ or use a Studio WAV."}
            }
        }
        send(["cmd":"connect"])
    }
    #if TESTING
    var testSender:(([String:Any])->Void)?
    #endif
    private func send(_ dict:[String:Any]){
        #if TESTING
        if let testSender {testSender(dict);return}
        #endif
        do {
            guard let writer=sender else {throw BarError("Connect to Suno first.")}
            var data=try JSONSerialization.data(withJSONObject:dict);data.append(10)
            try writer.write(contentsOf:data)
        } catch {shutdown();message=error.localizedDescription}
    }
    func receive(_ a:Answer){
        switch a.event {
        case "login":
            guard let u=sunoURL(a.url ?? "") else {shutdown();message="Unexpected sign-in address.";return}
            message="Finish authorisation in your browser. Keep this window open."
            NSWorkspace.shared.open(u)
        case "connected":
            offered=(a.tools ?? []).sorted{$0.label<$1.label}
            active=true; busy=false; message="Connected  •  session only"
            choose(offered.first{$0.label=="Library"}?.name ?? offered.first?.name ?? "")
        case "overview":
            balance=a.stats?.balance;downloads=a.stats?.downloads;prices=a.prices ?? [];priceDetails=a.output ?? "";updated=Date()
            message=balance==nil ? "Suno did not return a numeric balance. Check the rates below." : "Credit snapshot updated."
            busy=false
        case "review":
            busy=false
            guard active,a.ticket?.isEmpty==false,a.review?.isEmpty==false else {message="Review unavailable. Check the prompt and try again.";return}
            message="";expanded=false;libraryMode=false;proposal=a
        case "cancelled":
            busy=false;message=""
        case "draft":
            guard let name=a.action,offered.contains(where:{$0.name==name}),let json=a.output else {busy=false;message="Could not prepare this selection.";return}
            choose(name);manual=json;raw=true;expanded=true;busy=false
            message="Draft ready. Review it before sending."
        case "result":
            if a.generated==true {canCheck=a.canCheck==true;generated=true;tracks=[];expanded=false;libraryMode=false}
            if let n=a.stats?.downloads {downloads=n}
            if let n=a.stats?.balance {balance=n;updated=Date()}
            needsCredit=a.stats?.requiresCredit==true
            authorisedMedia=a.action=="audio-download" && a.failed != true && !needsCredit
            if let rows=a.tracks, !rows.isEmpty || a.action?.hasPrefix("library-")==true {stopSong();tracks=rows}
            output=a.output ?? "";links=a.links ?? [];ids=a.ids ?? []
            message=(a.failed ?? false) ? "Request rejected. See the response below." : "Response received from Suno."
            if needsCredit {message="Suno requires a download credit. Check the clip and authorise separately.";expanded=true}
            if a.action=="audio-download" && !links.isEmpty {expanded=true}
            if a.action?.hasPrefix("library-")==true && a.failed != true {expanded=false;libraryMode=true;message=tracks.isEmpty ? "No audio found.":""}
            if !tracks.isEmpty && a.tracks?.isEmpty==false && a.failed != true && a.action != "audio-download" {libraryMode=true;expanded=false}
            if a.generated==true {
                if a.failed==true {message="Suno declined this request. See Response details in Advanced actions.";expanded=true}
                else if canCheck {message="Processing in Suno. Check progress below."}
                else if tracks.isEmpty {message="Request received. Refresh Library for results."}
                else {message=""}
            }
            if ["audio-create","sounds-create","audio-stems-create","audio-extensions-create","audio-midi"].contains(a.action ?? "") {balance=nil;updated=nil}
            if a.action=="audio-download" && !needsCredit && a.stats?.downloads==nil {downloads=nil}
            busy=false
        default:
            busy=false;message=a.message ?? "Could not connect to Suno."
        }
    }
    func choose(_ name:String){
        needsCredit=false;authorisedMedia=false;gridCues.removeAll()
        choice=name;raw=false;manual="{}";args=[:]
        for field in tool?.fields ?? [] { args[field.key]=field.value }
    }
    func overview(){
        guard active,!busy else{return}
        busy=true;message="Reading account balance and rates…";send(["cmd":"overview"])
    }
    func browse(){
        guard active,!busy else{return}
        expanded=false;libraryMode=true;busy=true;message="Loading library…";send(["cmd":"library","query":search])
    }
    func prepare(_ grid:Region){
        guard active,!busy,proposal==nil,hasPrompt else{return}
        guard supportsKind else{message=kindName+" creation is unavailable for this account.";return}
        if follow && (try? grid.valid())==nil {message="Check timing or turn off Use FL timing.";return}
        stopSong();busy=true;message="Preparing review…"
        var r:[String:Any]=["prompt":selectionPrompt,"kind":kindKey,"follow":follow,"instrumental":instrumental]
        if follow {r["bpm"]=grid.bpm;r["beats"]=grid.beats;r["meter"]=grid.meter}
        send(["cmd":"compose","range":r])
    }
    func decide(_ confirm:Bool){
        guard active,!busy,let ticket=proposal?.ticket else{return}
        proposal=nil;busy=true
        if confirm{
            generated=false;canCheck=false;expanded=false;libraryMode=false;output="";links=[];ids=[];needsCredit=false;authorisedMedia=false;tracks=[]
            message="Generating in Suno…"
            send(["cmd":"generate","ticket":ticket,"confirmed":true])
        }else{
            message="";send(["cmd":"cancel-review","ticket":ticket])
        }
    }
    func checkProgress(){
        guard active,!busy,canCheck,proposal==nil else{return}
        stopSong();busy=true;message="Checking generation…";send(["cmd":"check"])
    }
    func draft(_ grid:Region){
        guard active,!busy,(try? grid.valid()) != nil else{return}
        stopSong();busy=true;message="Preparing draft…"
        send(["cmd":"draft","range":["bpm":grid.bpm,"beats":grid.beats,"meter":grid.meter,"prompt":selectionPrompt] as [String:Any]])
    }
    func authoriseDownload(){
        guard needsCredit,tool?.label=="Download audio",!busy else{return}
        do{
            var input=try parameters()
            input["confirm"]=true
            if raw {manual=try encoded(input)} else {args["confirm"]="true"}
            call()
            resetConfirmation(input)
        } catch {message=error.localizedDescription}
    }
    func stopSong(){
        previewTask?.cancel();previewTask=nil;previewPlayer?.stop();previewPlayer=nil;audition=nil;playID=UUID()
    }
    @MainActor func preview(_ song:SongRow){
        if audition==song.id {stopSong();return}
        stopSong()
        guard let s=song.stream,let url=sunoURL(s,download:true) else {
            message="No preview available yet. Check progress or refresh the library."
            return
        }
        let token=playID;audition=song.id
        previewTask=Task {
            let cfg=URLSessionConfiguration.ephemeral
            cfg.httpCookieStorage=nil;cfg.timeoutIntervalForResource=60
            let session=URLSession(configuration:cfg,delegate:SafeRedirect(),delegateQueue:nil)
            defer{session.finishTasksAndInvalidate()}
            do {
                let (file,resp)=try await session.download(from:url)
                guard token==playID,!Task.isCancelled else{return}
                guard let http=resp as? HTTPURLResponse,(200...299).contains(http.statusCode),
                      (try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? Int.max < 100_000_000 else{throw BarError("No preview")}
                let player=try AVAudioPlayer(data:Data(contentsOf:file))
                guard player.play() else{throw BarError("Audio unavailable")}
                previewPlayer=player
                while player.isPlaying && !Task.isCancelled {try await Task.sleep(nanoseconds:250_000_000)}
                if token==playID {stopSong()}
            } catch {if token==playID {stopSong();message="Preview expired or unavailable. Refresh Library."}}
        }
    }
    func fill(_ grid:Region){
        guard let tool=tool else {return}
        for f in tool.fields {
            let k=f.key.lowercased().replacingOccurrences(of:"_",with:"")
            if ["bpm","tempo","tempobpm"].contains(k) {args[f.key]=String(format:"%g",grid.bpm)}
            if ["duration","durationseconds","durationsec","seconds","lengthseconds"].contains(k) {
                args[f.key]=String(format:f.kind=="integer" ? "%.0f":"%.4f",grid.duration)
            }
            if ["loop","isloop","instrumental","makeinstrumental"].contains(k) && f.kind=="boolean" {args[f.key]="true"}
            if let val=f.options.first(where:{$0.lowercased()=="loop"}) {args[f.key]=val}
            if ["prompt","description","text","prompttext","descriptiontext","tags","style"].contains(k) && f.kind=="string" {
                let cue=String(format:"Instrumental, %g BPM, %g bars in %d/4. ",grid.bpm,grid.beats/Double(grid.meter),grid.meter)
                var body=args[f.key] ?? ""
                if let previous=gridCues[f.key], body.hasPrefix(previous) {
                    body.removeFirst(previous.count)
                }
                if !body.hasPrefix(cue) {
                    args[f.key]=cue+body
                    gridCues[f.key]=cue
                } else {gridCues[f.key]=nil}
            }
        }
    }
    func useId(_ clip:ClipID){
        stopSong()
        guard !busy, clip.downloadable == true,
              let download=offered.first(where:{$0.label=="Download audio"}) else {
            message="Choose an audio clip and check that Downloads is available for this account."
            return
        }
        choose(download.name);expanded=true;message="Check the format and clip before downloading."
        var done=false
        for field in tool?.fields ?? [] {
            let key=field.key.lowercased().replacingOccurrences(of:"_",with:"")
            if ["clipid","audioid","songid","id","clipids","audioids","songids"].contains(key) {
                if field.kind=="array",let enc=try? JSONEncoder().encode([clip.value]) {args[field.key]=String(decoding:enc,as:UTF8.self)}
                else {args[field.key]=clip.value}
                done=true
            }
            if let wav=field.options.first(where:{$0.lowercased()=="wav"}) {args[field.key]=wav}
        }
        if !done {
            if !ids.contains(where:{$0.value==clip.value}) {ids.insert(clip,at:0)}
            message="Open Response details to copy the clip ID, then enter it in the matching field."
        }
    }
    func parameters(allowEmpty:Bool=false)throws -> [String:Any] {
        if raw {
            guard let obj=try JSONSerialization.jsonObject(with:Data(manual.utf8)) as? [String:Any] else {throw BarError("The request must be a JSON object.")}
            return obj
        }
        var payload=[String:Any]()
        for field in tool?.fields ?? [] {
            let v=(args[field.key] ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            if v.isEmpty {
                if field.required && !allowEmpty { throw BarError("Enter \(field.key).") }
                continue
            }
            if field.kind=="string" {payload[field.key]=v}
            else if let obj=try? JSONSerialization.jsonObject(with:Data(v.utf8),options:.fragmentsAllowed) {payload[field.key]=obj}
            else {throw BarError("Enter a valid \(field.kind) in \(field.key).")}
        }
        return payload
    }
    private func encoded(_ value:Any)throws -> String {
        let data=try JSONSerialization.data(withJSONObject:value,options:[.fragmentsAllowed,.sortedKeys])
        return String(decoding:data,as:UTF8.self)
    }
    func switchRaw(){
        do {
            if raw {
                let payload=try parameters(allowEmpty:true)
                let fields=tool?.fields ?? []
                let known=Set(fields.map(\.key))
                guard Set(payload.keys).isSubset(of:known) else {
                    throw BarError("This JSON has extra fields. Keep editing in JSON or remove the extra fields to use Form.")
                }
                var draft=[String:String]()
                for field in fields {
                    guard let value=payload[field.key] else {continue}
                    let text:String
                    if field.kind=="string", let str=value as? String, !str.isEmpty,
                       str==str.trimmingCharacters(in:.whitespacesAndNewlines) {text=str}
                    else if field.kind != "string", !(value is NSNull), !(value is String) {text=try encoded(value)}
                    else {throw BarError("Form cannot represent \(field.key) without a change. Keep editing in JSON.")}
                    if !field.options.isEmpty && !field.options.contains(text) {
                        throw BarError("Check the value of \(field.key) before switching to Form.")
                    }
                    if field.kind=="boolean" && !["true","false"].contains(text) {
                        throw BarError("Use true or false for \(field.key).")
                    }
                    draft[field.key]=text
                }
                args=draft
            } else {
                let data=try JSONSerialization.data(withJSONObject:parameters(allowEmpty:true),options:[.prettyPrinted,.sortedKeys])
                manual=String(decoding:data,as:UTF8.self)
            }
            raw.toggle()
            message="Draft kept. Review it before sending."
        } catch {message=error.localizedDescription}
    }
    // Confirming a particular download must never pre-authorise the next one.
    func resetConfirmation(_ payload:[String:Any]) {
        guard tool?.label=="Download audio",payload["confirm"] != nil else {return}
        var reset=payload
        reset["confirm"]=false
        args["confirm"]="false"
        manual=(try? encoded(reset)) ?? "{}"
    }
    func call(){
        guard active,!busy,let op=tool else {return}
        do {
            let payload=try parameters(), data=try JSONSerialization.data(withJSONObject:payload,options:[.prettyPrinted,.sortedKeys])
            let confirm=NSAlert()
            confirm.messageText="\(op.label) with Suno?"
            let credit=op.label=="Download audio" && (payload["confirm"] as? Bool)==true
            let warning=credit ? "This request authorises Suno to spend a download credit. Verify the clip ID and format." : "Generation and downloads may use your Suno credits."
            let snapshot=op.label=="Create loop / sound" ? audioPrice : (credit ? "1 download credit if required" : "Check the current rate in Suno")
            confirm.informativeText=warning+"\n"+snapshot+"  •  "+(balance.map{num($0)+" credits"} ?? "Balance unavailable")+"\nOnly the fields below will be sent."
            let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:390,height:172))
            scroll.hasVerticalScroller=true
            scroll.borderType = .bezelBorder
            let preview=NSTextView(frame:scroll.contentView.bounds)
            preview.isEditable=false
            preview.isSelectable=true
            preview.isVerticallyResizable=true
            preview.autoresizingMask=[.width]
            preview.textContainer?.widthTracksTextView=true
            preview.font = .monospacedSystemFont(ofSize:11,weight:.regular)
            preview.string=String(decoding:data,as:UTF8.self)
            scroll.documentView=preview
            confirm.accessoryView=scroll
            let accept=confirm.addButton(withTitle:credit ? "Authorise download":"Continue")
            let cancel=confirm.addButton(withTitle:"Cancel")
            accept.keyEquivalent="";cancel.keyEquivalent="\r"
            guard confirm.runModal() == .alertFirstButtonReturn else {return}
            resetConfirmation(payload)
            busy=true;message="Waiting for Suno…";output="";links=[];ids=[]
            send(["cmd":"call","name":op.name,"args":payload,"confirmed":true])
        } catch {message=error.localizedDescription}
    }
    @MainActor func fetchWAV(_ remote:URL, _ completion:@escaping(URL)->Void){
        guard authorisedMedia,links.contains(remote.absoluteString),sunoURL(remote.absoluteString,download:true) != nil,!busy else {return}
        busy=true;message="Retrieving authorised audio…"
        let current=epoch
        mediaTask=Task {
            let config=URLSessionConfiguration.ephemeral
            config.httpCookieStorage=nil;config.timeoutIntervalForResource=150
            let session=URLSession(configuration:config,delegate:SafeRedirect(),delegateQueue:nil)
            defer{if self.epoch==current{self.busy=false};session.finishTasksAndInvalidate()}
            do {
                let (file,resp)=try await session.download(from:remote)
                guard current==epoch,!Task.isCancelled else{return}
                guard let code=(resp as? HTTPURLResponse)?.statusCode, (200...299).contains(code) else {throw BarError("Download unavailable. Use Suno Studio export.")}
                let ext=remote.pathExtension.lowercased()
                guard AudioImport.formats.contains(ext),let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize,size>44,size<=400_000_000 else {throw BarError("Invalid media or file too large.")}
                let fh=try FileHandle(forReadingFrom:file);defer{try? fh.close()}
                let h=try fh.read(upToCount:12) ?? Data()
                let wav=h.starts(with:Data("RIFF".utf8)) && h.suffix(4)==Data("WAVE".utf8)
                let mp3=h.prefix(3)==Data("ID3".utf8) || (h.count>=2 && h[0]==255 && h[1]&224==224)
                let aac=h.count>=8 && h[4..<8]==Data("ftyp".utf8)
                guard (ext=="wav" && wav) || (ext=="mp3" && mp3) || (ext=="m4a" && aac) else{throw BarError("Unexpected audio type from Suno. Choose an authorised audio export.")}
                let dir=FileManager.default.urls(for:.musicDirectory,in:.userDomainMask)[0].appendingPathComponent("Barline/Suno")
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let out=dir.appendingPathComponent("Suno-"+String(UUID().uuidString.prefix(10))+"."+ext)
                try FileManager.default.moveItem(at:file,to:out)
                do {_=try AudioScan.open(out)} catch{try? FileManager.default.removeItem(at:out);throw error}
                message="Loaded audio from Suno.";completion(out)
            } catch {if current==epoch {message=error.localizedDescription}}
        }
    }
}
