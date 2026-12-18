# Guida a Trento Move

## Installazione

Serve un iPhone con iOS 17 o successivo oppure un Mac con Xcode e un simulatore iPhone. [Apri l’ultima release](https://github.com/GhostYT23/TrentoMove/releases/latest) e scegli il pacchetto adatto.

| File | Destinazione |
| --- | --- |
| `Source code (zip)` | Sorgenti da aprire in Xcode per installare l’app con il proprio team. |
| `TrentoMove-…-unsigned.ipa` | Build per iPhone da firmare con certificato e profilo compatibili. Il download da Safari da solo non installa l’app. |
| `TrentoMove-…-simulator.zip` | App già compilata per il simulatore di Xcode. |
| `SHA256SUMS.txt` | Impronte dei due pacchetti compilati. |

### Su iPhone con Xcode

1. Su Mac installa una versione di Xcode compatibile con il tuo iPhone, almeno la 16. Estrai i sorgenti della release e apri `TrentoMove.xcodeproj`. Attendi la risoluzione di ZIPFoundation.
2. Aggiungi il tuo Apple Account in **Xcode → Settings → Accounts**. Nel target **TrentoMove → Signing & Capabilities** seleziona **Automatically manage signing** e il tuo team. Per prove personali puoi usare un Personal Team. Se l’identificativo è già occupato, scegline uno univoco. Mantienilo negli aggiornamenti per ritrovare i dati locali.
3. Collega l’iPhone, autorizza il Mac e seleziona il telefono come destinazione. Se richiesto da iOS, attiva **Modalità sviluppatore** in **Privacy e sicurezza** e segui le istruzioni Apple.
4. Seleziona lo schema **TrentoMove** e premi **⌘R**. Con un profilo temporaneo potresti dover ripetere la firma alla scadenza. La release GitHub non fornisce un profilo di distribuzione App Store o TestFlight.

### Sul simulatore

Apri Simulator da Xcode e avvia un iPhone con iOS 17 o successivo. Estrai lo ZIP per simulatore e trascina `TrentoMove.app` sul telefono simulato. In alternativa, dalla cartella estratta esegui questi comandi.

```sh
xcrun simctl install booted TrentoMove.app
xcrun simctl launch booted it.giacomodaltoso.TrentoMove
```

Per verificare l’integrità dei due pacchetti prima di estrarli, mettili con `SHA256SUMS.txt` nella stessa cartella ed esegui `shasum -a 256 -c SHA256SUMS.txt`. Se un file fallisce il controllo, scaricalo di nuovo dalla release.

## Primo avvio

Gli orari urbani sono inclusi. Attendi l’importazione iniziale, poi prova **Linee** o inserisci due fermate in **Esplora**. La posizione è facoltativa. Puoi scegliere le fermate manualmente anche se hai negato l’accesso. L’app conserva le preferenze di camminata, cambi e margine.

Le previsioni sono attive su una nuova installazione. L’app aggiorna i dati quando consulti le partenze e le corse. Al primo utilizzo scarica il catalogo BusOne, circa 12 MB nella verifica della versione 0.5.0. Puoi disabilitare il servizio in **Esplora → Impostazioni → Aggiornamenti BusOne**. Se l’avevi disattivato, la scelta resta valida dopo l’aggiornamento.

## Domande frequenti

### Perché leggo due ritardi diversi?

Il ritardo della corsa indica lo scarto comunicato per il mezzo. Il passaggio stimato riguarda una singola fermata. Un bus che parte con due minuti di ritardo può recuperare tempo oppure perderne lungo il percorso. Una previsione scaduta da sola non prova un arrivo. Il punto sulla linea è una stima del movimento.

### Mancano il punto o le previsioni

Controlla la connessione e prova **Aggiorna ora** nella schermata BusOne. Se manca un’associazione sicura o i dati sono vecchi, l’app lascia visibile l’orario programmato. Consulta anche gli [avvisi ufficiali](https://www.trentinotrasporti.it/avvisi).

### Non trovo un percorso

Verifica giorno e direzione della fermata. **Ultime corse** cerca un arrivo entro le 23:59 del giorno scelto. Prova un margine diverso o aumenta il limite a piedi. In assenza di rete prova due fermate esatte. La ricerca di indirizzi e i nuovi tratti pedonali richiedono Apple MapKit.

### Quando aggiornare gli orari?

In **Impostazioni** controlla le date di validità e usa **Aggiorna gli orari** per scaricare eventuali modifiche durante la stagione. Se il calendario locale non copre oggi, all’avvio l’app tenta un aggiornamento. Un errore di rete lascia disponibile l’ultima copia salvata per le date coperte.

### Come segnalo un errore?

In **Impostazioni** seleziona **Segnala un problema o proponi un’idea** oppure [apri i moduli su GitHub](https://github.com/GhostYT23/TrentoMove/issues/new/choose). Per inviare serve un account GitHub. Indica versione, linea, giorno, orario e palina se pertinenti. Le segnalazioni sono pubbliche. Rimuovi dati personali, posizione e notifiche dalle immagini. Per vulnerabilità segui la [procedura di sicurezza](../SECURITY.md).
