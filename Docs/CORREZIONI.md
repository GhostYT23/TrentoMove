> **Archivio fino alla 0.4.4** · Per il comportamento attuale consulta la [guida](GUIDA.md), le [novità](../CHANGELOG.md) e le [verifiche](VERIFICA.md).

# Correzioni 0.4.4

- Marcatore bus sostituito con pallino pulsante più visibile; riga corrente/di arrivo evidenziata per intero. Rispetto di Riduci movimento e stato della scena.
- ArrivalReceipt condiviso in Linee e Viaggio: frase Arrivato alle, scarto effettivo, teorico e precisione.
- Corretto il filtro uncertainty=0 nell'adapter BusOne usando il contratto documentato dello storico osservato. Il default generico resta prudente e le previsioni scadute non vengono promosse dall'orologio.
- Lista Linee con ultimo passaggio e prossima previsione; conservazione temporanea delle corse terminate, cache attiva anche fuori da Viaggio.
- 80 test superati. Note precedenti sotto, superate dove contrastano con questa revisione.

# Correzioni 0.4.3 — 13 novembre 2026

- Separati arrivo confermato e previsione: la sola scadenza dell'orario non prova il passaggio.
- Ritardo effettivo mantenuto nel colore e nella didascalia dell'arrivo; supportati anticipo, puntualità e scarti inferiori al minuto.
- Cache per corsa/data/sequenza, senza confondere paline ripetute. Le correzioni più recenti sostituiscono quelle vecchie; fermate saltate/cancellazioni non conservano una ricevuta incompatibile.
- Sostituiti i segmenti per riga con un'unica barra azzurra bordata, disegnata sulle coordinate effettive dei nodi.
- Il mezzo in transito non illumina più la prossima fermata: appare fra la precedente e la successiva. La selezione della salita resta un'etichetta distinta.
- Mirino alla salita; pulsante bus per seguire il mezzo. Scroll manuale sospende il seguito.
- Durante l'attesa e a bordo, la navigazione mostra la corsa completa con controlli manuali compatti. La camminata conserva mappa e istruzioni adattive.

Le note seguenti documentano versioni precedenti e sono superate dove contrastano con la 0.4.3.

# Correzione del 27 ottobre 2026

Risolto l’errore di compilazione segnalato da Xcode: `Type ShapeStyle has no member brand`.

Le tre chiamate `.tint(.brand)` sui Marker di MapKit sono state sostituite con `.tint(Color.brand)` in HomeView.swift, JourneyViews.swift e BrowseViews.swift. Il tipo esplicito evita che il compilatore cerchi la proprietà brand su ShapeStyle.

Verifica: confronto delle tre sostituzioni e controllo di integrità dello ZIP. Nessuna nuova esecuzione della suite del routing: il motore non è stato modificato. La build completa iOS va ripetuta in Xcode sul Mac.

I warning sui delegate, pkg-config e ZIPFoundation visibili nello screenshot non sono l’errore bloccante e non sono stati modificati in questa correzione.

## Versione 0.2 — versi e consiglio GPS

Aggiunti StopDirectionIndex, CandidateStops, BoardingAdvice e VerifiedJourneyPlanner nel nucleo testabile. Aggiunto StopViews.swift al progetto Xcode. La selezione automatica confronta tutti i candidati entro 1,2 km e verifica accesso/uscita/cambi prima della visualizzazione. I cambi degli input invalidano la ricerca nel modello, evitando che l'aggiornamento GPS annulli la nuova ricerca mediante onChange della vista. Tutti i precedenti fix Color.brand sono mantenuti.

## Versione 0.3 — alternative, planner e orari

JourneySelection separa il criterio di visualizzazione dal fronte Pareto: limiti su durata/attese, ordinamento temporale e deduplicazione. Regressione del risultato da 1.165 minuti coperta dai test. TravelScheduleView espone data/ora con Applica/Annulla e conserva la scelta usando il GPS.

Timetable calcola le effettive corse del giorno, incluse quelle oltre mezzanotte. Linee, fermate e itinerari aprono TripTimetableView con ogni passaggio programmato. RealtimeStore e RealtimeCatalog implementano accesso BusOne identificato e facoltativo, cache del catalogo, associazione rigorosa, polling visibile e fallback senza finte puntualità. RealtimeIdentityIndex importa stop_times in streaming per limitare la memoria; nessuna associazione basata solo sul numero linea o sul suffisso degli ID. RealtimeSnapshot distingue dati assenti/vecchi da anticipo, ritardo e zero esplicito.

