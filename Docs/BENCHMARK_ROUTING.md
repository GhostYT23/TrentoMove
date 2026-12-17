# TrentoMove · Prestazioni della ricerca

**Confronto locale prima del push** sul ramo `main`, revisione `5e5cbe9baf47fc6a7f95388c9abddf87747bc60e` di GhostYT23/TrentoMove. La proposta finale è la variante G. Tutti i tempi nelle tabelle sono in millisecondi, salvo indicazione diversa.

## Esito

Con gli indici già costruiti, la mediana del pianificatore locale migliora di oltre 100× in ciascuno dei sette scenari confrontabili. Sulle cinque partenze feriali e festive il vantaggio varia da 115× a 296×. Sono escluse l'interfaccia, le richieste reali ad Apple e l'importazione iniziale degli orari. Le misure a indici vuoti, del solo motore e con attesa esterna mostrano i limiti di questa conclusione.

## Pianificatore locale

Ogni chiamata a `VerifiedJourneyPlanner.plan` parte senza percorsi pedonali noti. Include selezione delle fermate, trasferimenti, verifiche simulate, ricalcoli e selezione delle proposte. La colonna P95 riguarda la versione con indici pronti. Il rapporto è la mediana originale divisa per quella nuova.

| Caso | Prima | Indici pronti | P95 | Guadagno | Indici vuoti | Guadagno a freddo | Passaggi / verifiche | Proposte |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Dante | 1 027,02 | 3,47 | 5,41 | 296,38× | 9,58 | 107,25× | 2 / 2 | 1 |
| NordSud | 908,14 | 7,65 | 11,02 | 118,64× | 12,31 | 73,78× | 2 / 2 | 1 |
| Esatte | 1 048,49 | 7,50 | 8,98 | 139,86× | 13,21 | 79,34× | 3 / 4 | 2 |
| Festivo | 1 818,42 | 15,75 | 18,53 | 115,44× | 20,54 | 88,53× | 7 / 15 | 3 |
| Diretto | 170,09 | 1,43 | 1,94 | 118,92× | 3,30 | 51,53× | 2 / 2 | 1 |
| Arrivo | 72 012,28 | 3,34 | 4,20 | 21 577,94× | 5,79 | 12 428,54× | 3 / 4 | 1 |
| Ultimo | 2 247,03 | 1,43 | 1,80 | 1 574,25× | 5,75 | 390,85× | 1 / 0 | 0 |

Con gli indici vuoti si misura il costo della loro ricostruzione per ogni chiamata, mantenendo il feed già letto in memoria. Per forzare l'invalidazione si riassegna l'array delle corse prima di avviare il cronometro. La versione originale ricostruiva i dati ad ogni ricerca. I valori P95 sono indicativi con 21 campioni. La prova Ultimo verifica l'assenza di soluzioni. Non rappresenta una corsa trovata.

## Solo motore

`TransitRouter.route` riceve gli stessi percorsi di accesso, uscita e cambio già predisposti. Sono inclusi la costruzione del router e il recupero dei dettagli delle corse selezionate. Gli esiti rappresentano l'intero insieme di itinerari restituiti prima della verifica a piedi.

| Caso | Prima | Dopo | Min–max dopo | P95 dopo | Guadagno | Itinerari |
|---|---:|---:|---:|---:|---:|---:|
| Dante | 502,14 | 1,84 | 1,68–3,32 | 2,70 | 272,81× | 1 |
| NordSud | 396,15 | 4,28 | 3,12–7,34 | 6,80 | 92,62× | 3 |
| Esatte | 321,46 | 3,29 | 2,69–4,89 | 4,58 | 97,74× | 4 |
| Festivo | 246,37 | 2,64 | 2,24–4,93 | 3,01 | 93,45× | 6 |
| Diretto | 67,34 | 0,60 | 0,50–1,32 | 1,04 | 113,09× | 1 |
| Arrivo | 23 547,83 | 1,47 | 1,19–4,30 | 2,82 | 16 020,59× | 2 |
| Ultimo | 2 128,23 | 1,59 | 1,48–2,02 | 2,00 | 1 338,66× | 0 |

**Stress** usa la stessa destinazione di Arrivo e permette due cambi. Il processo originale ha superato il limite di 180 s, che comprende l'avvio e la lettura del feed. Non è possibile attribuire tutti i 180 s alla funzione, né calcolare un rapporto esatto. Su nove ripetizioni la versione finale ha impiegato 11,45 ms per il motore e 40,43 ms per il pianificatore. L'originale non ha prodotto un risultato da confrontare in questa prova.

## Tempi prima e dopo ciascun intervento

