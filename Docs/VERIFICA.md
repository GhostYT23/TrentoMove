# Verifica

Per lo stato aggiornato dei test e della build per simulatore, consulta [GitHub Actions](https://github.com/GhostYT23/TrentoMove/actions). Una build per simulatore non conferma l’installazione su iPhone o il funzionamento del feed in tempo reale.

## Verifica storica della versione 0.4.4

- Swift 6.0.3 su Linux: **80 test XCTest, 0 errori, 0 skip**, 5,682 secondi.
- Otto regressioni aggiunte: precisione nonzero e assente nello storico BusOne, isolamento dal decoder generico, precisione malformata, avanzamento del solo orologio/header, NO_DATA/fermate saltate/departure/solo delay, anticipo/puntualità, cache della precisione.
- Conservati i 72 test su geometria della barra, arrivi, avanzamento, identità, routing, calendari e importazione GTFS reale.
- Parsing dei 12 file App con swiftc -frontend -parse; progetto Xcode rigenerato (0.4.4 build 9), riferimenti, plist, orientamenti, XML e JSON verificati.

Log completo in test-results.txt. Nessun SDK Apple o simulatore disponibile: non è stata eseguita una build iOS, una prova grafica, VoiceOver o un collaudo live end-to-end. L'interpretazione dello storico BusOne è basata sulla documentazione del provider e testata con fixture deterministiche, non su un payload autenticato del dispositivo dell'utente. Provare Linee → corsa e Viaggio, sosta/movimento, Riduci movimento, rotazione, nomi lunghi e perdita rete.