Colori adattivi e contrasto dei badge migliorati; preservate le chiamate esplicite Color.brand che correggevano l’errore Xcode precedente. Tutti i nuovi file App sono inclusi nel progetto rigenerato. Versione 0.3.0, build 3.


## Versione 0.3.1 — animazione iniziale e assert Metal

Il log utente identifica l’assert `notifyExternalReferencesNonZeroOnDealloc` su una texture CAMetalLayer Display Drawable, ancora usata da un command buffer. Non è un errore del routing e la riga `width=0 height=0` non descrive la texture finale da 2532×2532. Non è stato ricevuto il backtrace completo e non è possibile attribuire con certezza il rilascio a codice applicativo o framework.

Aggiunto un workaround di debug esplicito: schema TrentoMove con `enableGPUValidationMode="1"` (validazione API Metal disattiva) e schema TrentoMove-MetalDiagnostics con validazione attiva. Non vengono alterate protezioni del dispositivo, servizi Maps o accelerazione GPU. Questo non corregge né dimostra innocuo il rilascio sottostante; occorre confronto sul dispositivo.

Aggiunto StableMapSurface a tutte le mappe: montaggio dopo layout finito e non nullo, identità conservata durante proposte temporanee nulle, niente animazione delle dimensioni native. LaunchExperience anima esclusivamente un overlay SwiftUI e disabilita l’interazione con la home finché visibile; gestisce cancellazione della task e Riduci movimento. Il bus segue la stessa curva parziale tracciata, senza immagini o video esterni. Info.plist e asset LaunchBackground allineano il colore del launch screen.

Callback delegate nonisolated con hop esplicito al MainActor e trasferimento dei soli dati GPS necessari; closure di avanzamento separata con controllo generazione; pkg-config SQLite limitato a Linux. Nessuna soppressione globale dei warning. Versione 0.3.1, build 4.


## Versione 0.4 — tabellone realtime e interfaccia

Aggiunto ArrivalBoard nel nucleo: include candidati con orario passato quando una previsione recente li mantiene in arrivo, ordina per previsione e separa la consultazione programmata. Copertura con quattro nuove regressioni, totale 51 test superati.

Nuovi componenti TransitUI: badge di stato, colonne Teorico/Stimato, countdown esplicitamente qualificato, righe compatte del tabellone e timeline accessibile. La lista delle corse espone il passaggio di riferimento e il suo aggiornamento. Le viste aggiornano il tempo ogni 10 secondi; il servizio condiviso mantiene il limite delle richieste a circa 40 secondi. Le risposte di una precedente selezione data non sovrascrivono la selezione corrente. Rilevazioni vecchie/assenti non diventano puntualità.

Home alleggerita: campi e consiglio fermata compatti, rimosso comando GPS duplicato. Animazione e schemi Metal della 0.3.1 inclusi. Versione 0.4.0, build 5. Live BusOne ancora non validato dall’ambiente (HTTP 403 al nuovo controllo).

## Versione 0.4.1 — layout adattivo

Corretto il vincolo fisso da 52 punti che spezzava Teorico/Stimato nella testata della corsa. Le etichette ora accompagnano ogni coppia di orari, con larghezze scalate e disposizione verticale per testo molto grande. Nomi e orari vengono separati quando non entrano affiancati; gli stati live hanno una forma breve visiva e mantengono quella completa per VoiceOver.

Home in orizzontale: pannello laterale con un solo scroll verticale e mappa adiacente, mantenendo una sola istanza della superficie nativa. Itinerario e navigazione usano AnyLayout per passare fra colonne e righe conservando l'identità della mappa e lo stato del viaggio. Schede risultato con linee e orari separati quando lo spazio è ridotto. Il pulsante Adesso non comprime più il DatePicker delle fermate.

Nessuna modifica al routing, agli orari o al decoder realtime. Il precedente workaround Metal resta invariato. Parsing Swift e metadati verificati; non è una prova di rendering o di stabilità GPU su iPhone.

## 0.4.2 — 10 novembre 2026

Rimossa la regressione del badge allungato: HStack esplicito e icona a misura fissa. Timeline senza inset List e segmenti continui. Aggiunto VehiclePositionSnapshot con decoder e associazione rigorosi; luce per posizione stimata distinta dalla fermata selezionata. Richiesta VehiclePositions opzionale e concorrente con TripUpdates; errori di posizione non cancellano le previsioni d'orario. Pull-to-refresh manuale non soggetto all'attesa del polling. Nove nuovi test, 60 complessivi superati. UI da collaudare su iPhone.