Ogni colonna usa il risultato a sinistra come riferimento. Originale e A–G riportano la replica di controllo in sequenza. Le righe Arrivo e Ultimo usano la prima serie per l'originale. Le tabelle precedenti usano la serie finale più lunga. Tutti i tempi originari presi durante lo sviluppo sono conservati nel CSV.

### Pianificatore · controllo

| Caso | Originale | A | B | C | D | E | F | G |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Dante | 1 027,02 | 93,05 | 15,89 | 5,00 | 4,64 | 3,43 | 3,17 | 3,27 |
| NordSud | 908,14 | 74,96 | 12,57 | 7,68 | 7,84 | 6,53 | 7,02 | 5,67 |
| Esatte | 1 048,49 | 109,58 | 14,52 | 9,48 | 10,65 | 8,64 | 9,13 | 7,02 |
| Festivo | 1 818,42 | 155,05 | 32,91 | 21,66 | 19,50 | 17,08 | 15,15 | 16,70 |
| Diretto | 170,09 | 43,69 | 2,64 | 1,97 | 1,96 | 1,75 | 1,69 | 1,35 |
| Arrivo | 72 012,28 | 57,52 | 6,06 | 4,02 | 3,62 | 4,08 | 3,05 | 4,16 |
| Ultimo | 2 247,03 | 39,51 | 3,30 | 1,61 | 1,45 | 1,59 | 1,34 | 1,50 |

### Motore · controllo

| Caso | Originale | A | B | C | D | E | F | G |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Dante | 502,14 | 31,97 | 8,26 | 2,50 | 2,34 | 1,80 | 2,07 | 1,91 |
| NordSud | 396,15 | 25,30 | 6,10 | 3,53 | 3,90 | 4,40 | 3,34 | 4,31 |
| Esatte | 321,46 | 22,44 | 5,14 | 2,67 | 3,24 | 3,71 | 2,77 | 3,03 |
| Festivo | 246,37 | 17,69 | 5,28 | 2,49 | 2,94 | 2,42 | 2,50 | 2,71 |
| Diretto | 67,34 | 7,35 | 1,50 | 0,56 | 0,68 | 0,65 | 0,71 | 0,57 |
| Arrivo | 23 547,83 | 8,55 | 1,99 | 1,10 | 1,23 | 1,43 | 1,26 | 1,30 |
| Ultimo | 2 128,23 | 11,49 | 3,72 | 1,47 | 1,72 | 1,65 | 1,63 | 1,58 |

- **A**. I percorsi parziali conservano riferimenti alle corse. Il motore ricostruisce fermate e geometrie per le soluzioni sopravvissute, mantiene i compromessi tra orario, cambi e cammino ed evita i trasferimenti dopo l'ultimo mezzo.
- **B**. Indici numerici delle fermate, degli orari e delle regole. La ricerca di collegamenti entro 220 m confronta solo le coppie compatibili per latitudine e verifica la distanza esatta. Restano i collegamenti espliciti del GTFS anche oltre il raggio.
- **C**. Il motore scarta un cambio solo quando una soluzione completa con meno cambi è già almeno altrettanto buona per orario e cammino. A bordo dello stesso autobus, in modalità partenza, basta mantenere il minor cammino. Per gli arrivi si conserva anche l'ora di partenza.
- **D**. Riuso delle corse di una data fissa tra passaggi e aggiornamento dei pesi dei percorsi a piedi per singola ricerca. Adesso ricalcola la finestra temporale. Il ritaglio della geometria evita distanze e liste intermedie ridondanti.
- **E**. Priorità ai cambi alla stessa fermata in caso di parità e gestione diretta della migliore salita in modalità partenza.
- **F**. Chiavi delle coordinate senza conversione in testo, distanze calcolate una volta prima di ordinare le fermate, meno strutture intermedie per i trasferimenti.
- **G**. Riutilizzo dell'indice numerico di una fermata nella costruzione dell'orario solo se una corsa con la stessa geometria ha lo stesso identificativo alla medesima posizione. Si leggono sempre gli orari e i permessi della singola corsa.

Alcuni passaggi peggiorano singoli casi. Per esempio D riduce il tempo dei ricalcoli festivi, ma nel controllo il motore NordSud passa da 3,53 a 3,90 ms. Il miglioramento di G riguarda soprattutto la preparazione. Nella replica a 21 campioni con indici vuoti la mediana Dante passa da 8,67 a 7,15 ms e Diretto da 5,96 a 3,50 ms rispetto a F. La variabilità del server condiviso rende poco significativi gli scarti piccoli. Non è dimostrato un massimo assoluto per ogni viaggio possibile.

## Attesa del servizio pedonale

Prova separata con 50 ms di sospensione simulata per ogni verifica sequenziale. Nessuna chiamata a MapKit. Una ripetizione iniziale esclusa e tre campioni misurati. I tempi reali dipendono dal dispositivo e dalla rete.

