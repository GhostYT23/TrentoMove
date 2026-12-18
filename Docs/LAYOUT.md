> **Archivio fino alla 0.4.4** · Per il comportamento attuale consulta la [guida](GUIDA.md), le [novità](../CHANGELOG.md) e le [verifiche](VERIFICA.md).

# UI 0.4.4 — 13 novembre 2026

## Barra delle fermate

Riferimento visivo: Muoversi in Trentino. Una sola polilinea azzurra (3 pt) con bordo grigio (7 pt) attraversa i centri dei nodi. Nodi azzurri da 15 pt con anello grigio, diametro complessivo 24 pt. Asse centrale x=32 pt, primo nodo x=20 e ultimo x=44, raccordi obliqui di massimo 20 pt. Il testo inizia a x=64; separatori solo nella colonna del contenuto.

Ogni nodo pubblica un Anchor<CGPoint>. La barra raccoglie gli anchor nel layout del contenitore: non dipende da un'altezza fissa o dalla somma di segmenti indipendenti. Nomi lunghi, Dynamic Type e rotazione modificano le coordinate e quindi il tracciato insieme. ScrollView/VStack a spaziatura zero; larghezza massima 760 pt. Icone dei badge a dimensione naturale, nessuna deformazione.

## Posizione e selezione

VehiclePositions STOPPED_AT illumina il nodo con un pallino pulsante. INCOMING_AT/IN_TRANSIT_TO disegna lo stesso pallino a metà del tratto schematico fra precedente e prossima fermata; non rappresenta la percentuale geografica percorsa. Prima del capolinea iniziale appare sopra il primo nodo. Senza dato recente, coerente e associabile non compare un indicatore. Restano i controlli di freschezza, data, linea, corsa e sequenza della 0.4.2.

Il punto centrale da 22 pt ha bordo bianco da 3 pt; alone fino a 40 pt e ciclo sinusoidale di 1,5 secondi. TimelineView ridisegna solo il marcatore, massimo 30 fps; Riduci movimento e scena inattiva sospendono la pulsazione. La riga della sequenza corrente ha fondo azzurro al 13%, accento laterale da 3 pt e titolo semibold/bold. L'etichetta distingue Bus qui da Bus in arrivo. L'indicatore non dipende dalla fermata scelta dall'utente. La salita è marcata “La tua fermata”. Il mirino scorre sempre a quella sequenza quando è fornita dal viaggio. Il pulsante bus riattiva il seguito; uno scroll manuale lo sospende, senza cancellare la posizione. Il seguito scorre quando cambia fermata o stato, non a ogni timestamp. I dati BusOne sono simulati: la UI dichiara posizione stimata, senza GPS sulla mappa.

Durante attesa e corsa, Viaggio mostra la stessa timeline completa e una barra inferiore per confermare salita/discesa. Le fasi a piedi mantengono il layout mappa/istruzioni, adattivo in orizzontale. La progressione delle fasi resta manuale.

## Arrivo confermato

Il componente ArrivalReceipt mostra la frase completa Arrivato alle HH:mm in evidenza e lo scarto effettivo sotto, mantenendo il colore (arancione ritardo, blu anticipo, verde puntualità). Mostra il teorico e conserva la precisione della misura senza equiparare precisione ignota a zero. Viene usato dalla lista Linee, dalle righe della timeline e dal riepilogo in Viaggio.

La lista Linee preferisce l'ultimo passaggio rilevato e aggiunge la prossima previsione, evitando che il riepilogo salti immediatamente all'orario futuro e nasconda l'arrivo. La corsa resta visibile fino a 10 minuti dopo l'arrivo confermato finale, entro la finestra di ricerca. Quando il bus è in sosta, la fermata di riferimento resta quella corrente.

L'adapter dell'endpoint BusOne attiva esplicitamente ArrivalPolicy.busOneObservedHistory. La documentazione del provider dichiara che gli eventi passati conservati sono osservati, mentre i passaggi precedenti privi di riscontri sono NO_DATA. Le misure possono conservare incertezza nonzero: il filtro uncertainty=0 della 0.4.3 era troppo restrittivo. Il decoder accetta quindi i passaggi BusOne assoluti, precedenti a now e ai timestamp originali del TripUpdate e del feed, preservando l'incertezza. Feed e TripUpdate devono essere recenti, identità coerenti, stato valido. Incertezza malformata/negativa, NO_DATA, fermate saltate, cancellazioni, departure, solo delay e dati obsoleti non generano arrivi. Il solo avanzamento dell'orologio o del timestamp di emissione, senza osservazione successiva della corsa, non basta. Non si usano posizioni simulate per generare un arrivo.

Questa interpretazione è specifica del contratto BusOne documentato: non è una regola generale GTFS-RT. Per altri provider il decoder mantiene il criterio prudente di incertezza zero esplicita. L'integrazione live end-to-end e il payload ricevuto dal dispositivo non sono stati verificati qui.

ArrivalHistory conserva i passaggi durante la sessione per le ultime 32 corse consultate, anche dalla lista Linee, con chiavi corsa/giorno/sequenza. Rimangono precisione, gestione delle correzioni e invalidazione della 0.4.3. Non è un archivio persistente.

## Collaudo residuo su iPhone

La sintassi Swift è verificata, ma l'ambiente non contiene SDK iOS o simulatore: nessuna build o verifica grafica è dichiarata. Aprire una corsa con nomi lunghi, ruotare nei due versi, provare Dynamic Type e VoiceOver. Controllare continuità del tracciato e raccordi. In Viaggio verificare bus prima della salita, mirino alla salita, scorrimento manuale e ripresa del seguito. Confrontare arrivi confermati, assenza di uncertainty, perdita rete e dati obsoleti. L'accesso live end-to-end al provider resta da collaudare.

Fonti consultate per i dati:
- https://proxy.busone.app/trentino/
- https://gtfs.org/documentation/realtime/reference/#message-stoptimeevent
