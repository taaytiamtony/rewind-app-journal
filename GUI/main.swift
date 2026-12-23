import AppKit
import WebKit
import UniformTypeIdentifiers

let resources = Bundle.main.resourceURL!
let name = Bundle.main.object(forInfoDictionaryKey:"CFBundleName") as! String
let testing = CommandLine.arguments.dropFirst().first == "--ui-test"
let app = NSApplication.shared
let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1080,height:756),
                      styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
let view = WKWebView(frame:window.contentView!.bounds,configuration:config)
typealias Payload = [String:Any]
typealias Reply = (Any?, String?) -> Void

func folderForData() throws -> URL {
    if testing { return FileManager.default.temporaryDirectory.appendingPathComponent("test-\(getpid())") }
    return try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
                                      appropriateFor:nil,create:true).appendingPathComponent(name)
}

struct Session {
    let consent: Bool
    let allowed: Set<String>
    let denied: Set<String>
    var previous: String? = nil

    mutating func sample(_ current: () -> String?, at date: Date) -> String? {
        guard consent else { return nil }
        guard let id = current(), allowed.contains(id), !denied.contains(id),
              id.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
        else { previous = nil; return nil }
        guard previous != id else { return nil }
        previous = id
        return ISO8601DateFormatter().string(from: date) + "\t" + id + "\n"
    }
}

final class Recorder {
    var timer: Timer?
    var file: FileHandle?
    var session: Session?
    var lines=[String]()
    var failure: String?
    var deadline:Date?
    var total=0
    func stop() {
        timer?.invalidate()
        timer=nil
        deadline=nil
        try? file?.close()
        file=nil
        session=nil
        window.title=name
    }
    func begin(_ d:Payload) throws -> String? {
        guard d["consent"] as? Bool == true, timer==nil, !testing,
              let allow=d["yes"] as? [String], let deny=d["no"] as? [String] else{return nil}
        guard let minutes=d["minutes"] as? Int, [15,30,60,120].contains(minutes) else{return nil}
        let blocked=Set(deny+["com.apple.keychainaccess","com.apple.Passwords","com.apple.MobileSMS"])
        let valid=Set(allow).subtracting(blocked)
        guard !valid.isEmpty else {throw NSError(domain:name,code:1,userInfo:[NSLocalizedDescriptionKey:"Нет разрешённых приложений."])}
        let folder=try folderForData()
        let url=folder.appendingPathComponent("rewind-\(UUID().uuidString).tsv")
        let alert=NSAlert()
        alert.messageText="Начать запись переходов?"
        alert.informativeText="Автостоп через \(minutes) мин.\n"+valid.sorted().joined(separator:"\n")+"\n\nФайл без шифрования\n"+url.path
        alert.addButton(withTitle:"Отмена")
        alert.addButton(withTitle:"Начать запись")
        guard alert.runModal() == .alertSecondButtonReturn else {return nil}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let fd=open(url.path,O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW,0o600)
        guard fd >= 0 else {throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))}
        file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        lines=[]
        total=0
        deadline=Date().addingTimeInterval(Double(minutes*60))
        failure=nil
        session=Session(consent:true,allowed:valid,denied:blocked)
        window.title="● Идёт запись — "+name
        timer=Timer.scheduledTimer(withTimeInterval:2,repeats:true){ [weak self] _ in
            self?.sample {NSWorkspace.shared.frontmostApplication?.bundleIdentifier}
        }
        return url.path
    }
    func sample(_ current:()->String?) {
        if let end=deadline, Date()>=end {stop();return}
        guard let line=session?.sample(current,at:Date()) else {return}
        do {
            try file?.write(contentsOf:Data(line.utf8))
            lines.append(line)
            total+=1
            if lines.count>100 {lines.removeFirst()}
        } catch { failure=error.localizedDescription;stop() }
    }
    func report() -> Payload {
        var result:Payload=["text":lines.joined(),"total":total,"running":timer != nil,"seconds":max(0,Int(deadline?.timeIntervalSinceNow ?? 0))]
        if let message=failure {result["error"]=message}
        return result
    }
}
let recorder=Recorder()

