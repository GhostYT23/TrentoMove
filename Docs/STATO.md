> **Archivio fino alla 0.4.4** · Per il comportamento attuale consulta la [guida](GUIDA.md), le [novità](../CHANGELOG.md) e le [verifiche](VERIFICA.md).

# Stato dell'implementazione rispetto alla specifica

Questa consegna è una prima versione con sorgenti, dati reali e test del motore. Non è dichiarata completa rispetto a tutti i criteri dell'allegato: la build iOS e la validazione su dispositivo restano da eseguire su Mac; l’adapter realtime opzionale è implementato ma non validato live; la navigazione automatica non è implementata.

| Area | Implementazione consegnata | Limite / verifica residua |
|---|---|---|
| Progetto iOS | Progetto Xcode già generato; SwiftUI, iOS 17+ | Non compilato su SDK Apple in questo ambiente |
| Interfaccia | Apertura animata con Riduci movimento, mappa, ricerca in alto, schede compatte, dettaglio in sheet; tab Esplora, Linee, Salvati | Pannello home fisso, non trascinabile; layout da verificare su iPhone e Dynamic Type grande |
| GTFS | ZIP ufficiale incluso, import in-app, download manuale, parser, validazione, SQLite, aggiornamento atomico | Niente aggiornamento automatico in background; allowlist da mantenere se cambiano gli ID |
| Bacino | 25 linee identificate dal catalogo Urbano Trento | Linee intracomunali Lavis escluse, linea urbana 17 inclusa |
| Routing | Scansione per round, itinerari diretti e fino a 2 cambi, orari, direzioni, varianti, restrizioni di salita/discesa, Pareto | Scansione delle singole corse; non RAPTOR classico ottimizzato per pattern |
| Calendari | Calendar, eccezioni, giorno di servizio, orari oltre 24:00, Europe/Rome e cambio d'ora | Le date fuori copertura producono errore |
| Ricerca data | Comando evidente e sheet dedicata: Adesso di default, parti alle, arriva entro, ultime entro le 23:59; il GPS conserva la selezione | Finestra di ricerca 24 ore; non copre tutta la notte successiva nella modalità ultime corse |
| Pedonale | MapKit per accesso, uscita e trasferimenti proposti; cache persistente; solo camminata | Nuovi percorsi richiedono rete; tutti i candidati entro 1,2 km per estremità; massimo 24 cicli di verifica |
| Trasferimenti | Margine configurabile, regole base transfers.txt, candidati geografici verificati prima della visualizzazione | Frequenze e trasferimenti condizionati a specifiche corse/linee non supportati; il nuovo feed viene rifiutato |
| Ricerca luoghi | Fermate offline, ricerca/autocompletamento MapKit con debounce, selezione mappa e posizione corrente | Nessun geocoder offline generale |
| Risultati | Fino a 3 alternative ordinate per arrivo/partenza, filtrate per durata e attese ragionevoli | Ricerca limitata ai candidati dichiarati; nessuna promessa di ottimo globale su tutta la rete pedonale |
| Dettagli | Timeline, fermate attraversate, geometria GTFS, camminata, apertura Apple Maps | Shape ritagliata per prossimità alle fermate; qualità dipendente dalla geometria del feed |
| Fermate | Paline distinte, direzioni, preferiti e tabellone arrivi ordinato per stima recente, con ritardi/anticipi/countdown | Le direzioni descrivono il feed; le partenze dipendono dal calendario |
| Consiglio GPS | “Fermata migliore da qui”, confronto di tutte le paline entro 1,2 km, verifica iterativa dei percorsi a piedi, consiglio motivato | Richiede permesso GPS e MapKit per camminate non in cache; ottimizzazione limitata al raggio, ai cambi e ai dati disponibili |
| Linee | Lista corse con stato del passaggio di riferimento e timeline Teorico/Stimato per fermata | Finestra di consultazione 24 ore |
| Preferiti | SwiftData, luoghi, fermate, cronologia, cancellazione | Nessuna sincronizzazione, nessun salvataggio di itinerari ricorrenti come oggetti separati |
| Realtime | Adapter HTTP BusOne, crosswalk completo con catalogo statico, decoder GTFS-RT JSON, stati, freschezza, polling in foreground | Attivazione facoltativa con contatto; endpoint HTTP 403 qui, nessun collaudo live; posizione schematica simulata dichiarata; nessun GPS reale o ricalcolo itinerari |
| Viaggio | Timeline durante attesa/corsa, posizione stimata sul tratto o in sosta, mirino alla salita; “Sono salito/Sono sceso” manuali | Nessun riconoscimento GPS di salita/discesa; nessun GPS del mezzo |
| Notifiche | Promemoria locale un minuto prima della partenza, attivato dall'utente | Nessun avviso automatico di discesa o coincidenza persa |
| Privacy | Nessun account/analytics, posizione solo su richiesta, salvataggio locale | Ricerca e camminata inviate a Apple MapKit; Privacy Manifest da rivedere per un'eventuale pubblicazione |
| Qualità | Test Swift del nucleo, feed reale, parser Swift della UI, CI macOS inclusa | Nessun test UI, VoiceOver, rendering, MapKit o prestazioni su dispositivo in questo ambiente |

