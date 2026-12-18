# Verifica

Per lo stato aggiornato dei test e della build per simulatore, consulta [GitHub Actions](https://github.com/GhostYT23/TrentoMove/actions). Una build per simulatore non conferma l’installazione su iPhone o il funzionamento del feed in tempo reale.

## Versione 0.5.0

| Controllo | Esito e perimetro |
| --- | --- |
| Swift 6.1.2 su Linux con il GTFS incluso | 98 test superati in Debug (6,154 s) e Release (2,185 s), nessun errore. Tempi della suite, esclusa la compilazione. |
| Preferenze BusOne | Prima installazione, salvataggio, migrazione con servizio acceso e spento, file corrotto, intestazioni dei tre endpoint. |
| Prova di rete | Il catalogo ZIP e i due feed JSON hanno risposto con HTTP 200 al client della versione 0.5.0, senza avvisi sul contatto. |
| Associazioni sul campione scaricato | Su una finestra di due ore prima e dopo il timestamp del feed, 23 corse con scarto disponibile, di cui 7 con posizione utilizzabile. Un solo campione, senza una misura indipendente della posizione reale. |
| Build Apple | [Verifica su simulatore](https://github.com/GhostYT23/TrentoMove/actions/workflows/ios.yml) e [pacchetti Release](https://github.com/GhostYT23/TrentoMove/actions/workflows/package.yml). Consultare il risultato del commit o tag desiderato. |

Il controllo del primo avvio usa un simulatore iPhone, verifica che il processo resti attivo e legge il database SQLite importato. I test di rete sono separati dalla CI per evitare dipendenze dalla disponibilità del fornitore. I dati BusOne grezzi restano fuori dal repository.

### Verifiche manuali su iPhone

- Installare con firma valida, provare senza rete e verificare ricerca tra fermate, linee e orari.
- Aggiornare una versione precedente con BusOne disattivato e ripetere con BusOne attivo. Controllare che la scelta persista.
- Confrontare una corsa attiva con i passaggi osservati, controllare il capolinea, togliere la rete e verificare il ritorno agli orari programmati.
- Provare permessi negati, promemoria, VoiceOver, rotazione e dimensioni del testo maggiorate.

I [benchmark del routing](BENCHMARK_ROUTING.md) misurano il pianificatore locale. Il tempo completo su dispositivo comprende anche interfaccia e servizi Apple.

## Verifica storica della versione 0.4.4

- Swift 6.0.3 su Linux: **80 test XCTest, 0 errori, 0 skip**, 5,682 secondi.
- Otto regressioni aggiunte: precisione nonzero e assente nello storico BusOne, isolamento dal decoder generico, precisione malformata, avanzamento del solo orologio/header, NO_DATA/fermate saltate/departure/solo delay, anticipo/puntualità, cache della precisione.
- Conservati i 72 test su geometria della barra, arrivi, avanzamento, identità, routing, calendari e importazione GTFS reale.
- Parsing dei 12 file App con swiftc -frontend -parse; progetto Xcode rigenerato (0.4.4 build 9), riferimenti, plist, orientamenti, XML e JSON verificati.

Log completo in test-results.txt. Nessun SDK Apple o simulatore disponibile: non è stata eseguita una build iOS, una prova grafica, VoiceOver o un collaudo live end-to-end. L'interpretazione dello storico BusOne è basata sulla documentazione del provider e testata con fixture deterministiche, non su un payload autenticato del dispositivo dell'utente. Provare Linee → corsa e Viaggio, sosta/movimento, Riduci movimento, rotazione, nomi lunghi e perdita rete.
