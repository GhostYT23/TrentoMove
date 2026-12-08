# Fonti e osservazioni verificate

Per licenze, attribuzioni e condizioni dei servizi esterni, vedi [Third-party notices](../THIRD_PARTY_NOTICES.md). Il presente documento conserva le osservazioni tecniche e storiche sui feed.

Data della verifica: 27 ottobre 2026. Gli URL sono fonti consultate, non contratti di disponibilità futura.

## Trentino trasporti

- Open data: https://www.trentinotrasporti.it/en/opendata
- Feed scaricato: https://www.trentinotrasporti.it/opendata/google_transit_urbano_tte.zip
- Catalogo urbano: https://www.trentinotrasporti.it/viaggia-con-noi/urbano/trento
- Licenza dichiarata sulla pagina Open Data: CC BY 4.0.

Il download del feed ha restituito HTTP 200. Lo ZIP include agency, routes, stops, trips, stop_times, calendar, calendar_dates, shapes, transfers, feed_info e stopslevel. `frequencies.txt` non è presente.

Il feed originale include Trento, Rovereto, intracomunale Lavis e funivia. L'agenzia 12 da sola non distingue i bacini: l'app usa una selezione di route_id confermati confrontando numerazione e descrizione con il catalogo ufficiale di Trento. `Docs/feed-audit.json` contiene inventario, versione, intervallo di validità e SHA-256 del file.

Osservazioni necessarie all'import:

- BOM UTF-8 presente in alcuni file, assente in altri.
- Nomi con virgolette interne in campi non racchiusi tra virgolette: il parser conserva questi caratteri letterali.
- stop_times del feed osservato non include pickup_type/drop_off_type: viene applicato il default GTFS 0.
- Il file transfers contiene anche coppie di fermate diverse con minimo zero: zero non viene interpretato come teletrasporto; il trasferimento pedonale effettivo viene verificato.
- Le date e la versione effettive dell'app vengono lette da feed_info e dai calendari, non ricavate dal testo della pagina web.

## Muoversi

Documentazione indipendente consultata: https://github.com/matteocontrini/trentino-trasporti-api

Prova senza credenziali: `GET https://app-tpl.tndigit.it/gtlservice/routes?areas=23` → **HTTP 401 Unauthorized**. Questo prova soltanto che quella richiesta non autenticata non è accessibile; non dimostra che l'API sia cessata o non utilizzabile con autorizzazione. Nessun tentativo di recuperare credenziali da applicazioni terze.

## BusOne

Pagina del provider: https://proxy.busone.app/trentino/

La pagina dichiara TripUpdates e VehiclePositions, precisa che le posizioni sono simulate e richiede identificazione del client per richieste automatizzate tramite `X-BusOne-Client` e `X-BusOne-Use`. Pubblica condizioni differenti per usi personali/non commerciali e altri usi.

Nelle versioni iniziali era presente solo il provider nullo. La versione 0.3 aggiunge l’adapter descritto sotto. Il controllo HTTP ha ricevuto 403: il feed live e la copertura delle associazioni restano da verificare dal dispositivo. Nessun nome o indirizzo di contatto inventato è stato inviato come identificazione.

## Specifiche e dipendenze

- GTFS Schedule Reference: https://gtfs.org/documentation/schedule/reference/
- Apple MapKit: https://developer.apple.com/documentation/mapkit
- Privacy Manifest: https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api
- ZIPFoundation 0.9.19: https://github.com/weichsel/ZIPFoundation/tree/0.9.19

Gli orari GTFS sono secondi da “mezzogiorno locale meno 12 ore” del giorno di servizio. Il modello evita di trattare 25:10 come un orario non valido e usa il fuso Europe/Rome indicato nel feed.


## Aggiornamento realtime — versione 0.3, 27 ottobre 2026

- Documentazione primaria BusOne: https://proxy.busone.app/trentino/ . GET identificati tramite X-BusOne-Client (app e contatto), X-BusOne-Use personal per questa integrazione privata. Nessuna API key. Uso commerciale soggetto alle condizioni del fornitore.
- Statico di associazione: https://proxy.busone.app/trentino/gtfs.zip . ID condivisi con il realtime BusOne; non assunti identici al GTFS ufficiale. Le corrispondenze vengono costruite da paline, percorso completo, orari e calendario.
- TripUpdates JSON: https://proxy.busone.app/trentino/gtfs-rt/trip-updates.json . Dal controllo HTTP di questo ambiente risposta 403, quindi nessuna attestazione di funzionamento live o copertura.
- BusOne dichiara VehiclePositions simulate e TripUpdates con osservazioni e previsioni dei passaggi. L’app non scarica né mostra VehiclePositions come GPS reale.
- Riferimento standard: https://gtfs.org/documentation/realtime/reference/ . Ritardo esplicito positivo/negativo/zero; NO_DATA, SKIPPED e CANCELED trattati separatamente. La freschezza usa timestamp della corsa e del feed; una nuova emissione non ringiovanisce una vecchia osservazione.

Gli orari del planner rimangono GTFS ufficiali. Il realtime aggiunto riguarda la consultazione della singola corsa e delle partenze, senza ricalcolo delle coincidenze.


## Diagnosi Metal — versione 0.3.1

- Log diagnostico originale: assert MTLDebugDevice su rilascio anticipato di CAMetalLayer Display Drawable. È la prova del punto di arresto, non del chiamante responsabile.
- https://github.com/react-native-maps/react-native-maps/blob/master/README.md — i manutentori documentano crash analoghi con Apple Maps e Metal API Validation sotto Xcode e il workaround di disabilitare quella diagnostica. Il loro contesto non dimostra automaticamente la causa di questa app SwiftUI.
- https://developer.apple.com/documentation/xcode/validating-your-apps-metal-api-usage — diagnostica API Metal di Xcode.
- https://fuchsia.googlesource.com/third_party/cmake/+/fc6545b1441586b5a96a0e1d5bafc7b780c46a9e/Source/cmXCodeScheme.cxx — generatore di schemi: enableGPUValidationMode=1 corrisponde a NO, assenza dell’attributo a YES.

Il workaround è dichiarato separatamente dalle modifiche preventive al layout. La diagnosi sul dispositivo deve confrontare i due schemi e l’avvio senza debugger.
