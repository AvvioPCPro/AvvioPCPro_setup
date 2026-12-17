# Installer originale 1.1.0 (settembre 2026)

Analizzato a dicembre 2026 dall'eseguibile della release 1.1.0 (i sorgenti erano andati persi).

- Tipo: Inno Setup 6.7, lingua italiana, nessun file da installare: tutto il lavoro era nella sezione [Code].
- Immagine personalizzata: solo l'immagine della procedura guidata (572x1024), ora `setup/assets/wizard.bmp`. Icona e immagine piccola erano quelle standard di Inno Setup.
- Pagine: benvenuto con la descrizione della versione Pro, scelta della chiavetta tra le unità rimovibili (GetDriveType), poi download.
- Download: uno script PowerShell con finestra WPF ("Download del pacchetto in corso...", velocità e tempo stimato, ESC per annullare) scaricava `AvvioPC.ppkg` da R2 (`SecureDeploy_v2_Vault98231/AvvioPC.ppkg`) con parametro anti-cache.
- Sulla chiavetta: `AvvioPC.ppkg` e (dalla 1.1.0) `Avvia_Installazione_Manuale.bat`. Non formattava e non copiava gli strumenti di servizio.
- 1.0.0 e 1.1.0 differiscono solo per il .bat di installazione manuale.
