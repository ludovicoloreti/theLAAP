import Cocoa
import WebKit
// Behavior checks against the actual Swift implementation, without app.run().
var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { failures += 1; print("FAIL: \(message)") }
}
func memory(_ extra: String) -> Memoria {
    let json = """
    {"totaleGB":128,"liberaGB":60,"ceilingGB":0,"caricati":[
      {"nome":"file-da-90GB","runtime":"test","gb":90}],\(extra)}
    """
    return try! JSONDecoder().decode(Memoria.self, from: Data(json.utf8))
}
let unknown = memory("\"processi\":null,\"etaSecondi\":0")
let unknownGB: Double? = unknown.occupatiGB
check(unknownGB == nil, "a missing process measurement must not become 0 GB")
let measured = memory("\"processi\":[{\"chiave\":\"test\",\"nome\":\"Test\",\"correnteByte\":12500000000}],\"etaSecondi\":0")
let measuredGB: Double? = measured.occupatiGB
check(measuredGB == 12.5, "memory must use process bytes, not the 90 GB model file")
check(Indicatore(measured).titolo == " 12,5 GB", "the tray must show a decimal and the GB unit")
let estimated = memory("\"processi\":[{\"chiave\":\"test\",\"nome\":\"Test\",\"correnteByte\":12500000000,\"stimato\":true}],\"etaSecondi\":0")
check(Indicatore(estimated).titolo == " ~12,5 GB", "estimated memory must be visibly marked")
let old = memory("\"processi\":[],\"etaSecondi\":31")
check(Indicatore(old).titolo == " —", "stale readings must not look like current measurements")
let received = Date()
check(Indicatore(measured, ricevuta: received, ora: received.addingTimeInterval(31)).titolo == " —",
      "a reading must expire locally even if the next request has not completed")
