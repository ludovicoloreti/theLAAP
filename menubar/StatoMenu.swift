import Cocoa

func gbMenu(_ valore: Double) -> String {
    if valore > 0 && valore < 0.1 {
        return String(format: "%.0f", locale: Locale(identifier: "it_IT"), valore * 1000) + " MB"
    }
    return String(format: "%.1f", locale: Locale(identifier: "it_IT"), valore) + " GB"
}

enum Pastello {
    static let ai = NSColor(srgbRed: 0.59, green: 0.80, blue: 0.94, alpha: 1)
    static let altre = NSColor(srgbRed: 0.76, green: 0.69, blue: 0.89, alpha: 1)
    static let libera = NSColor(srgbRed: 0.66, green: 0.84, blue: 0.73, alpha: 1)
    static func programma(_ chiave: String) -> NSColor {
        let colori: [NSColor] = [ai, altre, libera,
            NSColor(srgbRed: 0.95, green: 0.75, blue: 0.62, alpha: 1),
            NSColor(srgbRed: 0.91, green: 0.70, blue: 0.79, alpha: 1),
            NSColor(srgbRed: 0.88, green: 0.83, blue: 0.61, alpha: 1)]
        let indice = chiave.utf8.reduce(0) { ($0 * 31 + Int($1)) % colori.count }
        return colori[indice]
    }
}

struct SegmentoMemoria {
    let nome: String
    let gb: Double
    let colore: NSColor
}

struct CartaDati {
    let runtime: Runtime
    let statoVerificato: Bool
    let gb: Double?
    let stima: Bool
    let modelli: [String]?
}

/// The chart and the program cards share one snapshot. The installed-model
/// catalog is deliberately not used: only memoria.caricati means loaded.
struct QuadroDati {
    let carte: [CartaDati]
    let segmenti: [SegmentoMemoria]
    let totaleGB: Double?
    let usataGB: Double?
    let aiGB: Double?
    let disponibiliModelliGB: Double?
    let stima: Bool
    let messaggio: String
    let modelli: Int?
    let avvisi: [String]

    init(memoria: Memoria?, runtime: [Runtime]?, ricevuta: Date = Date(), ora: Date = Date(), runtimeVerificati: Bool = true) {
        let eta = memoria?.etaSecondi.map { Double($0) + max(0, ora.timeIntervalSince(ricevuta)) }
        let valida = eta.map { $0 >= 0 && $0 <= 30 } == true
            && (memoria?.totaleGB ?? 0) > 0
        let m = valida ? memoria : nil
        carte = (runtime ?? []).map { r in
            let p = m?.processi?.first { $0.chiave == r.chiave }
            let verificati = m.map { !($0.modelliNonVerificati ?? []).contains(r.chiave) } == true
            return CartaDati(runtime: r, statoVerificato: runtimeVerificati, gb: p.map { Double($0.correnteByte) / 1e9 }, stima: p?.stimato == true,
                modelli: verificati ? m.map { $0.caricati.filter { $0.runtime == r.nome || $0.runtime == r.chiave }.map(\.nome) } : nil)
        }
        messaggio = Indicatore(memoria, ricevuta: ricevuta, ora: ora).dettaglio
        disponibiliModelliGB = m?.disponibiliModelliGB
        stima = m?.processi?.contains { $0.stimato == true } == true
        modelli = (m?.modelliNonVerificati ?? []).isEmpty ? m?.caricati.count : nil
        avvisi = memoria?.avvisi ?? []
        guard let m else {
            totaleGB = nil; usataGB = nil; aiGB = nil; segmenti = []; return
        }
        totaleGB = m.totaleGB
        aiGB = m.occupatiGB.flatMap { $0 <= m.totaleGB ? $0 : nil }
        let usata = min(m.totaleGB, max(aiGB ?? 0, m.usataGB ?? (m.totaleGB - m.liberaGB)))
        usataGB = usata
        var parti: [SegmentoMemoria] = []
        if usata > 0 { parti.append(SegmentoMemoria(nome: "Occupata, cache inclusa", gb: usata, colore: Pastello.altre)) }
        if m.totaleGB > usata { parti.append(SegmentoMemoria(nome: "Libera subito", gb: m.totaleGB - usata, colore: Pastello.libera)) }
        segmenti = parti
    }
}