## Workaround Metal 0.3.1

Lo schema normale disattiva API Validation Metal per il crash segnalato sotto debugger; il secondo schema MetalDiagnostics la mantiene. È un workaround, non una correzione verificata del ciclo di vita delle texture nel framework. Le mappe ora attendono dimensioni valide e non vengono rimosse durante un layout nullo temporaneo; l’animazione iniziale riguarda solo l’overlay. La prova finale GPU e dell’animazione resta su iPhone.

## Scelte operative

- Un fallimento nell'aggiornamento non cancella gli orari precedenti.
- Un trasferimento non verificabile viene escluso; non viene mostrato come se fosse certo.
- Se la verifica non converge entro il limite, la ricerca segnala errore.
- Il filtro di rete usa ID e numerazione attesa, non il confine del Comune e non il solo numero del bus.
- Il realtime non viene dedotto dal fatto che una corsa sia presente nell'orario.
- Per un collaudo pratico iniziare con ricerca tra fermate esatte; provare poi indirizzi e percorsi con cambi sul dispositivo.

## Completamento futuro

1. Eseguire `Scripts/verify.sh` su Mac e correggere eventuali incompatibilità con l'SDK Xcode utilizzato.
2. Collaudare MapKit e layout su iPhone, compresa assenza rete e permesso GPS negato.
3. Misurare e ottimizzare routing e numero di richieste pedonali su dispositivo.
4. Validare dal dispositivo accesso HTTP e associazione del catalogo BusOne corrente; confrontare orari/ritardi con il gestore. I test sintetici non certificano la copertura live.
5. Implementare notifiche di discesa e stato automatico soltanto con dati e permessi adeguati.

## Revisione UI 0.4.1

Home con pannello laterale scorrevole in orizzontale; mappa e istruzioni affiancate nei dettagli e nella navigazione manuale. Orari e stati usano un layout adattivo: niente intestazioni spezzate in colonne fisse da 52 punti. Verifica sintattica e dei metadati completata; collaudo visivo iOS ancora necessario. Vedi LAYOUT.md.

## Aggiornamento 0.4.2

La timeline usa VehiclePositions BusOne esclusivamente come posizione stimata. Il tracking GPS effettivo resta indisponibile; le informazioni precedenti che escludevano ogni uso di VehiclePositions sono superate da questa revisione. Scheda compatta, badge con icona 16×16, linea continua, selezione separata dall'avanzamento e mirino aggiornato. Suite: 60 test superati. Nessuna build/rendering iOS o verifica live del nuovo endpoint in questo ambiente.

## Aggiornamento 0.4.3

Arrivi confermati con ora e scarto effettivo, memoria limitata alla sessione. Timeline con singola polilinea e nodi ancorati al layout; indicatore sul segmento durante il movimento, sul nodo durante la sosta. Viaggio apre la timeline; mirino alla fermata di salita e comando distinto Segui bus. 72 test del nucleo superati. Nessuna build/rendering iOS o validazione live end-to-end in questo ambiente. Dettagli in LAYOUT.md e VERIFICA.md.

## Aggiornamento 0.4.4

Pallino pulsante, riga evidenziata con distinzione sosta/avvicinamento, ricevuta di arrivo condivisa e visibile da Linee. Corretto il criterio di arrivo per BusOne mantenendo l'incertezza della misura e i controlli di identità/freschezza. 80 test del nucleo superati; verificati sintassi e progetto. Build iOS, rendering e collaudo live sul dispositivo restano da eseguire. Vedi LAYOUT.md per il contratto del provider adottato.