check(Indicatore(nil).titolo == " —", "disconnecting must clear the previous number")
check(Indicatore(unknown).titolo == " —", "unknown memory must not look like zero")
let empty = memory("\"processi\":[],\"etaSecondi\":0")
check(Indicatore(empty).titolo == " 0,0 GB", "a measured empty list is a valid zero")
check(IdentitaServer(versione: "1", istanza: "sessione").compatibile(con: "1"), "the matching bundled backend must be reusable")
check(!IdentitaServer(versione: "old", istanza: "sessione").compatibile(con: "new"), "an old backend must not be silently reused")
check(!IdentitaServer(versione: "1", istanza: "").compatibile(con: "1"), "an unidentified server is not a verified compatible backend")
check(!serverSostituibile(pid: getpid(), percorso: "/app/aipanel", atteso: "/app/aipanel"), "the app must never terminate itself")
check(!serverSostituibile(pid: 12345, percorso: "/other/server", atteso: "/app/aipanel"), "an unrelated listener must never be terminated")
check(!serverSostituibile(pid: 12345, percorso: nil, atteso: "/app/aipanel"), "unknown ownership must not authorize a restart")
if let path = ProcessInfo.processInfo.environment["THELAAP_LIVE_MEMORY_FIXTURE"] {
    let live = try! JSONDecoder().decode(Memoria.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    check(live.processi != nil || live.misureIncomplete == true,
          "the actual server must distinguish a measured empty list from unknown processes")
    if live.caricati.isEmpty && live.processi?.isEmpty == true && live.misureIncomplete != true {
        check(Indicatore(live).titolo == " 0,0 GB", "the real all-off server response must display zero in the tray")
    }
}
let ollamaMemory = try! JSONDecoder().decode(Memoria.self, from: Data("""
{"totaleGB":128,"liberaGB":40,"usataGB":88,"ceilingGB":0,
 "caricati":[{"nome":"nomic-embed-text:latest","runtime":"Ollama","gb":0.3},
             {"nome":"bge-m3:latest","runtime":"Ollama","gb":0.7}],
 "disponibiliModelliGB":24,"processi":[{"chiave":"ollama","nome":"Ollama","correnteByte":2000000000}],"etaSecondi":0}
""".utf8))
let ollamaRuntime = Runtime(chiave: "ollama", nome: "Ollama", porta: 11435, attivo: true)
let visual = QuadroDati(memoria: ollamaMemory, runtime: [ollamaRuntime])
check(visual.carte.first?.modelli == ["nomic-embed-text:latest", "bge-m3:latest"],
      "program cards must show the models actually loaded, not the installed catalog")
check(visual.segmenti.map(\.gb).reduce(0, +) == 128, "memory chart segments must account for the whole Mac")
check(visual.aiGB == 2 && visual.segmenti.first?.gb == 88, "AI use and whole-Mac use must be distinct measurements")
let unavailable = QuadroDati(memoria: old, runtime: [ollamaRuntime])
check(unavailable.segmenti.isEmpty, "stale memory must not produce a live chart")
check(unavailable.carte.first?.modelli == nil, "stale model lists must be marked unknown")
let incompleteMemory = memory("\"processi\":[],\"etaSecondi\":0,\"misureIncomplete\":true")
check(Indicatore(incompleteMemory).titolo == " —", "a failed runtime measurement must invalidate the total")
let partialDashboard = QuadroDati(memoria: incompleteMemory, runtime: [ollamaRuntime])
check(partialDashboard.totaleGB == 128 && partialDashboard.aiGB == nil,
      "a missing AI measurement must not hide independently known Mac memory")
let unverifiedModels = memory("\"processi\":[],\"etaSecondi\":0,\"modelliNonVerificati\":[\"ollama\"]")
let unverifiedCard = QuadroDati(memoria: unverifiedModels, runtime: [ollamaRuntime])
check(unverifiedCard.carte.first?.modelli == nil, "failed model queries must never claim there are no loaded models")
check(unverifiedCard.modelli == nil, "a partial model count must not look like a complete count")
check(gbMenu(0.016777216) == "17 MB", "small running services must not be rounded down to 0.0 GB")
let clickableDashboard = QuadroMenu(memoria: ollamaMemory, runtime: [ollamaRuntime])
var openedMain = 0
clickableDashboard.onApri = { openedMain += 1 }
func buttons(in view: NSView) -> [NSButton] {
    view.subviews.flatMap { child in (child as? NSButton).map { [$0] } ?? buttons(in: child) }
}
check(buttons(in: clickableDashboard).isEmpty, "the report must contain no model or program controls")
let click = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0,
    windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
clickableDashboard.mouseUp(with: click)
check(openedMain == 1, "clicking the report must only request the main app")
check(clickableDashboard.frame.height < 290, "the one-row dashboard must stay compact")
func labels(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap { child in (child as? NSTextField).map { [$0] } ?? labels(in: child) }
}
check(labels(in: clickableDashboard).contains { $0.stringValue == "DISPONIBILE PER MODELLI" },
      "model availability must have a separate visible heading")
check(labels(in: clickableDashboard).contains { $0.stringValue == "Libera subito: 40,0 GB" },
      "idle memory must be labelled separately from model availability")
check(labels(in: clickableDashboard).contains { $0.stringValue == "24,0 GB" }, "the model-availability figure must come from the server admission budget")
check(labels(in: clickableDashboard).contains { $0.stringValue == "RAM occupata: 88,0 GB" }, "occupied memory must be explicit")
let staleDashboard = QuadroMenu(memoria: old, runtime: [ollamaRuntime])
check(!labels(in: staleDashboard).contains { $0.stringValue == "Libera subito: 60,0 GB" },
      "an expired memory snapshot must not display a live free-memory amount")

// A real URLSession request with only its transport replaced: a 503 body can
// contain valid JSON and must still be rejected by the app.
final class FailedHTTP: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.path == "/native-test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 503,
                                       httpVersion: nil, headerFields: ["Content-Type":"application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("[]".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
URLProtocol.registerClass(FailedHTTP.self)
var finishedHTTP = false
chiedi("/native-test", [Runtime].self) { result in
    DispatchQueue.main.async {
        check(result == nil, "HTTP 503 must not be shown as a successful empty runtime list")
        finishedHTTP = true
    }
}
let deadlineHTTP = Date().addingTimeInterval(5)
while !finishedHTTP && Date() < deadlineHTTP {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
check(finishedHTTP, "HTTP check timed out")

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let panel = Finestra()
panel.window?.performClose(nil)
check(application.activationPolicy() == .regular, "closing the window must keep the app in Dock and Command-Tab")
check(panel.window?.collectionBehavior.contains(.fullScreenPrimary) == true,
      "the panel must support its own native full-screen Space")
panel.web.loadHTMLString("<html><head><title>Pagina conservata</title></head><body>Test</body></html>", baseURL: nil)
let deadlinePage = Date().addingTimeInterval(8)
while panel.web.title != "Pagina conservata" && Date() < deadlinePage {
    RunLoop.current.run(until: Date().addingTimeInterval(0.02))
}
check(panel.web.title == "Pagina conservata", "the page fixture must load")
panel.mostra()
panel.window?.miniaturize(nil)
panel.mostra()
check(panel.window?.isMiniaturized == false, "reopening must restore a minimized window")
check(panel.web.title == "Pagina conservata" && !panel.web.isLoading, "restoring must preserve the page without reloading")
panel.window?.performClose(nil)
panel.mostra()
check(panel.web.title == "Pagina conservata" && !panel.web.isLoading, "close and reopen must preserve the page")
let foregroundBar = Barra()
foregroundBar.finestra = panel
let originalFrame = panel.window!.frame
check(foregroundBar.applicationShouldHandleReopen(application, hasVisibleWindows: true) == false,
      "custom Dock reopening must not also request AppKit default reopening")
check(panel.window!.frame == originalFrame, "foregrounding an existing window must preserve its geometry")
check(application.presentationOptions.isEmpty, "foregrounding must not hide the Dock or the system menu bar")
panel.window?.orderOut(nil)

final class SnapshotHTTP: URLProtocol {
    static var offline = false
    static var stale = false
    static var methods: [String] = []
    override class func canInit(with request: URLRequest) -> Bool {
        ["/api/memoria", "/api/runtime"].contains(request.url?.path ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.methods.append(request.httpMethod ?? "GET")
        let body: String
        switch request.url?.path {
        case "/api/memoria":
            body = "{\"totaleGB\":128,\"liberaGB\":60,\"ceilingGB\":0,\"caricati\":[],\"processi\":[{\"chiave\":\"test\",\"nome\":\"Test\",\"correnteByte\":12500000000}],\"etaSecondi\":\(Self.stale ? 31 : 0)}"
        case "/api/runtime":
            body = "[{\"chiave\":\"omlx\",\"nome\":\"Nome reale\",\"porta\":9999,\"attivo\":true}]"
        default: body = "[]"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.offline ? 503 : 200,
                                       httpVersion: nil, headerFields: ["Content-Type":"application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
URLProtocol.registerClass(SnapshotHTTP.self)
let tray = Barra()
tray.voce = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
tray.collegaMenuTray()
check(tray.voce.menu === tray.menu, "a normal click on the status icon must open its native report menu")
tray.aggiorna()
let deadlineTray = Date().addingTimeInterval(5)
while tray.voce.button?.title != " 12,5 GB" && Date() < deadlineTray {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
check(tray.voce.button?.title == " 12,5 GB", "the actual status button must display measured GB")
tray.menuWillOpen(tray.menu)
let deadlineMenu = Date().addingTimeInterval(5)
while tray.menu.items.compactMap({ $0.view as? QuadroMenu }).first?.dati.carte.first?.runtime.nome != "Nome reale" && Date() < deadlineMenu {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
let actualCard = tray.menu.items.compactMap { $0.view as? QuadroMenu }.first?.dati.carte.first
check(actualCard?.runtime.nome == "Nome reale" && actualCard?.runtime.attivo == true,
      "the visual program card must use the runtime's real name and live availability")
let realDashboard = tray.menu.items.compactMap { $0.view as? QuadroMenu }.first!
check(buttons(in: realDashboard).isEmpty, "the actual tray report must not expose commands")
check(tray.menu.items.allSatisfy { $0.view != nil || $0.isSeparatorItem || $0.action == #selector(Barra.apriDalTray) },
      "every actionable tray row must open the main app")
SnapshotHTTP.stale = true
tray.aggiorna()
let deadlineStale = Date().addingTimeInterval(5)
while tray.voce.button?.title != " —" && Date() < deadlineStale {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
check(tray.voce.button?.title == " —", "a stale snapshot must expire the actual tray display")
SnapshotHTTP.offline = true
tray.aggiorna()
let deadlineOffline = Date().addingTimeInterval(5)
while tray.voce.button?.title != " —" && Date() < deadlineOffline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
check(tray.voce.button?.title == " —", "disconnecting must clear the real status button, not just its tooltip")
check(SnapshotHTTP.methods.allSatisfy { $0 == "GET" }, "the tray must never mutate model or program state")
NSStatusBar.system.removeStatusItem(tray.voce)

if let destination = ProcessInfo.processInfo.environment["THELAAP_MENU_PREVIEW"] {
    let rts = [ollamaRuntime,
        Runtime(chiave: "omlx", nome: "oMLX", porta: 8000, attivo: true),
        Runtime(chiave: "mtplx", nome: "MTPLX", porta: 8080, attivo: false),
        Runtime(chiave: "llamacpp", nome: "llama.cpp", porta: 8081, attivo: false),
        Runtime(chiave: "qwen-next", nome: "MTPLX esclusivo (Flash-Next)", porta: 8082, attivo: false)]
    final class PreviewBackground: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSColor(white: dark ? 0.16 : 0.96, alpha: 1).setFill(); bounds.fill()
        }
    }
    let preview = QuadroMenu(memoria: ollamaMemory, runtime: rts)
    let background = PreviewBackground(frame: preview.bounds)
    background.appearance = NSAppearance(named: .darkAqua)
    background.addSubview(preview)
    let holder = NSWindow(contentRect: preview.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    holder.contentView = background
    background.layoutSubtreeIfNeeded()
    let bitmap = background.bitmapImageRepForCachingDisplay(in: background.bounds)!
    background.cacheDisplay(in: background.bounds, to: bitmap)
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: destination))
    background.appearance = NSAppearance(named: .aqua)
    background.needsDisplay = true
    background.cacheDisplay(in: background.bounds, to: bitmap)
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: destination.replacingOccurrences(of: ".png", with: "-light.png")))
}

if failures > 0 { print("\(failures) native checks failed"); exit(1) }
print("Native behavior checks passed")
