# AvvioPCPro_setup

Installer che crea la chiavetta **AvvioPC Pro** per i negozi che aderiscono al progetto.

Si scarica dalla pagina [Releases](https://github.com/AvvioPCPro/AvvioPCPro_setup/releases) e si lancia su un PC collegato a Internet. Va bene un PC dell'esposizione: i PC aziendali spesso bloccano le porte USB o l'installer.

## Cosa fa

1. Elenca i dischi USB collegati e fa scegliere la chiavetta.
2. Chiede il codice di abbinamento del negozio: nella web app, impostazioni operatore, "Collega demone di stampa o chiavetta". Il codice vale 10 minuti e una sola volta. La chiavetta riceve poi solo i PC registrati dal proprio negozio.
3. Scarica l'ultima versione del pacchetto `AvvioPC.ppkg` e gli strumenti della chiavetta.
4. Formatta la chiavetta (NTFS, etichetta `AVVIOPC`). Se la chiavetta è già una chiavetta AvvioPC, si può aggiornare senza formattarla.
5. Copia il pacchetto e controlla che la copia sia identica a quella scaricata, poi aggiunge `Avvia_Installazione_Manuale.bat` e gli strumenti di servizio (ripristino, installazione manuale dei programmi, copia dei dati, raccolta dei log). Scrive l'abbinamento in `AvvioPC_Negozio.ini`.
6. Espelle la chiavetta.

Il download avviene prima della formattazione: se la connessione cade, la chiavetta resta com'era.

## Password dell'account Microsoft

La password dell'account Microsoft del cliente resta salvata 30 giorni, poi viene cancellata. Se il PC torna in negozio dopo i 30 giorni, compare una schermata rossa: si scrive la password che il cliente ha sul foglio di riepilogo, oppure si prosegue con il solo account locale.

## Per chi sviluppa

- `setup/AvvioPC_Pro_USB_Maker.iss`: script Inno Setup 6.
- `setup/scripts/`: script PowerShell usati dall'installer (elenco dischi, formattazione, strumenti ed espulsione).
- `setup/assets/wizard.bmp`: immagine della procedura guidata, recuperata dalla release 1.1.0.
- Ogni push viene compilato da GitHub Actions (artifact `AvvioPC_Pro_USB_Maker`). Un tag `v*` (per esempio `v2.0.0`) crea la release pubblica.
- I file scaricati stanno sul bucket R2 pubblico, nella cartella del pacchetto: `AvvioPC.ppkg` (caricato da `AvvioPC_MasterPipeline`) e `AvvioPC_Tools_Chiavetta.zip` (caricato da `AvvioPC_Pubblica_Strumenti_Chiavetta`). Senza lo zip la chiavetta funziona lo stesso, ma senza strumenti di servizio.
- L'indirizzo R2 non è nei sorgenti: la compilazione lo legge dalla variabile `AVVIOPC_R2BASE` (secret del repository). Non scriverlo mai in un file.
