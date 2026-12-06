// theLAAP — voce nella barra dei menu del Mac.
//
// Non duplica il pannello: mostra a colpo d'occhio cosa sta girando e quanta
// memoria è occupata. Il clic apre un riepilogo di sola lettura; da lì si
// apre la finestra principale. I comandi restano nella pagina.
//
// Compilazione: swiftc -O theLAAP.swift -o theLAAP -framework Cocoa

import Cocoa
import WebKit
import Darwin

let PORTA = 7070
let BASE  = "http://127.0.0.1:\(PORTA)"

// MARK: - la finestra del pannello
//
// Senza una finestra, aprendo l'app "non succede niente": resta solo un'icona
// nella barra che è facilissimo non notare. Quindi l'app apre subito il pannello
// in una finestra propria, e l'icona nella barra resta come scorciatoia.

final class Finestra: NSWindowController, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    let web = WKWebView()
    weak var barra: Barra?

    private(set) var pannelloCaricato = false
    private var caricamentoInCorso = false
    private var azioniInAttesa: [String] = []

    // ── quello che le voci di menu chiedono alla pagina ──
    func zoom(_ d: CGFloat) { web.pageZoom = max(0.5, min(2.0, web.pageZoom + d)) }
    func zoomNormale() { web.pageZoom = 1 }
    /// Il menu parla alla pagina con le sue stesse funzioni: nessuna logica
    /// duplicata in Swift, solo la scorciatoia resa visibile e di sistema.
    func chiama(_ js: String) {
        if pannelloCaricato { web.evaluateJavaScript(js, completionHandler: nil) }
        else { azioniInAttesa.append(js) }
    }

    /// Schermata di attesa: il server ci mette qualche secondo e la pagina bianca
    /// fa pensare che sia tutto rotto.
    func mostraCaricamento(_ testo: String = "Accendo il pannello…") {
        let html = """
        <html><head><meta charset="utf-8"><style>
        body{background:#0f1216;color:#e8edf3;font:15px/1.6 -apple-system,system-ui;
             display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
        .c{text-align:center}
        .r{width:34px;height:34px;border:3px solid #262c35;border-top-color:#7dd3fc;
           border-radius:50%;margin:0 auto 16px;animation:g .9s linear infinite}
        @keyframes g{to{transform:rotate(360deg)}}
        @media(prefers-reduced-motion:reduce){.r{animation:none}}
        p{color:#9aa5b1;margin:6px 0 0;font-size:13.5px}
        </style></head><body><div class="c">
        <div class="r"></div><strong>\(testo)</strong>
        <p>ci vuole qualche secondo</p></div></body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        barra?.preparaPannello()
    }

    convenience init() {
        let f = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 860),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        f.title = "theLAAP"
        // Chiudendo la finestra l'app resta viva nella barra di stato, quindi la
        // finestra va riusata: senza questo AppKit la libera alla chiusura e la
        // riapertura lavorerebbe su un oggetto già morto.
        f.isReleasedWhenClosed = false
        f.collectionBehavior = [.fullScreenPrimary]
        f.center()
        f.setFrameAutosaveName("theLAAP")
        f.minSize = NSSize(width: 720, height: 520)
        self.init(window: f)
        f.delegate = self
        web.frame = f.contentView!.bounds
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "avvia")
        f.contentView?.addSubview(web)
        // Il titolo della finestra lo dice la pagina, non questo file: cablarlo
        // qui vuol dire che cambia la pagina e la barra del titolo continua a
        // raccontare la versione di prima — è già successo. E così segue anche
        // la lingua scelta dentro il pannello.
        osservaTitolo = web.observe(\.title, options: [.new]) { [weak f] w, _ in
            guard let t = w.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return }
            f?.title = t
        }
    }

    /// Va tenuto vivo: se il token muore, l'osservazione smette.
    private var osservaTitolo: NSKeyValueObservation?

    /// Se il frame ricordato cade fuori da ogni schermo, la finestra si apre dove
    /// non si vede e l'app sembra non essere partita: niente da cliccare, niente
    /// da capire. Succede scollegando un monitor, e succede se il frame salvato
    /// va storto — visto qui, `y = -1010`, la finestra interamente sopra il bordo
    /// superiore. `center()` nell'init non basta: il frame salvato viene
    /// applicato dopo. Va ricontrollato ogni volta che si mostra.
    private func riportaInVista() {
        guard let w = window else { return }
        guard !w.styleMask.contains(.fullScreen), !w.isMiniaturized else { return }
        let visibile = NSScreen.screens.contains { $0.visibleFrame.intersects(w.frame) }
        if !visibile { w.center() }
    }

    func mostra() {
        NSApp.unhide(nil)
        if !NSApp.isActive {
            if #available(macOS 14.0, *) { NSApp.activate() }
            else { NSApp.activate(ignoringOtherApps: false) }
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        showWindow(nil)
        // DOPO showWindow, non prima: è showWindow a riapplicare il frame
        // salvato, quindi un controllo anticipato guarda la posizione sbagliata.
        riportaInVista()
    }

    func ricarica() {
        pannelloCaricato = false
        caricamentoInCorso = true
        web.load(URLRequest(url: URL(string: BASE)!))
    }

    func preparaCaricamento() -> Bool {
        guard !pannelloCaricato, !caricamentoInCorso else { return false }
        caricamentoInCorso = true
        mostraCaricamento()
        return true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView.url?.absoluteString == BASE || webView.url?.absoluteString == BASE + "/" else { return }
        pannelloCaricato = true
        caricamentoInCorso = false
        let azioni = azioniInAttesa
        azioniInAttesa.removeAll()
        for js in azioni { web.evaluateJavaScript(js, completionHandler: nil) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pannelloCaricato = false
        caricamentoInCorso = false
        barra?.preparaPannello()
    }

    /// I link ai repository non devono sostituire il pannello dentro la sua
    /// WKWebView. Li apre il browser predefinito e la finestra resta dov'era.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let host = (url.host ?? "").lowercased()
        if url.scheme == "about", url.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }
        if url.scheme == "http" && host == "127.0.0.1" && url.port == PORTA {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated,
           url.scheme == "https", host == "huggingface.co" {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.cancel)
    }

    // Se il server non risponde, invece della pagina bianca del browser
    // spieghiamo cosa fare, in italiano.
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        // Una navigazione ANNULLATA non è un errore: è quello che succede quando
        // ne parte una seconda mentre la prima è in volo, e qui capita di
        // proposito (mostra() ricarica, e apriPannello ricarica di nuovo appena
        // il server risponde). Trattandola come un guasto, il pannello diceva
        // «non è acceso» con il server che rispondeva 200 — visto chiudendo e
        // riaprendo la finestra.
        if (e as NSError).code == NSURLErrorCancelled { return }
        mostraErrore(e.localizedDescription)
    }

    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
        if (e as NSError).code != NSURLErrorCancelled { mostraErrore(e.localizedDescription) }
    }

    func mostraErrore(_ dettaglio: String) {
        pannelloCaricato = false
        caricamentoInCorso = false
        let testo = dettaglio.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        let html = """
        <html><head><meta charset="utf-8"><style>
        body{background:#0f1216;color:#e8edf3;font:15px/1.6 -apple-system,system-ui;
             display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
        .b{max-width:44ch;padding:30px}
        h2{font-size:19px;margin:0 0 10px}
        p{color:#9aa5b1;margin:0 0 14px}
        code{background:#0b0e12;border:1px solid #262c35;border-radius:5px;padding:2px 6px;font-size:13px}
        button{background:#166534;border:1px solid #22c55e;color:#4ade80;font:inherit;font-weight:600;
               border-radius:8px;padding:10px 18px;cursor:pointer}
        </style></head><body><div class="b">
        <h2>Il pannello non è acceso</h2>
        <p>\(testo)</p>
        <button onclick="window.webkit.messageHandlers.avvia.postMessage('')">Riprova</button>
        <p style="margin-top:18px;font-size:13px">Il server viene avviato direttamente dall’app.</p>
        </div></body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }
}

// MARK: - dati letti dal server Go

struct Caricato: Decodable { let nome: String; let runtime: String; let gb: Double }
/// Quanto tiene davvero un programma acceso, misurato sul processo.
/// `caricati` dice quali modelli ci sono e quanto pesano i loro FILE; questo
/// dice quanta memoria è occupata. Le due cose differiscono parecchio — mtplx
/// dichiara 29,3 GB e ne occupa 33,3 — e il pannello disegna queste. Sommare i
/// file qui vorrebbe dire scrivere nella barra un numero diverso da quello che
/// si legge nel pannello, per la stessa domanda.
struct Processo: Decodable {
    let chiave: String; let nome: String; let correnteByte: UInt64
    let stimato: Bool?
}
struct Memoria: Decodable {
    let totaleGB: Double, liberaGB: Double, ceilingGB: Double
    let usataGB: Double?
    let disponibiliModelliGB: Double?
    let caricati: [Caricato]
    let processi: [Processo]?
    let avvisi: [String]?
    let etaSecondi: Int?
    let misureIncomplete: Bool?
    let modelliNonVerificati: [String]?

    /// I GB occupati adesso: la stessa somma che fa il pannello.
    var occupatiGB: Double? {
        guard misureIncomplete != true, let processi else { return nil }
        return processi.reduce(0) { $0 + Double($1.correnteByte) / 1e9 }
    }
}

/// La stessa presentazione serve al pulsante e al menu. Una lettura assente o
/// vecchia non è zero; il tempo trascorso sul Mac si aggiunge all'età del server.
struct Indicatore {
    let titolo: String
    let dettaglio: String
    let simbolo: String

    init(_ memoria: Memoria?, ricevuta: Date = Date(), ora: Date = Date()) {
        guard let m = memoria else {
            titolo = " —"; dettaglio = "theLAAP — il pannello non risponde"
            simbolo = "exclamationmark.circle"; return
        }
        guard let eta = m.etaSecondi, eta >= 0,
              Double(eta) + max(0, ora.timeIntervalSince(ricevuta)) <= 30 else {
            titolo = " —"; dettaglio = "theLAAP — dati non aggiornati"
            simbolo = "clock.badge.exclamationmark"; return
        }
        guard let gb = m.occupatiGB, m.totaleGB.isFinite, m.totaleGB > 0 else {
            titolo = " —"; dettaglio = "theLAAP — misura della memoria non disponibile"
            simbolo = "questionmark.circle"; return
        }
        let stima = m.processi?.contains { $0.stimato == true } == true
        let numero = String(format: "%.1f", locale: Locale(identifier: "it_IT"), gb)
        titolo = " " + (stima ? "~" : "") + numero + " GB"
        let modelli = (m.modelliNonVerificati ?? []).isEmpty ? "\(m.caricati.count) modelli caricati" : "lettura dei modelli incompleta"
        dettaglio = "Memoria dei programmi AI: \(numero) GB" + (stima ? " (stima)" : "")
            + " · " + modelli
            + ((m.avvisi ?? []).isEmpty ? "" : "\n" + (m.avvisi ?? []).joined(separator: "\n"))
        simbolo = (m.avvisi ?? []).isEmpty ? "memorychip" : "exclamationmark.triangle"
    }
}
struct Runtime: Decodable { let chiave: String, nome: String; let porta: Int; let attivo: Bool }

func chiedi<T: Decodable>(_ percorso: String, _ tipo: T.Type, timeout: TimeInterval = 4, _ poi: @escaping (T?) -> Void) {
    guard let url = URL(string: BASE + percorso) else { return poi(nil) }
    var req = URLRequest(url: url)
    req.timeoutInterval = timeout
    req.cachePolicy = .reloadIgnoringLocalCacheData
    URLSession.shared.dataTask(with: req) { dati, risposta, errore in
        guard errore == nil, (risposta as? HTTPURLResponse)?.statusCode == 200,
              let dati, let v = try? JSONDecoder().decode(T.self, from: dati) else { return poi(nil) }
        poi(v)
    }.resume()
}

struct IdentitaServer: Decodable {
    let versione: String
    let istanza: String
    func compatibile(con versioneAttesa: String) -> Bool { versione == versioneAttesa && !istanza.isEmpty }
}

struct ErroreAvvioServer: LocalizedError {
    let messaggio: String
    var errorDescription: String? { messaggio }
}

extension URLSession {
    static func leggiSincrono<T: Decodable>(_ url: String, _ tipo: T.Type, attesa: TimeInterval = 1.2) -> T? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = attesa
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let sem = DispatchSemaphore(value: 0)
        var valore: T?
        URLSession.shared.dataTask(with: req) { d, r, _ in
            if (r as? HTTPURLResponse)?.statusCode == 200, let d { valore = try? JSONDecoder().decode(T.self, from: d) }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + attesa + 0.3)
        return valore
    }
    static func pingaSincrono(_ url: String, _ attesa: TimeInterval = 1.2) -> Bool {
        leggiSincrono(url, [Runtime].self, attesa: attesa) != nil
    }
}

func percorsoProcesso(_ pid: Int32) -> String? {
    var buffer = [UInt8](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
    return String(cString: buffer)
}

func serverSostituibile(pid: Int32, percorso: String?, atteso: String) -> Bool {
    pid > 1 && pid != getpid() && percorso == atteso
}

private func pidServerPosseduto(_ eseguibile: URL) -> Int32? {
    let lettura = Process()
    lettura.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    lettura.arguments = ["-nP", "-a", "-iTCP:" + String(PORTA), "-sTCP:LISTEN", "-t"]
    let pipe = Pipe()
    lettura.standardOutput = pipe
    lettura.standardError = FileHandle.nullDevice
    do { try lettura.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    lettura.waitUntilExit()
    let pids = Set((String(data: data, encoding: .utf8) ?? "").split(whereSeparator: \.isWhitespace).compactMap { Int32($0) })
    guard pids.count == 1, let pid = pids.first,
          serverSostituibile(pid: pid, percorso: percorsoProcesso(pid), atteso: eseguibile.path) else { return nil }
    return pid
}

// MARK: - la voce nella barra

final class Barra: NSObject, NSApplicationDelegate {
    // Creato dentro applicationDidFinishLaunching: se lo si costruisce prima che
    // l'app sia inizializzata, la voce non compare nella barra.
    var voce: NSStatusItem!
    let menu = NSMenu()
    var timer: Timer?
    var processoServer: Process?
    var logServer: FileHandle?
    var finestra: Finestra?
    private let semAvvio = DispatchSemaphore(value: 1)
    private var preparazioneInCorso = false
    private var istanzaVisualizzata: String?
    private var ultimaMemoria: Memoria?
    private var ricevutaMemoria = Date.distantPast
    private var richiestaInCorso = false
    private var quadroMenu: QuadroMenu?
    private var ultimiRuntime: [Runtime]?
    private var ricevutiRuntime = Date.distantPast
    private var menuAperto = false

    func applicationDidFinishLaunching(_ n: Notification) {
        // Se è già in esecuzione, un secondo avvio non deve sembrare "non è successo
        // niente": apre il pannello e si chiude, lasciando il primo al suo posto.
        let mie = Bundle.main.bundleIdentifier.map {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0)
        } ?? []
        if let altra = mie.first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            if let url = altra.bundleURL {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            NSApp.terminate(nil)
            return
        }

        // App regolare e status item nativo convivono. Il bundle avvia questo
        // eseguibile direttamente, senza wrapper che alterino il lancio AppKit.
        voce = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        voce.isVisible = true
        if let b = voce.button {
            // Un simbolo di sistema alla dimensione giusta per la barra: il
            // carattere "◔" veniva disegnato minuscolo e non si distingueva.
            let conf = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            if let img = NSImage(systemSymbolName: "memorychip.fill",
                                 accessibilityDescription: "theLAAP")?
                            .withSymbolConfiguration(conf) {
                img.isTemplate = true          // si adatta a barra chiara o scura
                b.image = img
                b.imagePosition = .imageLeading
            } else {
                b.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
                b.title = "◉"
            }
            b.toolTip = "theLAAP — clicca per il pannello"
        }

        collegaMenuTray()

        // La finestra parte una volta sola; rete e timer non riattivano l'app.
        DispatchQueue.main.async {
            self.apriDalTray()
        }
        aggiorna()
        timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.aggiorna() }
        RunLoop.main.add(timer!, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(dopoRisveglio),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func dopoRisveglio() { aggiorna() }

    func aggiornaIndicatore() {
        let stato = Indicatore(ultimaMemoria, ricevuta: ricevutaMemoria)
        guard let b = voce?.button else { return }
        b.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        b.title = stato.titolo
        b.image = NSImage(systemSymbolName: stato.simbolo, accessibilityDescription: "theLAAP")
        b.image?.isTemplate = true
        b.toolTip = stato.dettaglio + "\nClic: riepilogo · dal riepilogo apri theLAAP"
        b.setAccessibilityLabel("theLAAP")
        b.setAccessibilityValue(b.toolTip)
    }

    func aggiorna() {
        aggiornaIndicatore()
        guard !richiestaInCorso else { return }
        richiestaInCorso = true
        let gruppo = DispatchGroup()
        gruppo.enter()
        chiedi("/api/memoria", Memoria.self) { m in
            DispatchQueue.main.async {
                // A failed request must not erase a still-fresh snapshot.
                if let m { self.ultimaMemoria = m; self.ricevutaMemoria = Date() }
                gruppo.leave()
            }
        }
        gruppo.enter()
        chiedi("/api/runtime", [Runtime].self) { r in
            DispatchQueue.main.async {
                if let r { self.ultimiRuntime = r; self.ricevutiRuntime = Date() }
                gruppo.leave()
            }
        }
        gruppo.notify(queue: .main) {
            self.richiestaInCorso = false
            self.aggiornaIndicatore()
            // Never change a custom item's dimensions during menu tracking.
            if self.menuAperto, let quadro = self.quadroMenu,
               quadro.dati.carte.count == (self.ultimiRuntime?.count ?? 0) {
                quadro.aggiorna(memoria: self.ultimaMemoria, runtime: self.ultimiRuntime,
                    ricevuta: self.ricevutaMemoria, runtimeVerificati: self.runtimeFreschi)
            }
        }
    }
    private var runtimeFreschi: Bool { Date().timeIntervalSince(ricevutiRuntime) <= 30 }

    // MARK: azioni

    /// Un solo avvio per volta, sempre fuori dal thread AppKit. Il figlio
    /// usa solo il bundle e una directory non protetta da TCC.
    func avviaServerSeSpento() throws -> IdentitaServer {
        semAvvio.wait()
        defer { semAvvio.signal() }
        let versione = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let bin = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/aipanel")
        if let identita = URLSession.leggiSincrono(BASE + "/api/versione", IdentitaServer.self), identita.compatibile(con: versione) {
            return identita
        }
        if URLSession.pingaSincrono(BASE + "/api/runtime") {
            guard let pid = pidServerPosseduto(bin),
                  serverSostituibile(pid: pid, percorso: percorsoProcesso(pid), atteso: bin.path),
                  kill(pid, SIGTERM) == 0 else {
                throw ErroreAvvioServer(messaggio: "La porta del pannello è occupata da un server diverso. Non posso sostituirlo automaticamente.")
            }
            for _ in 0..<20 {
                if !URLSession.pingaSincrono(BASE + "/api/runtime", 0.2) { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard !URLSession.pingaSincrono(BASE + "/api/runtime", 0.2) else {
                throw ErroreAvvioServer(messaggio: "Il vecchio server del pannello non si è ancora chiuso.")
            }
            processoServer = nil
        }
        if processoServer?.isRunning != true {
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ErroreAvvioServer(messaggio: "Manca il server all’interno dell’app. Ricompila con ./build.sh --app.")
            }
            do {
                let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                    in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("theLAAP", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let log = directory.appendingPathComponent("server.log")
                if !FileManager.default.fileExists(atPath: log.path) {
                    FileManager.default.createFile(atPath: log.path, contents: nil)
                }
                let handle = try FileHandle(forWritingTo: log)
                try handle.seekToEnd()
                let p = Process()
                p.executableURL = bin
                p.arguments = ["-porta", String(PORTA)]
                p.currentDirectoryURL = directory
                var ambiente = ProcessInfo.processInfo.environment
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                ambiente["PATH"] = home + "/.local/bin:" + home + "/.cargo/bin:"
                    + "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
                    + (ambiente["PATH"] ?? "")
                p.environment = ambiente
                p.standardInput = FileHandle.nullDevice
                p.standardOutput = handle; p.standardError = handle
                try p.run()
                try? logServer?.close()
                processoServer = p; logServer = handle
            } catch { throw ErroreAvvioServer(messaggio: "Il server non parte: \(error.localizedDescription)") }
        }
        for _ in 0..<40 {
            if let identita = URLSession.leggiSincrono(BASE + "/api/versione", IdentitaServer.self, attesa: 0.5),
               identita.compatibile(con: versione) { return identita }
            if processoServer?.isRunning != true { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        throw ErroreAvvioServer(messaggio: "Il server non risponde. Dettagli in ~/Library/Application Support/theLAAP/server.log.")
    }

    @objc func apriPannello() {
        if finestra == nil {
            finestra = Finestra()
            finestra?.barra = self
        }
        finestra?.mostra()
        preparaPannello()
    }

    func preparaPannello() {
        guard !preparazioneInCorso, let f = finestra else { return }
        preparazioneInCorso = true
        let primaLettura = f.preparaCaricamento()
        DispatchQueue.global().async {
            let esito = Result { try self.avviaServerSeSpento() }
            DispatchQueue.main.async {
                self.preparazioneInCorso = false
                switch esito {
                case .failure(let errore): f.mostraErrore(errore.localizedDescription)
                case .success(let identita):
                    let cambiato = self.istanzaVisualizzata != nil && self.istanzaVisualizzata != identita.istanza
                    self.istanzaVisualizzata = identita.istanza
                    // A restarted server has a new CSRF token: reload only then
                    // (or on initial load), preserving the page on ordinary reopen.
                    if primaLettura || cambiato { f.ricarica() }
                }
                self.aggiorna()
            }
        }
    }

    func collegaMenuTray() {
        menu.delegate = self
        menu.autoenablesItems = false
        voce.menu = menu
    }

    @objc func apriDalTray() {
        menu.cancelTracking()
        apriPannello()
        finestra?.chiama("vai('home','tutti')")
    }

    @objc func mostraStato() {
        guard let pulsante = voce?.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: pulsante)
    }

    // ── le voci del menu in alto ──────────────────────────────────────────
    // Target nil nel menu: AppKit risale la catena e arriva qui, che è il
    // delegato dell'app. Se la finestra non c'è, la si apre invece di non fare
    // niente — una voce di menu che tace è il difetto che abbiamo già pagato.
    private func conFinestra(_ cosa: @escaping (Finestra) -> Void) {
        if finestra == nil { apriPannello() }
        guard let f = finestra else { return }
        if f.window?.isVisible != true || f.window?.isMiniaturized == true { apriPannello() }
        cosa(f)
    }
    @objc func menuPalette() { conFinestra { $0.chiama("apriCmdk(true)") } }
    @objc func menuAiuto() { conFinestra { $0.chiama("vaiTab('aiuto')") } }
    @objc func menuPanoramica() { apriDalTray() }
    @objc func menuClient() { conFinestra { $0.chiama("vai('configurazioni')") } }
    @objc func menuControlli() { conFinestra { $0.chiama("vai('manutenzione')") } }
    @objc func menuFile() { conFinestra { $0.chiama("vai('config')") } }
    @objc func menuRicarica() { conFinestra { $0.ricarica() } }
    @objc func menuZoomPiu() { conFinestra { $0.zoom(0.1) } }
    @objc func menuZoomMeno() { conFinestra { $0.zoom(-0.1) } }
    @objc func menuZoomZero() { conFinestra { $0.zoomNormale() } }

    /// AppKit ha già attivato l'app. Non ripetere attivazione e caricamento
    /// quando la finestra c'è già, e non chiedere un secondo reopen di default.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || finestra?.window?.isMiniaturized == true { apriPannello() }
        else {
            finestra?.window?.makeKeyAndOrderFront(nil)
            preparaPannello()
        }
        return false
    }

    /// Chiudendo la finestra l'app resta nella barra dei menu, non muore.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }



    func applicationWillTerminate(_ n: Notification) {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        // Il server resta disponibile ai client; non si spengono i runtime AI.
        try? logServer?.close()
    }

}

// MARK: - il menu, ricostruito a ogni apertura

extension Barra: NSMenuDelegate {
    func menuWillOpen(_ m: NSMenu) {
        menuAperto = true
        m.removeAllItems()
        let apri = NSMenuItem(title: "Apri theLAAP", action: #selector(apriDalTray), keyEquivalent: "o")
        apri.target = self
        m.addItem(apri)
        m.addItem(.separator())
        let quadro = QuadroMenu(memoria: ultimaMemoria, runtime: ultimiRuntime,
            ricevuta: ricevutaMemoria, runtimeVerificati: runtimeFreschi)
        quadro.onApri = { [weak self] in self?.apriDalTray() }
        quadroMenu = quadro
        let riepilogo = NSMenuItem()
        riepilogo.view = quadro
        m.addItem(riepilogo)
        aggiorna()
    }
    func menuDidClose(_ menu: NSMenu) {
        menuAperto = false
        quadroMenu = nil
    }
}

/// Il menu principale dell'applicazione.
///
/// AppKit instrada le scorciatoie da tastiera **attraverso**
/// `NSApp.mainMenu`: senza, Cmd+A, Cmd+C, Cmd+V, Cmd+X e Cmd+Z non arrivano al
/// campo di testo, e Cmd+W / Cmd+M non chiudono né riducono la finestra. Era
/// esattamente il sintomo: "nei campi non funzionano i comandi classici, e
/// nella finestra nemmeno le cose normali di un'app".
///
/// Le voci usano i selettori standard di AppKit (`copy:`, `paste:`, …), che
/// AppKit risolve sul primo responder — dentro una WKWebView è il campo che ha
/// il fuoco.
func costruisciMenuPrincipale() -> NSMenu {
    let principale = NSMenu()

    func sottomenu(_ titolo: String, _ voci: [(String, Selector?, String, NSEvent.ModifierFlags)]) {
        let contenitore = NSMenuItem()
        let m = NSMenu(title: titolo)
        for (nome, azione, tasto, modificatori) in voci {
            if nome == "-" { m.addItem(.separator()); continue }
            let v = NSMenuItem(title: nome, action: azione, keyEquivalent: tasto)
            if !modificatori.isEmpty { v.keyEquivalentModifierMask = modificatori }
            m.addItem(v)
        }
        contenitore.submenu = m
        principale.addItem(contenitore)
    }

    sottomenu("theLAAP", [
        ("Informazioni su theLAAP", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []),
        ("-", nil, "", []),
        ("Nascondi theLAAP", #selector(NSApplication.hide(_:)), "h", [.command]),
        ("Nascondi gli altri", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        ("Mostra tutti", #selector(NSApplication.unhideAllApplications(_:)), "", []),
        ("-", nil, "", []),
        ("Esci da theLAAP", #selector(NSApplication.terminate(_:)), "q", [.command]),
    ])

    sottomenu("Modifica", [
        ("Annulla", Selector(("undo:")), "z", [.command]),
        ("Ripristina", Selector(("redo:")), "z", [.command, .shift]),
        ("-", nil, "", []),
        ("Taglia", #selector(NSText.cut(_:)), "x", [.command]),
        ("Copia", #selector(NSText.copy(_:)), "c", [.command]),
        ("Incolla", #selector(NSText.paste(_:)), "v", [.command]),
        ("Seleziona tutto", #selector(NSText.selectAll(_:)), "a", [.command]),
    ])

    // Le voci del pannello non rifanno niente: chiamano le stesse funzioni della
    // pagina. Servono a rendere di sistema — e quindi visibili, con la loro
    // scorciatoia scritta accanto — cose che altrimenti si scoprono per caso.
    sottomenu("Pannello", [
        ("Stato rapido…", #selector(Barra.mostraStato), "", []),
        ("-", nil, "", []),
        ("Chiedi o comanda…", #selector(Barra.menuPalette), "k", [.command]),
        ("Aiuto del pannello", #selector(Barra.menuAiuto), "/", [.command]),
        ("-", nil, "", []),
        ("Panoramica", #selector(Barra.menuPanoramica), "1", [.command]),
        ("Client", #selector(Barra.menuClient), "2", [.command]),
        ("Controlli", #selector(Barra.menuControlli), "3", [.command]),
        ("File", #selector(Barra.menuFile), "4", [.command]),
        ("-", nil, "", []),
        ("Ricarica il pannello", #selector(Barra.menuRicarica), "r", [.command]),
    ])

    sottomenu("Vista", [
        ("Ingrandisci", #selector(Barra.menuZoomPiu), "+", [.command]),
        ("Riduci", #selector(Barra.menuZoomMeno), "-", [.command]),
        ("Dimensione reale", #selector(Barra.menuZoomZero), "0", [.command]),
        ("-", nil, "", []),
        ("Schermo intero", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])

    sottomenu("Finestra", [
        ("Mostra theLAAP", #selector(Barra.apriPannello), "", []),
        ("Riduci a icona", #selector(NSWindow.performMiniaturize(_:)), "m", [.command]),
        ("Zoom", #selector(NSWindow.performZoom(_:)), "", []),
        ("Porta tutte in primo piano", #selector(NSApplication.arrangeInFront(_:)), "", []),
        ("-", nil, "", []),
        ("Chiudi", #selector(NSWindow.performClose(_:)), "w", [.command]),
    ])
    NSApp.windowsMenu = principale.items.last?.submenu

    return principale
}
