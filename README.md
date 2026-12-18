<p align="center">
  <img src="App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="100" alt="Icona di Trento Move">
</p>

<h1 align="center">Trento Move</h1>
<p align="center"><strong>Gli autobus di Trento, dalla prima fermata all’ultimo tratto a piedi.</strong></p>
<p align="center">
  <a href="https://github.com/GhostYT23/TrentoMove/releases/latest"><img alt="Ultima release" src="https://img.shields.io/github/v/release/GhostYT23/TrentoMove?color=116b59"></a>
  <a href="https://github.com/GhostYT23/TrentoMove/actions/workflows/ios.yml"><img alt="Test e avvio su simulatore" src="https://github.com/GhostYT23/TrentoMove/actions/workflows/ios.yml/badge.svg?branch=main"></a>
  <a href="Docs/GUIDA.md"><img alt="iPhone con iOS 17 o successivo" src="https://img.shields.io/badge/iOS-17%2B-116b59"></a>
  <a href="LICENSE"><img alt="Codice con licenza MIT" src="https://img.shields.io/badge/licenza-MIT-116b59"></a>
</p>

Trento Move è un’app indipendente per iPhone. Cerca un percorso tra due fermate, confronta le coincidenze e segui la corsa fermata per fermata. Puoi consultare gli orari anche senza rete. **Nessun account, email o chiave API da configurare.**

[Scarica la release](https://github.com/GhostYT23/TrentoMove/releases/latest) · [Guida e installazione](Docs/GUIDA.md) · [Segnala un problema](https://github.com/GhostYT23/TrentoMove/issues/new/choose) · [Novità](CHANGELOG.md)

> **Installazione su iPhone**<br>
> La distribuzione avviene tramite GitHub. L’IPA richiede una firma Apple prima dell’installazione. Se hai un Mac puoi eseguire il progetto con Xcode oppure provare il pacchetto per simulatore. [Istruzioni passo per passo](Docs/GUIDA.md#installazione).

## Il primo viaggio

1. In **Esplora** scegli una partenza e una destinazione, ad esempio Piazza Dante e Povo Polo Scientifico. Puoi anche scegliere un punto sulla mappa.
2. Scegli se partire adesso, programmare la partenza, arrivare entro un orario preciso o cercare le ultime corse. Tocca **Trova il percorso**.
3. Per controllare una partenza apri **Linee**, seleziona la linea e poi la corsa. Il dettaglio distingue l’orario programmato, la stima alla fermata e il ritardo attuale della corsa.

| Funzione | Cosa puoi fare |
| --- | --- |
| Percorsi | Confrontare fino a tre proposte con zero, uno o due cambi. Scegliere quanto camminare e il margine di coincidenza. |
| Orari offline | Consultare linee e fermate dal calendario incluso. L’app tenta di aggiornarlo all’avvio se oggi è fuori copertura. |
| Tempo reale | Consultare le previsioni BusOne e la posizione simulata quando i dati sono recenti e associabili. Puoi disattivare il servizio dalle impostazioni. |
| Salvati | Tenere a portata di mano preferiti e luoghi recenti sul dispositivo. |

Il calcolo dei percorsi usa gli orari programmati. Le stime possono cambiare e il punto sulla corsa è simulato. Per deviazioni e scioperi controlla gli [avvisi di Trentino Trasporti](https://www.trentinotrasporti.it/avvisi).

## Sviluppo

Apri `TrentoMove.xcodeproj` con Xcode 16 o successivo e scegli lo schema `TrentoMove` su un simulatore iPhone con iOS 17 o successivo. Xcode risolve ZIPFoundation tramite Swift Package Manager.

- [App](App) contiene l’interfaccia SwiftUI, MapKit e i servizi iOS.
- [TransitCore](TransitCore) gestisce GTFS, SQLite, routing, calendari e associazioni in tempo reale.
- [Guida per contribuire](CONTRIBUTING.md) include test, generazione del progetto e rilascio.
- [Benchmark](Docs/BENCHMARK_ROUTING.md) documenta misure riproducibili, risultati a freddo e limiti del confronto.
- [Verifiche](Docs/VERIFICA.md) distingue i controlli automatici dalle prove su iPhone.

## Dati e licenze

Codice originale e documentazione [MIT](LICENSE). Orari di [Trentino Trasporti S.p.A.](https://www.trentinotrasporti.it/it/opendata), filtrati e indicizzati per Trento, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Previsioni e posizioni simulate di [BusOne](https://busone.app) su dati di Trentino Trasporti, soggette alle [condizioni del servizio](https://proxy.busone.app/trentino/). Trento Move è un progetto indipendente, senza affiliazione con i fornitori.

[Privacy](Docs/PRIVACY.md) · [Sicurezza](SECURITY.md) · [Attribuzioni e dipendenze](THIRD_PARTY_NOTICES.md) · [Dati inclusi](Docs/feed-audit.json)
