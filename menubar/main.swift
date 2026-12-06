import Cocoa

let app = NSApplication.shared
let delegato = Barra()
app.delegate = delegato
// Politica stabile dall'avvio all'uscita: cambiarla a runtime riorganizza il
// Dock e la barra dei menu durante il passaggio in primo piano.
app.setActivationPolicy(.regular)
// Il pannello è una finestra sola. Lasciando le schede attive, macOS aggiunge
// da sé «Mostra la barra dei pannelli» e «Mostra tutti i pannelli» dentro Vista:
// due voci che qui non governano niente.
NSWindow.allowsAutomaticWindowTabbing = false
app.mainMenu = costruisciMenuPrincipale()
app.run()
