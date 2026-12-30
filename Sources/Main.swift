import AppKit
import Carbon
import SwiftUI
import Darwin

final class BarlineWindow:NSWindow {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
}
@main
final class BarApp:NSObject,NSApplicationDelegate {
    var window:BarlineWindow!
    var fullFrame:NSRect?
    var standardSize:NSSize?
    var item:NSStatusItem!
    var key:EventHotKeyRef?
    var handler:EventHandlerRef?
    let session=Session(),remote=Remote()
    static func main(){
        signal(SIGPIPE,SIG_IGN)
        let app=NSApplication.shared, delegate=BarApp()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        let menu=NSMenu(), root=NSMenuItem(), app=NSMenu()
        root.submenu=app;menu.addItem(root)
        app.addItem(withTitle:"Show Barline",action:#selector(show),keyEquivalent:"0").target=self
        app.addItem(withTitle:"Hide",action:#selector(hideWindow),keyEquivalent:"w").target=self
        app.addItem(withTitle:"Quit Barline",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let op=NSMenuItem(), edit=NSMenu(title:"Edit")
        op.submenu=edit;menu.addItem(op)
        for (label,selector,shortcut) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")]{
            edit.addItem(withTitle:label,action:NSSelectorFromString(selector),keyEquivalent:shortcut)
        }
        NSApp.mainMenu=menu
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let b=item.button{
            b.image=NSImage(systemSymbolName:"waveform.path",accessibilityDescription:"Barline")
            b.toolTip="Barline   ⌃⌥B";b.target=self;b.action=#selector(statusClick);b.sendAction(on:[.leftMouseUp,.rightMouseUp])
        }
        let rect=NSRect(x:0,y:0,width:432,height:min((NSScreen.main?.visibleFrame.height ?? 885)-60,494))
        window=BarlineWindow(contentRect:rect,styleMask:[.titled,.closable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title="Barline";window.titleVisibility = .hidden;window.titlebarAppearsTransparent=true
        window.appearance=NSAppearance(named:.darkAqua);window.isMovableByWindowBackground=true
        window.isReleasedWhenClosed=false
        window.minSize=NSSize(width:406,height:408)
        session.pinned=UserDefaults.standard.object(forKey:"keepOnTop") as? Bool ?? true
        window.level=session.pinned ? .floating:.normal
        session.setPinned={ [weak self] enabled in
            self?.window.level=enabled ? .floating:.normal
            UserDefaults.standard.set(enabled,forKey:"keepOnTop")
        }
        window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        window.contentView=NSHostingView(rootView:BarlineView(s:session,remote:remote).padding(.top,24).background(ink).ignoresSafeArea())
        window.center()
        session.resize={ [weak self] compact in
            guard let self=self,let panel=self.window else{return}
            let current=panel.frame
            let desired:NSSize
            if compact{
                self.fullFrame=current
                desired=NSSize(width:446,height:78)
            }else if let prior=self.fullFrame{
                desired=prior.size;self.fullFrame=nil
            }else if self.session.large{
                self.standardSize=current.size
                desired=NSSize(width:max(current.width,644),height:max(current.height,718))
            }else{
                desired=self.standardSize ?? NSSize(width:432,height:494)
            }
            panel.minSize=NSSize(width:400,height:76)
            let visible=panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? current
            let next=Session.frame(from:current,desired:desired,on:visible)
            panel.maxSize=compact ? NSSize(width:1100,height:78) : NSSize(width:10000,height:10000)
            panel.setFrame(next,display:true,animate:false)
            panel.minSize=compact ? NSSize(width:406,height:78) : NSSize(width:406,height:408)
        }
        var event=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _,_,_ in
            DispatchQueue.main.async { (NSApp.delegate as? BarApp)?.toggle() }
            return noErr
        },1,&event,nil,&handler)
        let status=RegisterEventHotKey(UInt32(kVK_ANSI_B),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x424c4e45,id:1),GetApplicationEventTarget(),0,&key)
        if status != noErr {session.note="Shortcut unavailable. Use the waveform icon in the menu bar."}
        session.begin()
        show()
    }
    @objc func statusClick(){
        if NSApp.currentEvent?.type == .rightMouseUp,let button=item.button {
            let m=NSMenu()
            m.addItem(withTitle:"Show Barline",action:#selector(show),keyEquivalent:"").target=self
            let keep=m.addItem(withTitle:"Keep on Top",action:#selector(togglePin),keyEquivalent:"")
            keep.target=self;keep.state=session.pinned ? .on:.off
            m.addItem(withTitle:"Quit Barline",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            m.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.height),in:button)
        } else {toggle()}
    }
    @objc func togglePin(){session.pinned.toggle()}
    func toggle(){if window.isVisible && window.isKeyWindow {hideWindow()} else {show()}}
    @objc func show(){NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil)}
    @objc func hideWindow(){window.orderOut(nil)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {show();return true}
    func applicationWillTerminate(_ notification:Notification){
        remote.shutdown()
        if let key=key {UnregisterEventHotKey(key)}
        if let handler=handler {RemoveEventHandler(handler)}
    }
}
