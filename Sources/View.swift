import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

let ink=Color(red:0.067,green:0.071,blue:0.078)
let tile=Color.white.opacity(0.055)
let stroke=Color.white.opacity(0.10)
let quiet=Color(red:0.664,green:0.67,blue:0.695)
let amber=Color(red:1,green:0.505,blue:0.253)
let typeSmall=Font.system(size:12,weight:.medium)
let typeBody=Font.system(size:13,weight:.regular)
struct Logo:View {
    var body:some View {
        HStack(spacing:2){
            ForEach(Array([6,12,19,11,22,14,7].enumerated()),id:\.offset){i,h in
                Capsule().fill(i==4 ? amber:.white).frame(width:2.3,height:CGFloat(h))
            }
        }.accessibilityHidden(true)
    }
}
struct Accent:ButtonStyle {
    @Environment(\.isEnabled) var enabled
    var primary=false
    var compact=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:compact ? 12:13,weight:.semibold))
            .lineLimit(1).foregroundStyle(primary ? ink:Color.white)
            .padding(.horizontal,compact ? 10:14).frame(height:compact ? 28:36)
            .background(primary ? amber:Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
            .opacity(enabled ? (configuration.isPressed ? 0.65:1):0.42)
    }
}
private final class Hover:ObservableObject {@Published var isOver=false}
struct Glyph:View {
    let icon:String,tip:String,action:()->Void
    var active=false
    @StateObject private var focus=Hover()
    private var hover:Bool {focus.isOver}
    init(_ icon:String,_ tip:String,active:Bool=false,action:@escaping()->Void){
        self.icon=icon;self.tip=tip;self.active=active;self.action=action
    }
    var body:some View {
        Button(action:action){
            Image(systemName:icon).font(.system(size:14,weight:.medium))
                .foregroundStyle(active ? amber:hover ? .white:quiet)
                .frame(width:27,height:27).background(hover ? tile:.clear,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(tip).accessibilityLabel(tip).onHover{focus.isOver=$0}
    }
}
struct Switcher:View {
    let titles:[String]
    @Binding var selection:Int
    var body:some View {
        HStack(spacing:1){
            ForEach(titles.indices,id:\.self){i in
                Button{selection=i}label:{
                    Text(titles[i]).font(.system(size:12,weight:.semibold)).foregroundStyle(selection==i ? .white:quiet)
                        .padding(.horizontal,12).frame(height:25)
                        .background(selection==i ? Color.white.opacity(0.11):.clear,in:RoundedRectangle(cornerRadius:6))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selection==i ? .isSelected:[])
            }
        }.padding(3).background(Color.white.opacity(0.04),in:RoundedRectangle(cornerRadius:8))
    }
}
struct Readout:View {
    let title:String
    @Binding var value:String
    @FocusState private var focused:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:3) {
            Text(title).font(.system(size:11,weight:.medium)).foregroundStyle(focused ? amber:quiet)
            TextField("",text:$value).textFieldStyle(.plain).font(.system(size:17,weight:.medium)).monospacedDigit().lineLimit(1)
              .accessibilityLabel(title).focused($focused)
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).onTapGesture{focused=true}
    }
}
struct GridPanel:View {
    @ObservedObject var s:Session
    var split:some View{Rectangle().fill(stroke).frame(width:1,height:25)}
    var body:some View {
        VStack(spacing:9) {
            HStack(spacing:14){
                Readout(title:"BPM",value:$s.bpm)
                split
                Readout(title:"Start bar",value:$s.start)
                split
                Readout(title:"Bars",value:$s.bars)
                split
                VStack(alignment:.leading,spacing:3){
                    Text("Meter").font(.system(size:11,weight:.medium)).foregroundStyle(quiet)
                    Menu{
                        ForEach(1...16,id:\.self){i in Button("\(i)/4"){s.meter=i}}
                    }label:{
                        HStack(spacing:5){Text("\(s.meter)/4").font(.system(size:17,weight:.medium)).monospacedDigit()
                            Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold)).foregroundStyle(quiet)}
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Meter")
                }.frame(width:60,alignment:.leading)
            }.padding(.horizontal,16).padding(.vertical,10).background(tile,in:RoundedRectangle(cornerRadius:10))
            HStack(spacing:6){
                if let live=s.live {
                    Circle().fill(live.song ? .mint:quiet).frame(width:6,height:6)
                    Text(live.song ? "FL  \(num(live.bpm)) BPM" : "Select Song mode").lineLimit(1)
                    if live.song{Button("Use FL range"){s.adopt()}.buttonStyle(.plain).foregroundStyle(amber)}
                }else{
                    Button{s.tab=2}label:{Label("Link FL Studio",systemImage:"link")}.buttonStyle(.plain)
                }
                Spacer()
                Text(s.valid ? String(format:"%.3f s",s.target.duration) : "Check range").monospacedDigit()
            }.font(typeSmall).foregroundStyle(quiet).padding(.horizontal,3)
        }
    }
}
struct Waveform:View {
    @ObservedObject var s:Session
    let scan:AudioScan
    var body:some View {
        Canvas { context,size in
            let w=size.width,h=size.height,mid=h/2
            let start=max(0,min(scan.seconds,number(s.inPoint)))
            let end=s.mode == .trim && s.valid ? start+s.target.duration : max(0,min(scan.seconds,number(s.outPoint)))
            let left=start/scan.seconds*w, right=end/scan.seconds*w
            let bins=max(1,Int(w/2))
            for i in 0..<bins {
                let k=i*scan.peaks.count/bins, end=min(scan.peaks.count,max(k+1,(i+1)*scan.peaks.count/bins))
                let amp=max(1,Double(scan.peaks[k..<end].max() ?? 0)*h*0.45), x=Double(i)*2
                let shape=Path(CGRect(x:x,y:mid-amp,width:1.25,height:amp*2))
                context.fill(shape,with:.color(x<left || x>right ? .white.opacity(0.17):.white.opacity(0.78)))
            }
            if s.valid {
                let n=number(s.bars)
                for i in 0...Int(min(n,128)) {
                    let x=left+Double(i)/n*(right-left)
                    context.fill(Path(CGRect(x:x,y:0,width:1,height:h)),with:.color(.white.opacity(0.13)))
                }
            }
            for pin in s.pins {
                let x=Double(pin.sample)*w/Double(scan.frames)
                context.fill(Path(CGRect(x:x,y:0,width:1.5,height:h)),with:.color(amber))
                context.fill(Path(ellipseIn:CGRect(x:x-2.5,y:1,width:6,height:6)),with:.color(amber))
            }
            for x in [left,right] where x>=0 && x<=w {
                context.fill(Path(CGRect(x:min(w-2,x),y:0,width:2,height:h)),with:.color(amber))
            }
        }
        .frame(height:76).background(.black.opacity(0.35)).clipShape(RoundedRectangle(cornerRadius:5))
        .overlay{GeometryReader{g in Color.clear.contentShape(Rectangle()).onTapGesture{pt in if s.manualTiming {s.addPin(fraction:pt.x/max(1,g.size.width))}}}}
    }
}
struct Primary:View {
    @ObservedObject var s:Session
    var small=false
    var wide=false
    var body:some View {
        Button{s.performPrimary()}label:{
            HStack(spacing:7){
                if !small {
                    Image(systemName:s.guide==nil ? "plus":s.results.isEmpty ? "waveform":"arrow.up.forward")
                }
                Text(s.primary).minimumScaleFactor(0.89)
            }.frame(maxWidth:wide ? .infinity:nil)
        }.buttonStyle(Accent(primary:true,compact:small)).disabled(s.busy || (s.guide != nil && !s.valid))
          .help(s.results.isEmpty ? "Work on local copies":"Open as a new routed project in FL Studio")
    }
}
struct Dragger:View {
    let items:[URL]
    var small=false
    var body:some View{
        HStack(spacing:7){
            Image(systemName:"circle.grid.2x2.fill").font(.system(size:10))
            Text(small ? "Drag":items.count>1 ? "Drag stems":"Drag WAV").font(.system(size:12,weight:.semibold))
        }.padding(.horizontal,small ? 9:13).frame(height:small ? 28:36)
        .background(tile,in:RoundedRectangle(cornerRadius:8))
        .overlay(StemDrag(files:items)).help("Drag to a Playlist track header in your current FL project")
    }
}
struct Welcome:View {
    @ObservedObject var s:Session
    var body:some View {
        VStack(spacing:14){
            HStack(spacing:3){
                ForEach(Array([4,7,10,5,12,17,6,9,21,29,17,8,14,23,38,28,11,19,13,22,9,14,7,4,9,5,3].enumerated()),id:\.offset){i,h in
                    Capsule().fill(i==14 ? amber:Color.white.opacity(0.19+Double(h)/65))
                        .frame(width:2,height:CGFloat(h))
                }
            }.accessibilityHidden(true)
            VStack(spacing:5){
                Text(s.hovering ? "Release to import":"Drop audio here").font(.system(size:18,weight:.semibold)).tracking(-0.45)
                Text("WAV, MP3 or M4A · Up to 48 stems").font(.system(size:12)).foregroundStyle(quiet)
            }
            Primary(s:s)
        }.frame(maxWidth:.infinity).frame(minHeight:195)
        .background(Color.white.opacity(0.019),in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(s.hovering ? amber:Color.white.opacity(0.16),style:StrokeStyle(lineWidth:1,dash:[5,4])))
    }
}
struct ManualTiming:View {
    @ObservedObject var s:Session
    let g:AudioScan
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Picker("Correction",selection:$s.mode) {ForEach(Align.allCases){m in Text(m.rawValue).tag(m)}}.pickerStyle(.segmented).labelsHidden()
            HStack(spacing:14){
                Readout(title:"In (s)",value:$s.inPoint)
                if s.mode != .trim {Readout(title:"Out (s)",value:$s.outPoint)}
                Button("First attack"){
                    if let t=g.transients.first {s.inPoint=num(Double(t.0)/g.rate)}
                }.buttonStyle(Accent(compact:true)).disabled(g.transients.isEmpty)
                Glyph("arrow.counterclockwise","Reset timing"){s.inPoint="0";s.outPoint=num(g.seconds);s.pins=[]}
            }
            if s.mode == .drift {
                HStack(spacing:9){
                    Button("Detect bars"){s.detect()}.buttonStyle(Accent(compact:true))
                    Spacer()
                    Text("Pin bar").foregroundStyle(quiet)
                    TextField("2",text:$s.manualPin).frame(width:40)
                    Glyph("minus.circle","Remove marker"){s.pins.removeAll{abs($0.beat-(number(s.manualPin)-1)*Double(s.meter))<0.00001}}
                    Button("Clear"){s.pins=[]}.buttonStyle(.plain).foregroundStyle(quiet)
                }.controlSize(.small)
                Text("Click a downbeat on the waveform to pin this bar.").foregroundStyle(quiet).font(.caption)
            }
            if s.target.start>0 || s.pad {Toggle("Pad from bar 1",isOn:$s.pad).toggleStyle(.checkbox)}
        }.padding(12).background(tile,in:RoundedRectangle(cornerRadius:9))
    }
}
struct Routing:View {
    @ObservedObject var s:Session
    var body:some View {
        VStack(spacing:7){
            ForEach(Array(s.results.enumerated()),id:\.offset){i,url in
                HStack(spacing:10){
                    Text(String(format:"%02d",i+1)).monospacedDigit().foregroundStyle(quiet)
                    Glyph(s.current==url ? "stop.fill":"play.fill","Preview track",active:s.current==url){s.play(url)}
                    TextField("Mixer insert",text:Binding(get:{s.names.indices.contains(i) ? s.names[i]:""},set:{if s.names.indices.contains(i){s.names[i]=$0}})).textFieldStyle(.plain).lineLimit(1)
                    Spacer()
                    Image(systemName:"circle.grid.2x2.fill").foregroundStyle(quiet)
                        .frame(width:28,height:24).overlay(StemDrag(files:[url])).help("Drag this stem")
                }
            }
        }.font(typeBody).padding(12).background(tile,in:RoundedRectangle(cornerRadius:8))
    }
}
struct SyncPanel:View {
    @ObservedObject var s:Session
    var feedback:some View{
        Group{if !s.guidance.isEmpty{
            HStack(spacing:8){
                if s.scanning{ProgressView().controlSize(.small)}
                Text(s.guidance).font(.system(size:12)).foregroundStyle(s.error || !s.valid || s.estimate?.ok==false ? amber:quiet)
                    .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            if !s.arrivals.isEmpty {Button("Load \(s.arrivals.count) new exports"){s.loadArrivals()}.buttonStyle(Accent(compact:true))}
            if let g=s.guide {
                HStack(spacing:6){
                    Glyph(s.current==g.url ? "stop.fill":"play.fill","Play reference",active:s.current==g.url){s.play(g.url)}
                    Menu {
                        ForEach(Array(s.files.enumerated()),id:\.offset){i,url in
                            Button(url.lastPathComponent){s.selectReference(url)}
                        }
                    }label:{
                        Text(g.url.lastPathComponent).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold))
                    }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true).help("Choose the timing reference")
                    Spacer(minLength:4)
                    Text("\(num(g.rate/1000)) kHz").font(.caption).foregroundStyle(quiet)
                    Glyph("folder","Replace files"){s.pick()}
                    Glyph("xmark","Clear the current set. Files stay on disk."){s.resetFiles()}
                }
                Waveform(s:s,scan:g)
                if s.results.isEmpty {
                    HStack(spacing:9){
                        Button{s.smart()}label:{
                            Label("Analyse",systemImage:"waveform.badge.magnifyingglass").font(typeSmall)
                        }.buttonStyle(.plain).foregroundStyle(quiet).help("Detect source BPM and downbeats").disabled(!s.valid)
                        if let e=s.estimate {
                            Text("\(num(e.tempo)) BPM · \(e.bars) bars").monospacedDigit().font(.caption).lineLimit(1).help("\(e.confidence)% confidence")
                            Button("Use"){s.smart(follow:true)}.buttonStyle(.plain).foregroundStyle(amber).help("Use source tempo and bar count")
                        }
                        Spacer(minLength:1)
                        Button{s.showTiming()} label:{Label(s.manualTiming ? "Auto":"Manual",systemImage:"slider.horizontal.3").font(typeSmall)}
                            .buttonStyle(.plain).foregroundStyle(s.manualTiming ? amber:quiet)
                    }
                    if s.manualTiming{feedback;ManualTiming(s:s,g:g)}
                    if !s.manualTiming && (s.target.start>0 || s.pad) {Toggle("Pad from bar 1",isOn:$s.pad).toggleStyle(.checkbox)}
                    if !s.manualTiming{feedback}
                    Primary(s:s,wide:true)
                } else {
                    HStack(spacing:5){
                        ForEach([1,2],id:\.self){i in
                            Button{s.compare(i)}label:{
                                HStack(spacing:6){
                                    if s.compareSide==i{Image(systemName:"stop.fill").font(.caption2)}
                                    Text(i==1 ? "A  Original":"B  Aligned")
                                }
                            }.buttonStyle(Accent(primary:s.compareSide==i,compact:true))
                        }
                        Spacer(minLength:2)
                        Glyph("slider.horizontal.3","Edit timing",active:s.manualTiming){s.showTiming()}
                        Glyph("folder","Show files in Finder"){NSWorkspace.shared.activateFileViewerSelecting(s.results)}
                    }
                    if s.manualTiming{ManualTiming(s:s,g:g)}
                    HStack{
                        Button{s.routing.toggle()}label:{
                            Label(s.results.count==1 ? "1 mixer insert":"\(s.results.count) mixer inserts",systemImage:s.routing ? "chevron.down":"chevron.right")
                        }.buttonStyle(.plain).foregroundStyle(quiet).font(typeSmall)
                        Spacer()
                        Text("Bar "+(s.pad ? "1":s.start)).font(.caption).foregroundStyle(quiet)
                        if let e=s.estimate{Text("·  \(num(e.tempo)) BPM").font(.caption).foregroundStyle(quiet)}
                    }
                    if s.routing {Routing(s:s)}
                    feedback
                    HStack(spacing:9){Dragger(items:s.results);Primary(s:s,wide:true)}
                    Text("Drag into the current Playlist or send as a new project.").font(.system(size:11)).foregroundStyle(quiet)
                }
            }else{
                Welcome(s:s)
                feedback
            }
        }.disabled(s.scanning)
    }
}
struct InputRow:View {
    let param:Param
    @Binding var value:String
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            HStack {
                Text(param.key+(param.required ? " *" : "")).font(.system(size:12,weight:.medium))
                Spacer()
                Text(param.kind).foregroundStyle(quiet).font(.caption)
            }
            if !param.options.isEmpty || param.kind=="boolean" {
                Picker(param.key,selection:$value){
                    Text("Default").tag("")
                    ForEach(param.options.isEmpty ? ["true","false"]:param.options,id:\.self){o in Text(o).tag(o)}
                }.labelsHidden()
            } else {
                TextField(param.required ? "Required" : "Optional",text:$value,axis:.vertical).lineLimit(1...6).textFieldStyle(.roundedBorder)
            }
            if !param.help.isEmpty {Text(param.help).foregroundStyle(quiet).font(.caption).lineLimit(3).help(param.help)}
        }
    }
}
struct Advanced:View {
    @ObservedObject var remote:Remote
    @ObservedObject var s:Session
    var body:some View{
        VStack(alignment:.leading,spacing:10) {
                Picker("Action",selection:Binding(get:{remote.choice},set:{remote.choose($0)})) {
                    ForEach(remote.offered){t in Text(t.label).tag(t.name)}
                }.disabled(remote.busy)
                if let tool=remote.tool {
                    VStack(alignment:.leading,spacing:10){
                        Text(tool.help).foregroundStyle(quiet).font(.callout).lineLimit(4).help(tool.help)
                        HStack{
                            if !remote.raw && tool.label.hasPrefix("Create"){
                                Button("Use BPM & length"){remote.fill(s.target)}.disabled(!s.valid).controlSize(.small)
                            }
                            Spacer()
                            Button(remote.raw ? "Form" : "JSON"){remote.switchRaw()}.controlSize(.small)
                        }
                        if remote.raw {
                            DisclosureGroup("Edit JSON"){TextEditor(text:$remote.manual).font(.system(size:12,design:.monospaced)).frame(height:110)}
                        } else {
                            ForEach(tool.fields.filter{$0.required || ["prompt","description","text","bpm","duration","instrumental","format","clip_id","title","tags","style"].contains($0.key)}) {field in
                                InputRow(param:field,value:Binding(get:{remote.args[field.key] ?? ""},set:{remote.args[field.key]=$0}))
                            }
                            let optional=tool.fields.filter{!$0.required && !["prompt","description","text","bpm","duration","instrumental","format","clip_id","title","tags","style"].contains($0.key)}
                            if !optional.isEmpty {
                                DisclosureGroup("More settings"){
                                    ForEach(optional){field in
                                        InputRow(param:field,value:Binding(get:{remote.args[field.key] ?? ""},set:{remote.args[field.key]=$0}))
                                    }
                                }
                            }
                        }
                        Button {remote.call()} label:{Text("Review request").frame(maxWidth:.infinity)}.buttonStyle(Accent(primary:true))
                        if remote.raw {DisclosureGroup("Input schema"){Text(tool.schema).font(.system(size:10,design:.monospaced)).textSelection(.enabled)}}
                    }.disabled(remote.busy)
                }

        }
    }
}
struct MoreDetails:View {
    @ObservedObject var remote:Remote
    @ObservedObject var s:Session
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            if remote.needsCredit && remote.tool?.label=="Download audio" {
                Button("Review 1 download credit…"){remote.authoriseDownload()}.buttonStyle(Accent(primary:true))
            }
            ForEach(remote.links,id:\.self){link in
                if remote.authorisedMedia,let u=sunoURL(link,download:true),["wav","mp3","m4a"].contains(u.pathExtension.lowercased()) {
                    Button("Import "+u.pathExtension.uppercased()+" into Sync"){
                        remote.stopSong();remote.fetchWAV(u){s.load([$0])}
                    }.buttonStyle(Accent(primary:true)).disabled(s.busy)
                }
            }
            if !remote.output.isEmpty || !remote.ids.isEmpty || !remote.links.isEmpty{
                DisclosureGroup("Response details"){
                    VStack(alignment:.leading,spacing:8){
                        ForEach(remote.ids.prefix(25)){clip in
                            HStack{
                                Text(clip.label).lineLimit(1)
                                Spacer()
                                Button("Copy ID"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(clip.value,forType:.string)}
                                if clip.downloadable==true && remote.offered.contains(where:{$0.label=="Download audio"}) {
                                    Button("Get audio"){remote.useId(clip)}
                                }
                            }.controlSize(.small)
                        }
                        ForEach(remote.links,id:\.self){link in
                            if let u=sunoURL(link),u.query==nil{
                                Button(u.lastPathComponent.isEmpty ? "Open in Suno":u.lastPathComponent){NSWorkspace.shared.open(u)}
                            }
                        }
                        Text(remote.output).font(.system(size:11,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }.font(typeSmall).foregroundStyle(quiet)
            }
        }.disabled(remote.busy)
    }
}
struct LibraryPanel:View {
    @ObservedObject var remote:Remote
    var body:some View{
        VStack(spacing:10){
            HStack{
                Image(systemName:"magnifyingglass").foregroundStyle(quiet)
                TextField("Search your library",text:$remote.search).textFieldStyle(.plain).onSubmit{remote.browse()}
                Button(remote.search.isEmpty ? "Load":"Search"){remote.browse()}.buttonStyle(Accent(compact:true))
            }.padding(7).background(tile,in:RoundedRectangle(cornerRadius:8))
            ForEach(remote.tracks.prefix(24)){row in
                HStack(spacing:9){
                    Glyph(row.stream==nil ? "clock":remote.audition==row.id ? "stop.fill":"play.fill",row.stream==nil ? "Preview unavailable":"Play preview",active:remote.audition==row.id){remote.preview(row)}
                        .disabled(row.stream==nil)
                    Text(row.title).lineLimit(1).fontWeight(.medium)
                    Spacer()
                    Text(row.seconds>0 ? String(format:"%d:%02d",Int(row.seconds)/60,Int(row.seconds)%60):row.status).monospacedDigit().foregroundStyle(quiet).font(.caption)
                    if let page=row.page.flatMap({sunoURL($0)}) {
                        Glyph("arrow.up.right","Open song"){NSWorkspace.shared.open(page)}
                    }
                    Button("Get audio"){remote.useId(ClipID(label:row.title,value:row.id,downloadable:true))}.buttonStyle(Accent(compact:true))
                }
            }
        }.disabled(remote.busy)
    }
}
struct PinButton:View {
    @ObservedObject var s:Session
    var body:some View {
        Glyph(s.pinned ? "pin.fill":"pin",s.pinned ? "Unpin window":"Keep on top",active:s.pinned){s.pinned.toggle()}
    }
}
private func promptIsRTL(_ text:String)->Bool{
    for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
        return (0x0590...0x08FF).contains(scalar.value) || (0xFB1D...0xFEFC).contains(scalar.value)
    }
    return false
}
struct Composer:View {
    @ObservedObject var remote:Remote
    @ObservedObject var s:Session
    var body:some View{
        VStack(alignment:.leading,spacing:11){
            HStack(spacing:7){
                Switcher(titles:["Loop","One-shot","Song"],selection:$remote.kind)
                Spacer(minLength:2)
                if remote.kind==2 {
                    Toggle("Instrumental",isOn:$remote.instrumental).font(.system(size:11)).toggleStyle(.checkbox).fixedSize()
                }else if remote.follow && s.valid {
                    Text(remote.kind==0 ? "\(s.bars) bars":"\(s.bpm) BPM").foregroundStyle(quiet).font(typeSmall).lineLimit(1)
                }
            }
            HStack(alignment:.top,spacing:8){
                TextField(remote.kind==0 ? "Describe your loop…" : remote.kind==1 ? "Describe a sound…" : "Describe the track, mood and style…",text:$remote.selectionPrompt,axis:.vertical)
                    .textFieldStyle(.plain).font(.system(size:14)).lineLimit(s.large ? 6...12:3...7)
                    .multilineTextAlignment(promptIsRTL(remote.selectionPrompt) ? .trailing:.leading)
                    .frame(maxWidth:.infinity,alignment:.topLeading).accessibilityLabel("Prompt")
                if !remote.selectionPrompt.isEmpty{
                    Button {remote.selectionPrompt=""} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(quiet)}.buttonStyle(.plain).help("Clear prompt").accessibilityLabel("Clear prompt")
                }
            }.padding(13).background(tile,in:RoundedRectangle(cornerRadius:9))
            HStack(spacing:7){
                Toggle("Use FL timing",isOn:$remote.follow).toggleStyle(.checkbox).font(typeSmall)
                Spacer(minLength:1)
                if remote.active {
                    Button {remote.prepare(s.target)} label:{Label("Review & generate",systemImage:"arrow.right")}.buttonStyle(Accent(primary:true))
                        .keyboardShortcut(.return,modifiers:.command)
                        .disabled(!remote.hasPrompt || (remote.follow && !s.valid) || !remote.supportsKind)
                }else if remote.busy{
                    Button("Cancel sign-in"){remote.shutdown(keepDraft:true)}.buttonStyle(Accent(compact:true))
                }else{
                    Button("Sign in with Suno"){remote.connect()}.buttonStyle(Accent(primary:true))
                }
            }
            if !remote.active && !remote.busy{
                Text("Write here first. Sign in to generate with your Suno credits.").font(.caption).foregroundStyle(quiet)
            }else if remote.active && !remote.supportsKind{
                Text(remote.kindName+" creation is unavailable in this session.").font(.caption).foregroundStyle(amber)
            }
        }.disabled(remote.active && remote.busy)
    }
}
struct PromptReview:View {
    @ObservedObject var remote:Remote
    let proposal:Answer
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("Review "+remote.kindName.lowercased()).font(.system(size:16,weight:.semibold))
                Spacer()
                Text(remote.balance.map{num($0)+" credits"} ?? "Balance unavailable").font(typeSmall).foregroundStyle(quiet)
            }
            ScrollView{
                Text(proposal.review ?? "").textSelection(.enabled).font(typeBody).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:155).padding(12).background(tile,in:RoundedRectangle(cornerRadius:9))
            Text("Suno may charge credits for multiple results. "+(proposal.kind=="song" ? "Song cost varies.":remote.audioPrice+"."))
                .foregroundStyle(quiet).font(typeSmall).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:9){
                Button("Back to edit"){remote.decide(false)}.buttonStyle(Accent())
                Button{remote.decide(true)}label:{Text("Generate").frame(maxWidth:.infinity)}.buttonStyle(Accent(primary:true))
            }
        }.disabled(remote.busy)
    }
}
struct SunoPanel:View {
    @ObservedObject var remote:Remote
    @ObservedObject var s:Session
    private var rates:Bool {remote.showRates}
    var body:some View {
        VStack(alignment:.leading,spacing:11){
            if let proposal=remote.proposal{
                PromptReview(remote:remote,proposal:proposal)
            }else{
                if remote.active {
                    HStack(spacing:8){
                        Switcher(titles:["Create","Library"],selection:Binding(get:{remote.expanded ? -1:remote.libraryMode ? 1:0},set:{v in
                            remote.expanded=false;remote.libraryMode=v==1
                            if v==0{remote.stopSong()}
                        })).disabled(remote.busy)
                        Spacer()
                        if remote.busy {ProgressView().controlSize(.small)}
                        Glyph("slider.horizontal.3","Advanced actions",active:remote.expanded){
                            remote.stopSong();remote.expanded.toggle()
                        }.disabled(remote.busy)
                        Glyph("power","Disconnect Suno"){remote.shutdown()}
                    }
                }else{
                    HStack{
                        Text("Create with Suno").font(.system(size:16,weight:.semibold))
                        Spacer()
                        if remote.busy {ProgressView().controlSize(.small)}
                    }
                }
                if remote.showMessage || remote.canCheck{
                    HStack(spacing:8){
                        Text(remote.showMessage ? remote.message:"Generation pending").font(.system(size:12)).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true)
                        if remote.canCheck {
                            Spacer(minLength:2)
                            Button("Check status"){remote.checkProgress()}.buttonStyle(Accent(compact:true)).disabled(remote.busy)
                        }
                    }
                }
                if remote.active && remote.expanded{
                    MoreDetails(remote:remote,s:s)
                    Advanced(remote:remote,s:s)
                }else if remote.active && remote.libraryMode{
                    LibraryPanel(remote:remote)
                }else{
                    Composer(remote:remote,s:s)
                }
                if remote.active {
                    Divider()
                    HStack(spacing:7){
                        Button{remote.showRates.toggle()}label:{
                            HStack(spacing:8){
                                Text((remote.balance.map{num($0)} ?? "—")+" credits")
                                Text("·")
                                Text((remote.downloads.map{num($0)} ?? "—")+" downloads")
                                Image(systemName:rates ? "chevron.up":"chevron.down").font(.system(size:9))
                            }
                        }.buttonStyle(.plain).help("Show rates")
                        Spacer()
                        if let now=remote.updated {Text(now,style:.time).font(.caption)}
                        Glyph("arrow.clockwise","Refresh credits and rates"){remote.overview()}.disabled(remote.busy)
                    }.font(typeSmall).foregroundStyle(quiet)
                    if rates{
                        Text(remote.audioPrice).font(typeBody)
                        if !remote.priceDetails.isEmpty {Text(remote.priceDetails).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}
                    }
                }
            }
        }
    }
}
struct SetupPanel:View {
    @ObservedObject var s:Session
    var body:some View {
        VStack(alignment:.leading,spacing:17){
            VStack(alignment:.leading,spacing:8){
                Text("FL Studio").font(.system(size:16,weight:.semibold))
                Text("Read the tempo and selection from the Playlist.").foregroundStyle(quiet)
                Button("Add controller script…"){
                    let a=NSAlert();a.messageText="Add the Barline controller?"
                    a.informativeText="Copy the read-only script into the Barline folder under FL Studio → Settings → Hardware. Existing scripts stay in place."
                    a.addButton(withTitle:"Add");a.addButton(withTitle:"Cancel")
                    if a.runModal() == .alertFirstButtonReturn{s.installScript()}
                }.buttonStyle(Accent(compact:true))
                if !s.setup.isEmpty{Text(s.setup).foregroundStyle(amber).textSelection(.enabled)}
                if !s.midiAvailable {Text("CoreMIDI unavailable. Use manual timing.").foregroundStyle(amber)}
                DisclosureGroup("MIDI setup"){
                    Text("In FL MIDI settings refresh devices. Assign the same unused port number to both Barline endpoints. Enable the input and select Barline as controller type. Leave master sync off.\n\nSelect a range in Song mode with a fixed tempo and a /4 meter. Choose Use FL range in Sync.").foregroundStyle(quiet).padding(.top,6)
                }
            }
            Divider()
            VStack(alignment:.leading,spacing:11){
                Text("Files").font(.system(size:15,weight:.semibold))
                HStack(spacing:15){
                    Button("Show returns"){try? FileManager.default.createDirectory(at:s.music,withIntermediateDirectories:true);NSWorkspace.shared.open(s.music)}.buttonStyle(Accent(compact:true))
                    Watch(s:s)
                }
            }
            Divider()
            DisclosureGroup("Timing and exports"){
                Text("Use the same export range for all stems. Smart Sync checks the beat before rendering. To set your own timing, select Manual.\n\nTrim / pad keeps the speed. Fit length matches duration. Fix drift uses shared markers. For a clean loop, select the range in FL and export WAV with Tail set to Cut remainder.").foregroundStyle(quiet).padding(.top,6)
            }
            DisclosureGroup("Suno and privacy"){
                Text("Local sync works offline. Sign-in is optional. Review & generate uses your prompt and optional FL timing. Your local audio stays on this computer. Review the fields and any credit cost before sending. Disconnect to clear account details from the panel. Files you saved stay on disk.").foregroundStyle(quiet).padding(.top,6)
            }
        }.font(typeBody).fixedSize(horizontal:false,vertical:true)
    }
}
struct Watch:View {
    @ObservedObject var s:Session
    var body:some View{
        if let folder=s.inbox {
            Menu {
                Button("Show folder"){NSWorkspace.shared.open(folder)}
                Button("Load new audio"){s.loadArrivals()}.disabled(s.arrivals.isEmpty || s.busy)
                Button("Stop watching"){s.stopWatch()}
            }label:{Text("Exports (\(s.arrivals.count))")}.menuStyle(.borderlessButton).fixedSize()
        }else{
            Button {s.pick(folder:true)} label:{Label("Watch folder",systemImage:"folder.badge.plus")}.buttonStyle(.plain)
        }
    }
}
struct Strip:View {
    @ObservedObject var s:Session
    @ObservedObject var remote:Remote
    var body:some View{
        HStack(spacing:7){
            Button{s.tab=s.tab==1 ? 0:1}label:{Logo()}.buttonStyle(.plain).help(s.tab==1 ? "Switch to Sync":"Switch to Suno prompt").accessibilityLabel(s.tab==1 ? "Sync":"Suno")
            if s.tab==1{
                if remote.proposal != nil {
                    Text("Review ready").font(typeSmall)
                    Spacer()
                    Button("Review"){s.compact=false}.buttonStyle(Accent(primary:true,compact:true))
                }else if remote.busy{
                    ProgressView().controlSize(.small)
                    Text(remote.message).font(typeSmall).lineLimit(1)
                    Spacer()
                }else{
                    TextField("Describe a "+remote.kindName.lowercased()+"…",text:$remote.selectionPrompt)
                        .textFieldStyle(.plain).lineLimit(1).font(typeBody).padding(8).background(tile,in:RoundedRectangle(cornerRadius:7))
                    if !remote.active{
                        Button("Sign in"){s.compact=false;remote.connect()}.buttonStyle(Accent(primary:true,compact:true))
                    }else if remote.canCheck{
                        Button("Check"){s.compact=false;remote.checkProgress()}.buttonStyle(Accent(primary:true,compact:true))
                    }else if remote.generated && remote.libraryMode && !remote.tracks.isEmpty{
                        Button("Results"){s.compact=false}.buttonStyle(Accent(primary:true,compact:true))
                    }else{
                        Button("Review"){s.compact=false;remote.prepare(s.target)}.buttonStyle(Accent(primary:true,compact:true))
                           .disabled(!remote.hasPrompt || (remote.follow && !s.valid))
                    }
                }
            }else{
                Button{s.compact=false}label:{
                    VStack(alignment:.leading,spacing:1){
                        Text(s.bpm+" BPM").font(.system(size:13,weight:.semibold)).monospacedDigit()
                        Text(s.bars+" bars · "+(s.files.isEmpty ? "No audio":"\(s.files.count) \(s.files.count==1 ? "file":"files")")).foregroundStyle(quiet).font(.system(size:11))
                    }.lineLimit(1)
                }.buttonStyle(.plain).help("Expand and edit timing")
                Spacer(minLength:1)
                if s.scanning {ProgressView().controlSize(.small)}
                if !s.results.isEmpty {Dragger(items:s.results,small:true)}
                Primary(s:s,small:true)
            }
            PinButton(s:s)
            Glyph("arrow.up.left.and.arrow.down.right","Expand"){s.compact=false}
        }.padding(.horizontal,12).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
struct BarlineView:View {
    @ObservedObject var s:Session
    @ObservedObject var remote:Remote
    var body:some View {
        Group{
            if s.compact {Strip(s:s,remote:remote)}
            else{
                GeometryReader{viewport in
                VStack(spacing:0){
                    HStack(spacing:5){
                        Logo()
                        Text("Barline").font(.system(size:19,weight:.semibold)).tracking(-0.6)
                        Spacer()
                        Switcher(titles:["Sync","Suno"],selection:$s.tab)
                        Glyph("gearshape","Settings",active:s.tab==2){s.tab=s.tab==2 ? 0:2}
                        PinButton(s:s)
                        Glyph(s.large ? "rectangle.compress.vertical":"rectangle.expand.vertical",s.large ? "Restore window size":"Large window"){s.large.toggle()}
                        Glyph("arrow.down.right.and.arrow.up.left","Compact mode"){if s.tab==2{s.tab=0};s.compact=true}
                    }.padding(.horizontal,18).padding(.top,8).padding(.bottom,16)
                    if s.tab==0 || (s.tab==1 && remote.proposal==nil && (remote.expanded || (remote.follow && !remote.libraryMode))){
                        if s.tab==1 && viewport.size.height<440{
                            Button{s.tab=0}label:{
                                HStack{
                                    Text(s.bpm+" BPM   ·   "+s.bars+" bars   ·   "+String(s.meter)+"/4")
                                    Spacer()
                                    Text("Edit timing").foregroundStyle(amber)
                                }.font(typeSmall)
                            }.buttonStyle(.plain).padding(.horizontal,20).padding(.bottom,12)
                        }else{
                            GridPanel(s:s).padding(.horizontal,18).padding(.bottom,13).disabled(s.busy)
                        }
                    }
                    ScrollView {
                        Group{
                            if s.tab==0 {SyncPanel(s:s)}
                            else if s.tab==1 {SunoPanel(remote:remote,s:s)}
                            else {SetupPanel(s:s)}
                        }.frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.horizontal,18).padding(.top,3).padding(.bottom,12)
                    }.id(String(s.tab)+(remote.proposal?.ticket ?? "")+(remote.libraryMode ? "L":"C")+(remote.expanded ? "A":"")).scrollBounceBehavior(.basedOnSize)
                    Divider()
                    HStack(spacing:18){
                        if s.tab==1{
                            Text(remote.active ? "Suno connected":"Suno").foregroundStyle(quiet)
                            if remote.active && !remote.expanded && !remote.libraryMode && remote.proposal==nil{Text("⌘↩ Review prompt")}
                        }else if s.tab==2{
                            Text("Barline  0.3.0")
                        }else{
                            Watch(s:s)
                            Button {NSWorkspace.shared.open(URL(string:"https://suno.com/studio")!)}label:{Label("Open Studio",systemImage:"arrow.up.right")}
                        }
                        Spacer()
                        Text("⌃⌥B").font(.system(size:12,weight:.medium,design:.monospaced)).help("Show or hide Barline")
                    }.font(.system(size:11,weight:.medium)).buttonStyle(.plain).foregroundStyle(quiet)
                        .padding(.vertical,12).padding(.horizontal,19)
                }
                }
            }
        }.onChange(of:s.tab){_,tab in
            if tab != 1 {remote.stopSong()}
            if tab != 0 {s.stopPlayback()}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(ink).tint(amber).foregroundStyle(Color.white).preferredColorScheme(.dark)
        .overlay{if s.hovering{RoundedRectangle(cornerRadius:11).stroke(amber,lineWidth:2).allowsHitTesting(false)}}
        .dropDestination(for:URL.self){urls,_ in
            guard !s.busy,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}) else{return false}
            s.load(urls);return true
        }isTargeted:{s.hovering=$0}
    }
}