final class GraficoMemoria: NSView {
    let segmenti: [SegmentoMemoria]
    init(frame: NSRect, segmenti: [SegmentoMemoria]) {
        self.segmenti = segmenti
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(segmenti.isEmpty ? "Memoria non verificata" : segmenti.map { $0.nome + ": " + gbMenu($0.gb) }.joined(separator: ", "))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let traccia = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        NSColor.quaternaryLabelColor.setFill(); traccia.fill()
        guard !segmenti.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        traccia.addClip()
        let totale = segmenti.reduce(0) { $0 + $1.gb }
        var x: CGFloat = 0
        for s in segmenti {
            let larghezza = bounds.width * CGFloat(s.gb / totale)
            s.colore.setFill()
            NSRect(x: x, y: 0, width: larghezza, height: bounds.height).fill()
            x += larghezza
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

private class VistaFlipped: NSView {
    override var isFlipped: Bool { true }
    @discardableResult
    func testo(_ stringa: String, _ frame: NSRect, dimensione: CGFloat = 12,
               peso: NSFont.Weight = .regular, colore: NSColor = .labelColor) -> NSTextField {
        let campo = NSTextField(labelWithString: stringa)
        campo.frame = frame; campo.font = .systemFont(ofSize: dimensione, weight: peso)
        campo.textColor = colore
        campo.lineBreakMode = .byTruncatingTail
        campo.toolTip = stringa
        addSubview(campo)
        return campo
    }
}

private final class CartaProgramma: VistaFlipped {
    private let tinta: NSColor
    init(_ dati: CartaDati, frame: NSRect) {
        tinta = Pastello.programma(dati.runtime.chiave)
        super.init(frame: frame)
        let r = dati.runtime
        let nome = testo(r.nome, NSRect(x: 12, y: 5, width: frame.width - 24, height: 32), dimensione: 12, peso: .semibold)
        nome.maximumNumberOfLines = 2; nome.lineBreakMode = .byWordWrapping
        testo(dati.statoVerificato && r.attivo ? "●" : "○", NSRect(x: 12, y: 37, width: 11, height: 14), dimensione: 9,
              colore: dati.statoVerificato && r.attivo ? .systemGreen : .secondaryLabelColor)
        let stato = testo(!dati.statoVerificato ? "Stato non verificato" : (r.attivo ? "API attive" : "API non attive"),
              NSRect(x: 24, y: 36, width: 87, height: 15), dimensione: 9, colore: .secondaryLabelColor)
        stato.toolTip = !dati.statoVerificato ? "La lettura dello stato del programma non è aggiornata."
            : (r.attivo ? "Il programma risponde sulla porta \(r.porta)." : "Le API non rispondono sulla porta \(r.porta).")
        let misura = dati.gb.map { (dati.stima ? "~" : "") + gbMenu($0) } ?? "—"
        let numero = testo(misura, NSRect(x: 111, y: 35, width: frame.width - 123, height: 17), dimensione: 11, peso: .semibold)
        numero.alignment = .right
        let riassunto: String
        if let modelli = dati.modelli {
            if let primo = modelli.first {
                let compatto = primo.components(separatedBy: "--").last ?? primo
                riassunto = compatto + (modelli.count > 1 ? " +\(modelli.count - 1)" : "")
            } else { riassunto = "Nessun modello in memoria" }
        } else { riassunto = "Modelli da verificare" }
        let sintesi = testo(riassunto, NSRect(x: 12, y: 53, width: frame.width - 24, height: 15), dimensione: 10, colore: .secondaryLabelColor)
        sintesi.toolTip = dati.modelli?.joined(separator: "\n") ?? "La lettura dei modelli non è disponibile."
        toolTip = "\(r.nome) · porta \(r.porta)"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let sagoma = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        tinta.withAlphaComponent(0.13).setFill(); sagoma.fill()
        tinta.withAlphaComponent(0.4).setStroke(); sagoma.stroke()
    }
}

final class QuadroMenu: NSView {
    override var isFlipped: Bool { true }
    private(set) var dati: QuadroDati
    var onApri: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseUp(with event: NSEvent) { if event.type == .leftMouseUp { onApri?() } }
    init(memoria: Memoria?, runtime: [Runtime]?, ricevuta: Date = Date(), runtimeVerificati: Bool = true) {
        dati = QuadroDati(memoria: memoria, runtime: runtime, ricevuta: ricevuta, runtimeVerificati: runtimeVerificati)
        super.init(frame: .zero)
        aggiorna(memoria: memoria, runtime: runtime, ricevuta: ricevuta, runtimeVerificati: runtimeVerificati)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func aggiorna(memoria: Memoria?, runtime: [Runtime]?, ricevuta: Date, runtimeVerificati: Bool = true) {
        dati = QuadroDati(memoria: memoria, runtime: runtime, ricevuta: ricevuta, runtimeVerificati: runtimeVerificati)
        subviews.forEach { $0.removeFromSuperview() }
        let visibili = Array(dati.carte.prefix(6))
        let righe = (visibili.count + 1) / 2
        
        let inizioCarte = 160
        let altezzaCarta = 76
        let passoCarta = 86
        let extra = dati.carte.count > 6 ? 20 : 0
        let fondoCarte = inizioCarte + max(1, righe) * passoCarta - 10
        let altezza = fondoCarte + 16 + extra
        frame.size = NSSize(width: 408, height: altezza)
        let contenuto = VistaFlipped(frame: bounds)
        // AppKit can widen a custom menu item to fit the other rows. Keep
        // the whole grid centered so both outside margins remain equal.
        contenuto.autoresizingMask = [.minXMargin, .maxXMargin]
        addSubview(contenuto)
        contenuto.testo("MEMORIA AI", NSRect(x: 16, y: 10, width: 180, height: 16), dimensione: 10, peso: .semibold, colore: .secondaryLabelColor)
        let liberaTitolo = contenuto.testo("DISPONIBILE PER MODELLI", NSRect(x: 192, y: 10, width: 200, height: 16), dimensione: 10, peso: .semibold, colore: .secondaryLabelColor)
        liberaTitolo.alignment = .right
        contenuto.testo(dati.aiGB.map { (dati.stima ? "~" : "") + gbMenu($0) } ?? "—",
                       NSRect(x: 16, y: 27, width: 180, height: 33), dimensione: 27, peso: .semibold)
        let libera = dati.totaleGB.flatMap { totale in dati.usataGB.map { max(0, totale - $0) } }
        let valoreLibero = contenuto.testo(dati.disponibiliModelliGB.map(gbMenu) ?? "—",
                       NSRect(x: 212, y: 27, width: 180, height: 33), dimensione: 27, peso: .semibold)
        valoreLibero.alignment = .right
        contenuto.testo(dati.modelli.map { "\($0) modelli caricati" } ?? "Modelli non verificati",
                       NSRect(x: 16, y: 64, width: 190, height: 16), dimensione: 10, colore: .secondaryLabelColor)
        let totale = contenuto.testo(dati.disponibiliModelliGB == nil ? "Disponibilità non verificata" : "margini di sicurezza già esclusi",
                       NSRect(x: 212, y: 64, width: 180, height: 16), dimensione: 10, colore: .secondaryLabelColor)
        totale.alignment = .right
        let occupata = dati.usataGB.map { "RAM occupata: " + gbMenu($0) } ?? "RAM occupata: —"
        contenuto.testo(occupata, NSRect(x: 16, y: 89, width: 190, height: 18), dimensione: 11, peso: .medium)
        let subito = contenuto.testo("Libera subito: " + (libera.map(gbMenu) ?? "—"),
                       NSRect(x: 212, y: 89, width: 180, height: 18), dimensione: 11, peso: .medium)
        subito.alignment = .right
        contenuto.addSubview(GraficoMemoria(frame: NSRect(x: 16, y: 112, width: 376, height: 10), segmenti: dati.segmenti))
        let spiegazione = contenuto.testo((dati.totaleGB.map { "Totale: " + gbMenu($0) + ". " } ?? "") + "L’occupata include cache recuperabile da macOS.",
                       NSRect(x: 16, y: 130, width: 376, height: 17), dimensione: 9, colore: .secondaryLabelColor)
        spiegazione.toolTip = "Viola: memoria occupata, compresa la cache. Verde: libera subito. Il valore in alto a destra è la stima disponibile per un nuovo modello dopo i margini di sicurezza; ogni avvio viene verificato di nuovo."
        for (i, carta) in visibili.enumerated() {
            contenuto.addSubview(CartaProgramma(carta, frame: NSRect(x: 16 + (i % 2) * 192, y: inizioCarte + (i / 2) * passoCarta, width: 184, height: altezzaCarta)))
        }
        if visibili.isEmpty {
            contenuto.testo(runtime == nil ? "Stato dei programmi non disponibile" : "Nessun programma configurato",
                              NSRect(x: 16, y: inizioCarte + 16, width: 376, height: 28), dimensione: 12, colore: .secondaryLabelColor)
        }
        if dati.carte.count > 6 {
            contenuto.testo("Altri \(dati.carte.count - 6) programmi nel pannello", NSRect(x: 16, y: fondoCarte + 8, width: 376, height: 18), dimensione: 11, colore: .secondaryLabelColor)
        }
        toolTip = dati.messaggio
        needsDisplay = true
    }
}