| Caso | Verifiche | Prima | Dopo | Guadagno | Attesa minima simulata | Limite teorico con queste verifiche |
|---|---:|---:|---:|---:|---:|---:|
| Dante | 2 | 1 195,47 | 105,95 | 11,28× | 100 | 11,95× |
| Festivo | 15 | 2 741,16 | 773,71 | 3,54× | 750 | 3,65× |

Il limite vale solo nello scenario simulato, mantenendo le stesse verifiche in sequenza e ipotizzando un costo locale nullo. Senza misure su iPhone non si può estendere la velocità locale al tempo percepito. La cache delle verifiche rimane separata dai dati statici. Un errore di rete non invalida permanentemente un trasferimento.

### Pianificatore · misure durante lo sviluppo

| Caso | Originale | A | B | C | D | E | F | G |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Dante | 1 027,39 | 153,81 | 15,65 | 5,09 | 4,13 | 3,29 | 3,08 | 3,22 |
| NordSud | 902,01 | 108,05 | 12,57 | 7,56 | 7,00 | 5,98 | 6,09 | 7,50 |
| Esatte | 1 103,16 | 126,02 | 15,10 | 11,68 | 9,26 | 6,34 | 6,48 | 7,07 |
| Festivo | 1 974,84 | 220,82 | 33,25 | 25,59 | 16,37 | 15,78 | 13,13 | 14,63 |
| Diretto | 210,62 | 95,41 | 2,67 | 1,72 | 1,56 | 1,59 | 1,37 | 1,32 |
| Arrivo | 72 012,28 | 84,16 | 5,76 | 3,87 | 3,12 | 3,53 | 3,37 | 3,52 |
| Ultimo | 2 247,03 | 71,69 | 3,21 | 1,69 | 1,35 | 1,42 | 1,43 | 1,32 |

### Motore · misure durante lo sviluppo

| Caso | Originale | A | B | C | D | E | F | G |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Dante | 532,66 | 49,34 | 8,37 | 1,95 | 2,40 | 1,82 | 2,28 | 1,92 |
| NordSud | 387,12 | 36,09 | 6,17 | 3,48 | 3,95 | 3,09 | 3,14 | 3,33 |
| Esatte | 357,47 | 20,53 | 4,67 | 2,73 | 2,95 | 2,52 | 3,08 | 2,94 |
| Festivo | 247,26 | 21,55 | 4,52 | 2,82 | 2,83 | 2,36 | 2,24 | 2,34 |
| Diretto | 90,29 | 7,12 | 1,03 | 0,89 | 0,75 | 0,72 | 0,77 | 0,52 |
| Arrivo | 23 547,83 | 8,20 | 2,02 | 1,22 | 1,18 | 1,16 | 1,36 | 1,55 |
| Ultimo | 2 128,23 | 11,34 | 2,85 | 1,47 | 1,49 | 1,65 | 1,84 | 1,74 |

## Metodo e riproducibilità

- Swift 6.1.2, x86_64 Linux Debian 13, AMD EPYC 9V74, quota di due CPU e 8 GiB. SwiftPM Release e driver compilato con `-O`, orologio monotono `DispatchTime`. Hashing Swift deterministico. La macchina è condivisa. Alcune prove iniziali, soprattutto le più lunghe, si sono sovrapposte ad altre esecuzioni. Le repliche di controllo sono in sequenza.
- Orari Trentino Trasporti, CC BY 4.0, da `App/Resources/urban-seed.zip`, versione 20260930190904.696, SHA-256 `e949513b7eb42ddf4af4294cfa420a3ec5a110853c42fbe408a516bc24ebff9b`. Il feed filtrato contiene 25 linee, 615 fermate, 2 862 corse e 70 178 passaggi. L'importazione avviene prima del cronometro.
- Una chiamata iniziale esclusa per ogni combinazione di caso e metodo. Tre ripetizioni per ciascuna fase di sviluppo, cinque per la replica di controllo, 21 per il confronto finale a indici pronti e vuoti. Per Arrivo e Ultimo la base è la serie iniziale a tre ripetizioni, senza includere la prova esplorativa di Ultimo. Mediane dei tempi, P95 con rango arrotondato per eccesso. Nessun altro valore rimosso.
- La simulazione pedonale è intenzionalmente ripetibile. Il pianificatore parte da un limite inferiore basato sulla distanza geografica e riceve poi una distanza pari a 1,22 volte quella geografica a 1,3 m/s, arrotondando i secondi per eccesso. Non rappresenta la viabilità reale. Le coordinate dei luoghi sono quelle delle fermate di riferimento. Solo Esatte e Ultimo impongono la palina. Nessuna risposta completa viene riutilizzata.
- Le date sono nel fuso Europe/Rome. Margini di salita e cambio rispettivamente di 60 e 120 s. Cammino massimo di 900 s e finestra di 24 ore. Data 27 ottobre 2026 salvo Festivo.

