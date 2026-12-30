import Foundation
import AVFoundation

@main struct WorkflowTest {
    @MainActor static func main() throws {
        var failures = [String]()
        func check(_ status: Bool, _ description: String) {
            if !status { failures.append(description) }
            print(status ? "PASS" : "FAIL", description)
        }
        let form = Remote()
        let fields = [
            Param(key: "description", kind: "string", help: "", value: "", options: [], required: true),
            Param(key: "tempo", kind: "number", help: "", value: "", options: [], required: false),
            Param(key: "loop", kind: "boolean", help: "", value: "", options: [], required: false)]
        let create = Tool(name: "sounds-create", label: "Create loop / sound", help: "", schema: "{}", fields: fields)
        form.offered = [create]
        form.choose(create.name)
        form.args["description"] = "Dry percussion"
        form.fill(Region(bpm: 128, start: 0, beats: 32, meter: 4))
        form.fill(Region(bpm: 124, start: 0, beats: 16, meter: 4))
        print("Grid result", form.args["description"] ?? "nil")
        check(form.args["description"] == "Instrumental, 124 BPM, 4 bars in 4/4. Dry percussion",
              "Changing the grid replaces its previous cue")
        form.switchRaw()
        form.manual = #"{"description":"New edit","tempo":121.5,"loop":false}"#
        form.switchRaw()
        check(!form.raw && form.args["description"] == "New edit" &&
              form.args["tempo"] == "121.5" && form.args["loop"] == "false", "Edited JSON survives switching to Form")
        form.switchRaw()
        form.manual = #"{"description":"An unfinished edit""#
        form.switchRaw()
        check(form.raw && form.manual.contains("unfinished"), "Invalid JSON stays open for correction")
        form.choose(create.name)
        form.args["description"] = "original"
        form.args["tempo"] = "bad number"
        form.switchRaw()
        check(!form.raw && form.args["description"] == "original", "Invalid form fields never open stale JSON")
        form.choose(create.name)
        form.args["description"]="Keep this text"
        form.switchRaw()
        form.manual = #"{"description":"New text","future_field":[1,2]}"#
        form.switchRaw()
        check(form.raw && form.manual.contains("future_field") && form.args["description"]=="Keep this text",
              "Unsupported fields stay in the raw draft")
        let download = Tool(name: "audio-download", label: "Download audio", help: "", schema: "{}", fields: [
            Param(key: "id", kind: "string", help: "", value: "", options: [], required: true),
            Param(key: "confirm", kind: "boolean", help: "", value: "false", options: [], required: false),
            Param(key: "format", kind: "string", help: "", value: "mp3", options: ["wav","mp3"], required: false)])
        form.offered = [create,download]
        form.choose(create.name)
        form.useId(ClipID(label:"Job",value:"job-1",downloadable:false))
        check(form.choice==create.name,"A task cannot pre-fill a download")
        form.useId(ClipID(label:"Clip",value:"clip-2",downloadable:true))
        check(form.choice==download.name && form.args["format"]=="wav" && form.args["id"]=="clip-2",
              "An explicit clip can pre-fill a download")
        form.args["confirm"]="true"
        let request=try form.parameters()
        form.resetConfirmation(request)
        let following=try form.parameters()
        check(request["confirm"] as? Bool == true && following["confirm"] as? Bool == false,
              "Download authorisation resets in Form")
        form.switchRaw()
        form.manual = #"{"id":"clip-3","format":"wav","confirm":true}"#
        form.resetConfirmation(try form.parameters())
        let rawFollowing=try form.parameters()
        check(rawFollowing["id"] as? String=="clip-3" && rawFollowing["confirm"] as? Bool == false,
              "Download authorisation resets in JSON")
        let session = Session()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Clip.wav")
        try writeSilence(file)
        let ref = try AudioScan(file)
        session.guide = ref
        session.inPoint = "0.5"
        session.outPoint = "0.2"
        session.mode = .trim
        let bounds = try? session.sourceBounds(ref)
        check(bounds?.0 == 24000 && bounds?.1 == 48000, "Trim ignores a hidden Out value from Fit")
        session.mode = .fit
        check((try? session.sourceBounds(ref)) == nil,"Fit still checks the source boundaries")
        session.inPoint = "0.999999"
        session.outPoint = "1"
        check((try? session.sourceBounds(ref)) == nil,"Reject ranges collapsing to a single sample boundary")
        session.inbox=root
        session.arrivals=[file]
        session.scanning=true
        session.loadArrivals()
        check(session.arrivals==[file],"Busy render keeps queued exports")
        session.scanning=false
        session.arrivals=Array(repeating:file,count:49)
        session.loadArrivals()
        check(session.arrivals.count==49 && session.error, "An invalid import never clears the queue")
        session.arrivals=[file,root.appendingPathComponent("missing.wav")]
        session.scanInbox()
        check(session.arrivals==[file],"A moved file leaves the watch queue")
        func waitForScan() {
            let deadline=Date().addingTimeInterval(8)
            while session.scanning && Date()<deadline {
                _ = RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.02))
            }
        }
        let missing=root.appendingPathComponent("missing.wav")
        session.arrivals=[missing]
        session.loadArrivals()
        waitForScan()
        check(!session.scanning && session.error && session.arrivals==[missing], "A failed background read keeps queued exports")
        session.arrivals=[file]
        session.loadArrivals()
        let later=root.appendingPathComponent("later.wav")
        session.arrivals.append(later)
        waitForScan()
        check(!session.scanning && !session.error && session.files==[file] && session.arrivals==[later],
              "A successful batch keeps later arrivals")
        check(session.primary=="Sync & render","Import leads to the sync action")
        session.compact=true
        session.performPrimary()
        waitForScan()
        check(!session.compact && session.results.isEmpty && session.manualTiming && session.primary=="Render WAV",
              "Silence stops automatic rendering and opens manual controls")
        session.results=[file]
        session.manualTiming=false
        session.showTiming()
        session.showTiming()
        check(session.results==[file] && session.primary=="Send to FL","Looking at timing preserves a finished set")
        session.package=file
        check(session.primary=="Open project","A packaged result opens without rebuilding")
        session.resetFiles()
        check(session.files.isEmpty && session.results.isEmpty && session.names.isEmpty && session.guide==nil && session.package==nil && session.primary=="Choose files" && FileManager.default.fileExists(atPath:file.path),"Clear drops references and keeps local media")
        session.stopWatch()
        session.inbox=root
        session.scanInbox(initial:true)
        let exported=root.appendingPathComponent("Second.wave")
        try writeSilence(exported)
        try FileManager.default.setAttributes([.modificationDate:Date().addingTimeInterval(-5)],ofItemAtPath:exported.path)
        session.scanInbox()
        check(session.arrivals.isEmpty, "Folder watch waits for a stable WAV")
        session.scanInbox()
        check(session.arrivals.map(\.lastPathComponent)==["Second.wave"], "Folder watch accepts a stable .wave exactly once")
        session.scanInbox()
        check(session.arrivals.count==1, "Folder watch deduplicates repeated scans")
        let hub=Remote()
        func accept(_ raw:String)throws{hub.receive(try JSONDecoder().decode(Answer.self,from:Data(raw.utf8)))}
        try accept(#"{"event":"overview","stats":{"balance":17,"downloads":2},"prices":[{"label":"soundscreate / defaultcost","amount":1}]}"#)
        check(hub.balance==17 && hub.downloads==2 && hub.audioPrice=="1 cr / sound","Suno credit and cost controls decode the bridge response")
        try accept(#"{"event":"result","action":"library-list","tracks":[{"id":"demo","title":"Test","seconds":15,"status":"ready","stream":"https://cdn1.suno.ai/demo.mp3"}],"links":["https://cdn1.suno.ai/demo.mp3"]}"#)
        check(hub.tracks.count==1 && !hub.authorisedMedia,"Listening and downloading have separate controls")
        try accept(#"{"event":"result","action":"audio-download","stats":{"requiresCredit":true}}"#)
        check(hub.needsCredit && !hub.authorisedMedia,"A credit request never enables import")
        try accept(#"{"event":"result","action":"audio-download","stats":{},"links":["https://cdn1.suno.ai/demo.wav"]}"#)
        check(!hub.needsCredit && hub.authorisedMedia,"A successful audio-download response enables import")
        hub.selectionPrompt="draft";hub.search="query";hub.args=["id":"sample"];hub.manual="test"
        hub.libraryMode=true;hub.expanded=true;hub.showRates=true
        hub.shutdown()
        check(hub.selectionPrompt.isEmpty && hub.search.isEmpty && hub.args.isEmpty && hub.manual=="{}" && !hub.expanded && !hub.libraryMode && !hub.showRates, "Sign out removes draft text, search and advanced fields")
        check(hub.tracks.isEmpty && hub.balance==nil && !hub.authorisedMedia && hub.links.isEmpty,"Disconnect clears private results")
        let area=CGRect(x:-1360,y:60,width:1360,height:712)
        let clamped=Session.frame(from:CGRect(x:-140,y:78,width:430,height:90),desired:CGSize(width:644,height:718),on:area)
        check(area.contains(clamped) && clamped.width==644 && clamped.height==712,"Large window stays on the active screen with a negative origin")
        var resizeHistory=[Bool](),pinHistory=[Bool]()
        session.resize={resizeHistory.append($0)};session.setPinned={pinHistory.append($0)}
        session.tab=1;session.pinned=false;session.large=true;session.compact=true;session.compact=false;session.large=false;session.pinned=true
        check(session.tab==1 && pinHistory==[false,true] && resizeHistory==[false,true,false,false],"Pin and window presets preserve the selected panel")
        #if TESTING
        var sent=[[String:Any]]()
        let composer=Remote()
        composer.testSender={sent.append($0)}
        let range=Region(bpm:128,start:0,beats:32,meter:4)
        composer.selectionPrompt="اختبار"
        composer.prepare(range)
        composer.shutdown(keepDraft:true)
        check(sent.isEmpty && composer.selectionPrompt=="اختبار","Typing before sign-in uses no connector and keeps the draft when sign-in is cancelled")
        composer.active=true;composer.offered=[create]
        composer.prepare(range)
        let payloadFields=sent.first?["range"] as? [String:Any]
        check(sent.count==1 && sent.first?["cmd"] as? String=="compose" && payloadFields?["prompt"] as? String=="اختبار" && payloadFields?["beats"] as? Double==32 && payloadFields?.count==7,"Composing passes text and selection without any audio or local path")
        func response(_ raw:String)throws{composer.receive(try JSONDecoder().decode(Answer.self,from:Data(raw.utf8)))}
        try response(#"{"event":"review","review":"Local test","ticket":"fixture","kind":"loop"}"#)
        composer.decide(false)
        try response(#"{"event":"cancelled"}"#)
        check(composer.proposal==nil && sent.last?["cmd"] as? String=="cancel-review" && composer.hasPrompt,"Back to edit retains the text and invalidates the review")
        composer.kind=1
        composer.prepare(range)
        check((sent.last?["range"] as? [String:Any])?["beats"]==nil,"One-shot does not inherit a loop duration")
        try response(#"{"event":"review","review":"Shot","ticket":"single","kind":"shot"}"#)
        composer.decide(true);composer.decide(true)
        check(sent.filter{$0["cmd"] as? String=="generate"}.count==1 && sent.last?["ticket"] as? String=="single","Generate submits one reviewed job per click sequence")
        try response(#"{"event":"result","action":"sounds-create","generated":true,"canCheck":true,"tracks":[]}"#)
        composer.checkProgress()
        check(sent.last?["cmd"] as? String=="check","Progress requests are separate from generation")
        try response(#"{"event":"result","action":"audio-retrieve","generated":true,"canCheck":false,"tracks":[{"id":"a","title":"Test","status":"ready","seconds":8}]}"#)
        check(composer.libraryMode && composer.tracks.count==1 && !composer.canCheck && composer.proposal==nil && !composer.authorisedMedia,"Finished results open inside the library without download consent")
        composer.shutdown()
        check(!composer.hasPrompt && composer.proposal==nil && !composer.canCheck && !composer.generated && composer.kind==0 && composer.follow && composer.instrumental,"Disconnect clears the prompt and recent generation state")
        #endif
        if !failures.isEmpty { print(failures.count,"checks failed"); exit(1) }
    }
    static func writeSilence(_ file: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let a = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000)!
        a.frameLength = 48000
        a.floatChannelData![0].initialize(repeating: 0, count: 48000)
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let out = try AVAudioFile(forWriting: file, settings: settings)
        try out.write(from: a)
        if #available(macOS 15, *) {out.close()}
    }
}