class Controller:NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){recorder.stop();app.terminate(nil)}
    func applicationWillTerminate(_ note:Notification){recorder.stop()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { recorder.stop();return true }
    func userContentController(_ controller:WKUserContentController, didReceive msg:WKScriptMessage, replyHandler reply:@escaping Reply) {
        guard msg.frameInfo.isMainFrame, let data=msg.body as? Payload, let action=data["action"] as? String else {
            reply(nil,"Недоступно"); return
        }
        let text = data["text"] as? String ?? ""
        switch action {
        case "file","folder","read","application":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = action == "folder"
            panel.canChooseFiles = !panel.canChooseDirectories
            panel.allowsMultipleSelection = false
            panel.prompt = action == "folder" ? "Выбрать папку" : "Открыть"
            panel.title = name
            if action == "application" { panel.allowedContentTypes=[.applicationBundle];panel.directoryURL=URL(fileURLWithPath:"/Applications") }
            guard panel.runModal() == .OK, let url=panel.url else {reply(nil,nil);return}
            do {
                if action == "read" {
                    let info=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                    guard info.isRegularFile == true, (info.fileSize ?? 0) <= 16*1024*1024 else {
                        reply(nil,"Выберите обычный файл до 16 МиБ.");return
                    }
                    reply(try String(contentsOf:url,encoding:.utf8),nil)
                }
                else if action == "application" {
                    guard let identifier=Bundle(url:url)?.bundleIdentifier else {
                        reply(nil,"Выберите приложение с идентификатором.");return
                    }
                    reply(identifier,nil)
                }
                else {reply(url.path,nil)}
            } catch { reply(nil,"Нужен текстовый файл UTF-8.") }
        case "save":
            let panel=NSSavePanel()
            panel.isExtensionHidden=false
            panel.nameFieldStringValue=data["filename"] as? String ?? "result.txt"
            guard panel.runModal() == .OK, let url=panel.url else {reply(false,nil);return}
            do { try text.write(to:url,atomically:true,encoding:.utf8); reply(url.lastPathComponent,nil) }
            catch {reply(nil,error.localizedDescription)}
        case "copy":
            NSPasteboard.general.clearContents()
            reply(NSPasteboard.general.setString(text,forType:.string),nil)
        case "show":
            guard FileManager.default.fileExists(atPath:text) else {reply(nil,"Файл перемещён или удалён.");return}
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:text)])
            reply(true,nil)
        case "begin":
            do {reply(try recorder.begin(data),nil)} catch {reply(nil,error.localizedDescription)}
        case "events":
            reply(recorder.report(),nil)
        case "end":
            recorder.stop()
            reply(recorder.report(),nil)
        case "privacy" where testing:
            let mock=Recorder()
            mock.sample {fatalError("Access without consent")}
            mock.session=Session(consent:true,allowed:["demo.Editor","private"],denied:["private"])
            let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let fd=open(tmp.path,O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW,0o600)
            guard fd>=0 else {reply(nil,"fixture");return}
            defer {try? FileManager.default.removeItem(at:tmp)}
            mock.file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            mock.sample {"private"}
            mock.sample {"demo.Editor"}
            mock.sample {"demo.Editor"}
            mock.deadline=Date.distantPast
            mock.sample {fatalError("Read past deadline")}
            guard mock.session == nil else {reply(nil,"timeout");return}
            mock.stop()
            mock.sample {fatalError("Access after stop")}
            let stored=try? String(contentsOf:tmp,encoding:.utf8)
            reply(stored==mock.lines.joined() && mock.lines.count==1 && mock.lines[0].contains("demo.Editor") ? "PASS":"FAIL",nil)

        default:reply(nil,"Недоступно")
        }
    }
    func webView(_ webView:WKWebView, decidePolicyFor nav:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
        decisionHandler(nav.request.url?.scheme == "about" ? .allow : .cancel)
    }
    func webView(_ webView:WKWebView, didFinish navigation:WKNavigation!) {
        guard testing else {return}
        let script = try! String(contentsOf:resources.appendingPathComponent("test.js"),encoding:.utf8)
        webView.callAsyncJavaScript(script, arguments:[:], in:nil, in:.page) { result in
            switch result {
            case .failure(let e): print(e as NSError); exit(1)
            case .success(let value):
                print(name, value)
                guard let out = ProcessInfo.processInfo.environment["UI_PREVIEW"] else { exit(0) }
                webView.takeSnapshot(with:nil) { image,_ in
                    guard let tiff=image?.tiffRepresentation,
                          let png=NSBitmapImageRep(data:tiff)?.representation(using:.png,properties:[:])
                    else {exit(1)}
                    try! png.write(to:URL(fileURLWithPath:out))
                    exit(0)
                }
            }
        }
    }
}
let controller=Controller()
app.delegate=controller
app.setActivationPolicy(.regular)
let menu=NSMenu()
let main=menu.addItem(withTitle:name,action:nil,keyEquivalent:"")
main.submenu=NSMenu()
main.submenu!.addItem(withTitle:"Завершить "+name,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
main.submenu!.insertItem(withTitle:"Закрыть окно",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w",at:0)
let edit=menu.addItem(withTitle:"Правка",action:nil,keyEquivalent:"")
edit.submenu=NSMenu(title:"Правка")
for (title,action,key) in [("Отменить","undo:","z"),("Вырезать","cut:","x"),("Копировать","copy:","c"),("Вставить","paste:","v"),("Выделить всё","selectAll:","a")] {
    edit.submenu!.addItem(withTitle:title,action:Selector((action)),keyEquivalent:key)
}
app.mainMenu=menu
window.title=name
window.contentMinSize=NSSize(width:760,height:560)
window.contentView=view
window.center()
view.navigationDelegate=controller
if !testing { window.setFrameAutosaveName(name+" Main Window") }
view.configuration.userContentController.addScriptMessageHandler(controller,contentWorld:.page,name:"host")
let source=try String(contentsOf:resources.appendingPathComponent("index.html"),encoding:.utf8)
view.loadHTMLString(source,baseURL:nil)
if testing {
    window.orderBack(nil)
    DispatchQueue.main.asyncAfter(deadline:.now()+40){ print("UI timeout");exit(1) }
} else {
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps:true)
}
app.run()