| Caso | Origine → destinazione | Ora | Cambi massimi |
|---|---|---|---:|
| Dante | Piazza Dante Stazione FS 247 → Povo Polo Scientifico Est 2683 | partenza 08:00 | 2 |
| NordSud | Gardolo Piazza 54 → Mattarello Piazza Perini 119 | partenza 07:30 | 2 |
| Esatte | Ravina Piazza 197 → Villazzano Piazza Nicolini 484 | partenza 17:00 | 2 |
| Festivo | Gerola Ospedale S. Chiara 344 → Gardolo Piazza 54 | partenza 12:30 del 1 novembre 2026 | 2 |
| Diretto | Dante → Povo | partenza 08:00 | 0 |
| Arrivo | Dante → Povo | arrivo entro le 09:00 | 0 |
| Ultimo | Gardolo → Mattarello | ultime corse entro le 23:59:59 | 1 |
| Stress | Dante → Povo | arrivo entro le 09:00 | 2 |

### Controlli di correttezza

- Su tutti i sette casi confrontabili coincidono gli identificativi di controllo dei risultati serializzati, il numero di proposte, le verifiche pedonali e i passaggi. L'impronta FNV-1a a 64 bit del JSON con chiavi ordinate serve a rilevare differenze, senza valore di prova formale.
- Confronto diretto dell'intero array di itinerari, comprese tratte e geometrie, su 2 000 reti sintetiche con seme fisso nelle quattro modalità e da zero a due cambi. Nella variante D cinque parità davano cambi diversi a parità di costo. E ha ripristinato la precedenza al cambio nella stessa fermata. In G tutte le 2 000 ricerche coincidono, di cui 1 562 con risultati.
- Altre 42 ricerche tra fermate esatte sul GTFS reale coincidono integralmente, 18 con risultati. Includono estremi della validità, date di cambio dell'ora e festività. I casi `now` usano l'istante fissato nel motore. Non simulano lo scorrere dell'orologio durante la verifica in rete.
- Prima della modifica 80 test Release superati. Dopo la modifica 88 test superati sia in Debug sia in Release, con GTFS incluso. Gli otto nuovi test coprono copie e aggiornamenti del feed, serializzazione, regole direzionali, fallimenti temporanei, parità, alternative con cambi, concorrenza, varianti di corsa e minimi di cambio.
- Gli indici numerici e il grafo dei trasferimenti occupano memoria per la durata del feed, senza salvataggio nel database. Nessuna misura di memoria su iPhone. Su Linux non sono stati compilati l'app SwiftUI o MapKit e non sono state eseguite prove di rete o di interfaccia su iOS.

### Esecuzione dalla radice della repo

Servono Swift, SQLite con gli header di sviluppo, Bash e unzip. Per il confronto con l'originale serve anche il commit di riferimento nella cronologia Git. Il comando con `SOURCE` usa lo snapshot locale della revisione iniziale estratto da Git. Lo script usa la stessa copia del driver in entrambi i casi.

```bash
RUNS=21 Scripts/Routing/run.sh > finale.csv
KINDS=cold,known RUNS=21 Scripts/Routing/run.sh > indici.csv
CASES=Stress RUNS=9 Scripts/Routing/run.sh > stress.csv
CASES=Dante,Festivo KINDS=plan DELAY_MS=50 Scripts/Routing/run.sh > attesa.csv
Scripts/Routing/run.sh compare
Scripts/Routing/run.sh real
original="$(mktemp -d)"
git archive 5e5cbe9baf47fc6a7f95388c9abddf87747bc60e TransitCore App/Resources/urban-seed.zip | tar -xf - -C "$original"
SOURCE="$original" RUNS=5 CASES=Dante,NordSud,Esatte,Festivo,Diretto Scripts/Routing/run.sh > prima.csv
```

Per riprodurre le prove sui vecchi orari di arrivo usare `CASES=Arrivo,Ultimo` e `RUNS=3` con lo stesso `SOURCE`. Possono richiedere diversi minuti. Il caso Stress è separato a causa del timeout osservato sull'originale.

Il file [benchmark-routing.csv](benchmark-routing.csv) contiene 3 663 misure valide oltre alle chiamate di riscaldamento e una riga di timeout. Riporta i campioni in ms separati da `|`, il riscaldamento e le impronte. Le serie senza prefisso indicano lo sviluppo, `control/` la replica sequenziale, `replay/` le prove supplementari, `lag` la latenza simulata e `x` le misure aggiuntive. `known` usa accesso e uscita già verificati. `metrics_or_error` riporta per ogni itinerario partenza e arrivo Unix, cambi e secondi a piedi, oppure l'errore restituito.
