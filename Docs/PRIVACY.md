# Dati e privacy

Trento Move funziona senza account. Il progetto non integra SDK pubblicitari, analytics o un servizio proprietario di raccolta dei viaggi. I servizi esterni ricevono le richieste necessarie alle funzioni che usi, incluso l’indirizzo IP di rete.

| Funzione | Dati e controlli |
| --- | --- |
| Preferiti e recenti | Nomi, coordinate e fermate sono salvati tramite SwiftData sul dispositivo. In **Salvati** puoi eliminare una voce scorrendo la riga. |
| Posizione | Puoi richiederla per trovare il punto di partenza. Puoi usare fermate manuali e revocare il permesso dalle impostazioni di iOS. L’app non registra tragitti GPS in background. |
| Apple MapKit | Le mappe, i suggerimenti per gli indirizzi e i percorsi a piedi comportano richieste ad Apple. I tratti pedonali verificati, con le coordinate, possono restare nella cache locale anche dopo la rimozione di un recente. [Privacy di Mappe](https://www.apple.com/legal/privacy/data/it/apple-maps/). |
| Orari programmati | L’archivio iniziale è incluso. Quando aggiorni gli orari o il calendario non copre la data corrente, l’app richiede l’archivio urbano a Trentino Trasporti. |
| BusOne | Sulle nuove installazioni le previsioni sono attive. Nelle viste che le usano vengono richiesti catalogo e dati di rete. L’associazione con la tua corsa avviene sul telefono. Le richieste includono nome, versione, contatto pubblico del progetto e categoria di utilizzo. Non includono la tua email, le tue coordinate, le fermate scelte o un ID utente. [Condizioni di BusOne](https://proxy.busone.app/trentino/). |
| Promemoria | Se lo chiedi, iOS programma una notifica locale di partenza. Puoi gestirne visibilità e permesso nelle impostazioni di sistema. |
| Segnalazioni | I collegamenti di supporto aprono GitHub. I dati della corsa e i log non sono allegati automaticamente. Le issue sono pubbliche. [Privacy di GitHub](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement). |

## Preferenze e rimozione

- In **Impostazioni → Aggiornamenti BusOne** puoi fermare le richieste e tornare agli orari programmati. Il catalogo pubblico può restare nella cache del dispositivo.
- Al primo avvio della versione 0.5.0 l’app riscrive il vecchio file delle preferenze valido senza il campo email, mantenendo la scelta di attivazione. Se il file è illeggibile, gli aggiornamenti restano spenti. La migrazione locale non può cancellare richieste inviate da versioni precedenti o copie di backup.
- Per eliminare i dati locali dell’app usa **Elimina app** su iOS. L’opzione che conserva documenti e dati li manterrebbe. Eventuali backup dipendono dalle impostazioni del dispositivo.

Per informazioni riservate segui le [istruzioni di sicurezza](../SECURITY.md).
