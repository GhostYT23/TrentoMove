# Contribuire a Trento Move

Leggi le [regole della comunità](CODE_OF_CONDUCT.md) e consulta i [canali di assistenza](.github/SUPPORT.md).

Per segnalare un problema [cerca fra le issue](https://github.com/GhostYT23/TrentoMove/issues) oppure [scegli un modulo](https://github.com/GhostYT23/TrentoMove/issues/new/choose). Usa una fermata pubblica come esempio e rimuovi i dati personali. Per errori di servizio consulta il gestore. Per le vulnerabilità leggi [SECURITY.md](SECURITY.md).

## Ambiente e controlli

Per l’app servono macOS, Xcode 16 o successivo, Python 3 e un simulatore iPhone iOS 17 o successivo. Apri `TrentoMove.xcodeproj` con lo schema `TrentoMove`. Per aggiornare i riferimenti ai file in `App/` modifica il generatore se necessario, poi esegui dalla radice del progetto

```sh
python3 Scripts/make_project.py
bash Scripts/verify.sh
```

Per il solo motore sono sufficienti Swift 5.9 o successivo, SQLite con intestazioni di sviluppo e unzip. Su Linux installa anche pkg-config. Per includere gli scenari reali nella suite esegui

```sh
fixture="$(mktemp -d)"
unzip -q App/Resources/urban-seed.zip -d "$fixture"
TRENTO_GTFS_DIR="$fixture" swift test --package-path TransitCore -j 2
TRENTO_GTFS_DIR="$fixture" swift test --package-path TransitCore -c release -j 2
```

Per modifiche al routing confronta il comportamento con `bash Scripts/Routing/run.sh real` su un clone con cronologia completa. Per i tempi segui il [protocollo del benchmark](Docs/BENCHMARK_ROUTING.md). Quando aggiungi test BusOne usa esempi sintetici con orari deterministici. Non includere payload di produzione o dati di utenti.

## Pull request

Mantieni una modifica per problema, descrivi come riprodurlo e indica cosa hai verificato. Per modifiche all’interfaccia controlla anche testo grande, modalità scura, Riduci movimento e funzionamento senza rete. Includi una regressione automatica quando possibile. La CI verifica il progetto generato, testa TransitCore e controlla l’importazione iniziale su simulatore.

## Pubblicare una versione

1. Aggiorna versione e build in `Scripts/make_project.py`, rigenera il progetto, aggiorna [CHANGELOG.md](CHANGELOG.md) e controlla validità e licenza dell’archivio incluso.
2. Attendi **Verify iOS and routing** sul commit scelto. **Package iOS** si può provare manualmente da Actions. Un tag nel formato `vX.Y.Z` avvia la stessa procedura con verifica della versione e prepara una bozza di release con i pacchetti e le impronte SHA-256.
3. Controlla che l’esecuzione punti al commit del tag. Scarica l’artefatto **TrentoMove**, verifica `shasum -a 256 -c SHA256SUMS.txt` e controlla i contenuti dei due archivi. Completa le note della bozza su GitHub e pubblicala dopo le verifiche. Specifica che l’IPA richiede una firma.
4. Su un dispositivo di prova controlla avvio, migrazione, permessi, orari offline e una corsa attiva. La distribuzione con TestFlight o App Store richiede un account sviluppatore abilitato, firma e una verifica separata dei requisiti Apple e delle condizioni dei fornitori.

## Fork e dati esterni

Prima di distribuire un fork modifica il contatto pubblico in `BusOneEndpoint`, aggiorna i link in `AppInfo`, verifica le attribuzioni e dichiara la categoria di utilizzo corretta. Per impieghi commerciali ottieni preventivamente il consenso scritto di BusOne. Vedi [fonti e licenze](THIRD_PARTY_NOTICES.md).
