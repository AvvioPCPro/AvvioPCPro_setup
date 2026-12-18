; AvvioPC Pro - installer della chiavetta USB per i negozi
; Ricostruito a dicembre 2026 a partire dalla release 1.1.0 (sorgenti originali persi).
;
; Cosa fa, su un PC dell'esposizione collegato a Internet:
;   1. elenca i dischi USB e fa scegliere la chiavetta;
;   2. scarica da R2 l'ultimo AvvioPC.ppkg e gli strumenti della chiavetta;
;   3. formatta la chiavetta (MBR, NTFS, etichetta AVVIOPC), oppure aggiorna una chiavetta
;      AVVIOPC esistente senza formattarla;
;   4. copia il pacchetto (con verifica SHA-256), il .bat di installazione manuale e gli
;      strumenti, poi espelle la chiavetta;
;   5. abbina la chiavetta al negozio: il codice di 6 cifre della web app diventa
;      AvvioPC_Negozio.ini (ID negozio + chiave della chiavetta) nella radice della chiavetta.
;      Con quella chiave la chiavetta riceve solo i PC registrati dal proprio negozio.
; Il risultato e' la stessa chiavetta di Script\AvvioPC_USB_maker.ps1.
;
; Compilazione: GitHub Actions (.github/workflows/build.yml) oppure ISCC.exe di Inno Setup 6.

#define AppVer "2.0.0"
; L'indirizzo del pacchetto non va mai scritto qui: il repository e' pubblico.
; Arriva dalla variabile d'ambiente AVVIOPC_R2BASE (su GitHub: secret con lo stesso nome).
#define R2Base GetEnv("AVVIOPC_R2BASE")
#if R2Base == ""
  #error Manca la variabile d'ambiente AVVIOPC_R2BASE (indirizzo R2 del pacchetto)
#endif

[Setup]
AppId={{98231ABC-5B12-4EF8-9A34-AVVIOPCPRO01}
AppName=AvvioPC Pro
AppVersion={#AppVer}
AppVerName=AvvioPC Pro - Chiavetta USB {#AppVer}
AppPublisher=AvvioPC Pro
AppPublisherURL=https://github.com/AvvioPCPro/AvvioPCPro
AppSupportURL=https://github.com/AvvioPCPro/AvvioPCPro
VersionInfoVersion={#AppVer}
VersionInfoDescription=AvvioPC Pro - creazione della chiavetta USB
CreateAppDir=no
DisableProgramGroupPage=yes
DisableWelcomePage=no
DisableReadyPage=no
Uninstallable=no
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
WizardImageFile=assets\wizard.bmp
OutputDir=..\output
OutputBaseFilename=AvvioPC_Pro_USB_Maker
Compression=lzma2
SolidCompression=yes
SetupLogging=yes

[Languages]
Name: "italian"; MessagesFile: "compiler:Languages\Italian.isl"

[Messages]
SetupAppTitle=AvvioPC Pro
SetupWindowTitle=AvvioPC Pro - Chiavetta USB
WelcomeLabel1=AvvioPC Pro%nChiavetta USB
WelcomeLabel2=Questo programma prepara una chiavetta USB con l'ultima versione del pacchetto AvvioPC Pro e con gli strumenti di servizio (ripristino, installazione manuale dei programmi, copia dei dati, raccolta dei log).%n%nCaratteristiche della versione Pro:%n- web app dedicata con lettore di barcode e OCR%n- stampa automatica del report di lavorazione%n- avvio automatico da PC spento o dalla schermata iniziale di Windows%n- aggiornamento automatico quando esce un nuovo pacchetto%n%nCollega la chiavetta, controlla di essere connesso al Wi-Fi del negozio e premi Avanti.
ReadyLabel1=Pronto per creare la chiavetta.
ReadyLabel2a=Premi "Crea la chiavetta" per scaricare il pacchetto e preparare la chiavetta, oppure "Indietro" per cambiare scelta.
ButtonInstall=&Crea la chiavetta
FinishedHeadingLabel=Chiavetta AvvioPC Pro pronta
FinishedLabelNoIcons=La chiavetta e' pronta ed e' stata espulsa: puoi toglierla.%n%nPer usarla: collega l'alimentatore, inserisci la chiavetta e accendi il PC nuovo.
ExitSetupMessage=La chiavetta non e' ancora pronta.%n%nVuoi uscire?

[Files]
Source: "scripts\usb_pair.ps1"; Flags: dontcopy
Source: "scripts\usb_list.ps1"; Flags: dontcopy
Source: "scripts\usb_format.ps1"; Flags: dontcopy
Source: "scripts\usb_finish.ps1"; Flags: dontcopy

[Code]
const
  PpkgUrl = '{#R2Base}/AvvioPC.ppkg';
  ToolsUrl = '{#R2Base}/AvvioPC_Tools_Chiavetta.zip';
  { Indirizzo pubblico del backend (lo stesso della web app): non e' un segreto }
  BackendUrl = 'https://script.google.com/macros/s/AKfycbwRw29rfoRjM5-_4F-G6YviGQtjFgM18xQ4doFVD23I_DICuzp4OeJLbTBMb2V-t98/exec';
  StoreIniName = 'AvvioPC_Negozio.ini';
  ChunkSize = 4194304;          { 4 MB per blocco di copia }
  BigDiskBytes = 130000000000;  { oltre ~128 GB probabilmente non e' una chiavetta }
  MaxStickBytes = 270000000000; { oltre ~256 GB: disco esterno, mai selezionabile }

type
  TUsbDisk = record
    Number: Integer;
    Size: Int64;
    Name: String;
    Letters: String;
    Labels: String;
    AvvioLetter: String;
    Blocked: Boolean;
  end;

var
  DiskPage: TInputOptionWizardPage;
  UpdateOnlyBox: TNewCheckBox;
  RefreshButton: TNewButton;
  DownloadPage: TDownloadWizardPage;
  ProgressPage: TOutputProgressWizardPage;
  WaitPage: TOutputMarqueeProgressWizardPage;
  Disks: array of TUsbDisk;
  ToolsCount: Integer;
  Refreshing: Boolean;
  DlName: String;
  DlStartTick, DlLastTick: DWORD;
  DlLastBytes: Int64;
  DlSpeed: Extended;  { byte al secondo, media mobile }
  Ejected: Boolean;
  PairPage: TInputQueryWizardPage;
  PairedStore, PairedKey: String;   { dal codice di abbinamento; vuoti finche' non si abbina }
  KeepStoreIni: Boolean;            { aggiornamento: tiene l'abbinamento gia' sulla chiavetta }

{ ---------------------------------------------------------------- utilita' }

function PowerShellExe: String;
begin
  Result := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
end;

function RunPS(const Script, Args: String): Boolean;
var
  RC: Integer;
begin
  ExtractTemporaryFile(Script);
  Result := Exec(PowerShellExe,
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ExpandConstant('{tmp}\') + Script + '" ' + Args,
    '', SW_HIDE, ewWaitUntilTerminated, RC) and (RC = 0);
end;

function NextField(var S: String): String;
var
  P: Integer;
begin
  P := Pos('|', S);
  if P = 0 then begin
    Result := S;
    S := '';
  end else begin
    Result := Copy(S, 1, P - 1);
    Delete(S, 1, P);
  end;
end;

function SizeText(Bytes: Int64): String;
var
  Tenths: Int64;
begin
  Tenths := Bytes div 100000000;
  Result := IntToStr(Tenths div 10) + ',' + IntToStr(Tenths mod 10) + ' GB';
end;

function MBText(Bytes: Int64): String;
begin
  Result := IntToStr(Bytes div 1048576) + ' MB';
end;

function SelectedDisk: Integer;
begin
  Result := DiskPage.SelectedValueIndex;
end;

function DiskDescription(I: Integer): String;
begin
  Result := Disks[I].Name + ' - ' + SizeText(Disks[I].Size);
  if Disks[I].Letters <> '' then Result := Result + ' - ' + Disks[I].Letters;
  if Disks[I].Labels <> '' then Result := Result + ' (' + Disks[I].Labels + ')';
  if Disks[I].Blocked then Result := Result + ' - disco esterno, escluso';
end;

function GetFileSize64(const FileName: String): Int64;
var
  F: TFileStream;
begin
  F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    Result := F.Size;
  finally
    F.Free;
  end;
end;

{ -------------------------------------------------------- scelta del disco }

procedure UpdateOptionState;
var
  I: Integer;
begin
  I := SelectedDisk;
  if (I >= 0) and (Disks[I].AvvioLetter <> '') then begin
    UpdateOnlyBox.Enabled := True;
  end else begin
    UpdateOnlyBox.Checked := False;
    UpdateOnlyBox.Enabled := False;
  end;
  WizardForm.NextButton.Enabled := (I >= 0) and not Disks[I].Blocked;
end;

{ Elenco dei dischi USB: script PowerShell con le classi Win32. Exec con attesa
  continua a gestire i messaggi di Windows, quindi la finestra non si blocca. }
procedure ListDisksPS;
var
  OutFile, Line: String;
  Lines: TArrayOfString;
  I, N: Integer;
begin
  SetArrayLength(Disks, 0);
  OutFile := ExpandConstant('{tmp}\usb_list.txt');
  DeleteFile(OutFile);
  if RunPS('usb_list.ps1', '"' + OutFile + '"') and LoadStringsFromFile(OutFile, Lines) then begin
    N := 0;
    for I := 0 to GetArrayLength(Lines) - 1 do begin
      Line := Trim(Lines[I]);
      if Line = '' then Continue;
      SetArrayLength(Disks, N + 1);
      Disks[N].Number := StrToIntDef(NextField(Line), -1);
      Disks[N].Size := StrToInt64Def(NextField(Line), 0);
      Disks[N].Name := NextField(Line);
      Disks[N].Letters := NextField(Line);
      Disks[N].Labels := NextField(Line);
      Disks[N].AvvioLetter := NextField(Line);
      { i dischi esterni (anche l'archivio delle immagini OEM) si vedono ma non si possono scegliere }
      Disks[N].Blocked := (NextField(Line) = '1') or (Disks[N].Size > MaxStickBytes);
      if Disks[N].Number >= 0 then N := N + 1 else SetArrayLength(Disks, N);
    end;
  end;
end;

procedure RefreshDisks;
var
  I, Pick: Integer;
begin
  { WaitPage.Hide torna alla pagina dei dischi e richiama CurPageChanged:
    senza questo blocco la ricerca ripartirebbe all'infinito }
  if Refreshing then Exit;
  Refreshing := True;
  try
  WizardForm.NextButton.Enabled := False;
  DiskPage.CheckListBox.Items.Clear;

  WaitPage.Show;
  try
    WaitPage.Animate;
    ListDisksPS;
  finally
    WaitPage.Hide;
  end;

  Pick := -1;
  for I := 0 to GetArrayLength(Disks) - 1 do begin
    DiskPage.Add(DiskDescription(I));
    if Disks[I].Blocked then DiskPage.CheckListBox.ItemEnabled[I] := False;
    { una chiavetta AVVIOPC gia' pronta viene proposta per prima }
    if (Pick < 0) and (Disks[I].AvvioLetter <> '') and not Disks[I].Blocked then Pick := I;
  end;
  if Pick < 0 then
    for I := 0 to GetArrayLength(Disks) - 1 do
      if not Disks[I].Blocked then begin
        if Pick = -1 then Pick := I else Pick := -2;
      end;
  if Pick < 0 then Pick := -1;
  if Pick >= 0 then begin
    DiskPage.SelectedValueIndex := Pick;
    if Disks[Pick].AvvioLetter <> '' then UpdateOnlyBox.Checked := True;
  end;
  UpdateOptionState;
  finally
    Refreshing := False;
  end;
end;

procedure RefreshButtonClick(Sender: TObject);
begin
  RefreshDisks;
end;

procedure DiskListClick(Sender: TObject);
begin
  UpdateOptionState;
end;

{ ----------------------------------------------------------- download }

function GetTickCount: DWORD;
  external 'GetTickCount@kernel32.dll stdcall';

function RemainingText(Seconds: Integer): String;
begin
  if Seconds < 60 then
    Result := 'meno di un minuto'
  else if Seconds < 120 then
    Result := 'circa 1 minuto'
  else
    Result := 'circa ' + IntToStr((Seconds + 30) div 60) + ' minuti';
end;

{ Testo chiaro al posto di "Download file..." e dell'URL: nome, MB, velocita', tempo rimanente.
  Inno aggiorna le scritte prima di chiamare questa funzione, quindi le nostre restano. }
function OnDownloadProgress(const Url, FileName: String; const Progress, ProgressMax: Int64): Boolean;
var
  NowTick: DWORD;
  Elapsed: Integer;
  Inst: Extended;
  Line: String;
begin
  Result := True;
  NowTick := GetTickCount;
  if (Progress = 0) or (DlStartTick = 0) then begin
    DlStartTick := NowTick;
    DlLastTick := NowTick;
    DlLastBytes := Progress;
    DlSpeed := 0;
  end;

  Elapsed := NowTick - DlLastTick;
  if Elapsed >= 1000 then begin
    Inst := (Progress - DlLastBytes) * 1000.0 / Elapsed;
    if DlSpeed <= 0 then DlSpeed := Inst else DlSpeed := DlSpeed * 0.7 + Inst * 0.3;
    DlLastTick := NowTick;
    DlLastBytes := Progress;
  end;

  if ProgressMax > 0 then
    Line := MBText(Progress) + ' di ' + MBText(ProgressMax)
  else
    Line := MBText(Progress) + ' scaricati';
  if DlSpeed > 0 then begin
    Line := Line + '  -  ' + Format('%.1f', [DlSpeed / 1048576]) + ' MB/s';
    if ProgressMax > Progress then
      Line := Line + '  -  ' + RemainingText(Round((ProgressMax - Progress) / DlSpeed)) + ' rimanenti';
  end;
  DownloadPage.SetText('Download di ' + DlName + '...', Line);
end;

procedure StartDownloadStats(const Name: String);
begin
  DlName := Name;
  DlStartTick := 0;
  DlSpeed := 0;
end;

function DownloadAll(var PpkgFile, ToolsFile: String): Boolean;
var
  Stamp: String;
begin
  Result := False;
  PpkgFile := ExpandConstant('{tmp}\AvvioPC.ppkg');
  ToolsFile := '';
  { parametro anti-cache: si scarica sempre l'ultima versione pubblicata }
  Stamp := '?t=' + GetDateTimeString('yyyymmddhhnnss', #0, #0);

  DownloadPage.Clear;
  DownloadPage.Add(PpkgUrl + Stamp, 'AvvioPC.ppkg', '');
  StartDownloadStats('AvvioPC.ppkg (pacchetto AvvioPC Pro)');
  DownloadPage.Show;
  try
    try
      DownloadPage.Download;
    except
      if DownloadPage.AbortedByUser then
        MsgBox('Download annullato. La chiavetta non e'' stata toccata.', mbInformation, MB_OK)
      else
        MsgBox('Non riesco a scaricare il pacchetto AvvioPC Pro.' + #13#10#13#10 +
          GetExceptionMessage + #13#10#13#10 +
          'Controlla la connessione e riprova. La chiavetta non e'' stata toccata.', mbError, MB_OK);
      Exit;
    end;

    { gli strumenti sono facoltativi: senza, la chiavetta funziona lo stesso }
    DownloadPage.Clear;
    DownloadPage.Add(ToolsUrl + Stamp, 'AvvioPC_Tools_Chiavetta.zip', '');
    StartDownloadStats('strumenti della chiavetta');
    try
      DownloadPage.Download;
      ToolsFile := ExpandConstant('{tmp}\AvvioPC_Tools_Chiavetta.zip');
    except
      Log('Strumenti della chiavetta non scaricati: ' + GetExceptionMessage);
    end;
    Result := True;
  finally
    DownloadPage.Hide;
  end;
end;

{ --------------------------------------------------- copia con progresso }

procedure CopyWithProgress(const Src, Dst: String);
var
  S, D: TFileStream;
  Buf: AnsiString;
  Total, Done, Left: Int64;
  N: Longint;
begin
  S := TFileStream.Create(Src, fmOpenRead or fmShareDenyWrite);
  try
    D := TFileStream.Create(Dst, fmCreate);
    try
      Total := S.Size;
      Done := 0;
      SetLength(Buf, ChunkSize);
      while Done < Total do begin
        Left := Total - Done;
        if Left < ChunkSize then N := Left else N := ChunkSize;
        S.ReadBuffer(Buf, N);
        D.WriteBuffer(Buf, N);
        Done := Done + N;
        ProgressPage.SetText('Copia del pacchetto sulla chiavetta...', MBText(Done) + ' di ' + MBText(Total));
        ProgressPage.SetProgress(Done div 1048576, Total div 1048576);
      end;
    finally
      D.Free;
    end;
  finally
    S.Free;
  end;
end;

function WriteManualBat(const Root: String): Boolean;
var
  L: TArrayOfString;
begin
  SetArrayLength(L, 15);
  L[0] := '@echo off';
  L[1] := 'TITLE AvvioPC Pro - Installazione Manuale';
  L[2] := 'color 0B';
  L[3] := 'echo =======================================================';
  L[4] := 'echo      AVVIOPC PRO - INSTALLAZIONE MANUALE (POST-OOBE)';
  L[5] := 'echo =======================================================';
  L[6] := 'echo.';
  L[7] := 'echo Applicazione del pacchetto di provisioning in corso...';
  L[8] := 'echo Attendere prego, l''operazione e'' del tutto invisibile.';
  L[9] := 'echo.';
  L[10] := 'ProvTool.exe "%~dp0AvvioPC.ppkg" /quiet';
  L[11] := 'echo.';
  L[12] := 'echo Segnale di installazione inviato a Windows.';
  L[13] := 'echo Questa finestra si chiudera'' da sola.';
  L[14] := 'timeout /t 5 >nul';
  Result := SaveStringsToFile(Root + 'Avvia_Installazione_Manuale.bat', L, False);
end;

{ ------------------------------------------------- abbinamento al negozio }

function ExistingStoreIni: String;
var
  I: Integer;
begin
  Result := '';
  I := SelectedDisk;
  if (I >= 0) and UpdateOnlyBox.Checked and (Disks[I].AvvioLetter <> '') and
     FileExists(Disks[I].AvvioLetter + ':\' + StoreIniName) then
    Result := Disks[I].AvvioLetter + ':\' + StoreIniName;
end;

function IsSixDigits(const S: String): Boolean;
var
  I: Integer;
begin
  Result := Length(S) = 6;
  for I := 1 to Length(S) do
    if (S[I] < '0') or (S[I] > '9') then Result := False;
end;

{ Scambia il codice con ID negozio e chiave (usb_pair.ps1). Il codice vale una volta sola:
  il risultato resta in memoria e serve anche se poi si riprova a creare la chiavetta. }
function PairStick(const Code: String): Boolean;
var
  OutFile, Res: String;
  Lines: TArrayOfString;
  P: Integer;
begin
  Result := False;
  OutFile := ExpandConstant('{tmp}\usb_pair.txt');
  DeleteFile(OutFile);
  WaitPage.SetText('Abbinamento al negozio...', 'Controllo il codice con il server di AvvioPC Pro.');
  WaitPage.Show;
  try
    WaitPage.Animate;
    RunPS('usb_pair.ps1', '-Code ' + Code + ' -Url "' + BackendUrl + '" -OutFile "' + OutFile + '"');
  finally
    WaitPage.Hide;
  end;
  Res := '';
  if LoadStringsFromFile(OutFile, Lines) and (GetArrayLength(Lines) > 0) then Res := Trim(Lines[0]);
  DeleteFile(OutFile);
  if Copy(Res, 1, 3) = 'OK|' then begin
    Res := Copy(Res, 4, Length(Res));
    P := Pos('|', Res);
    PairedStore := Copy(Res, 1, P - 1);
    PairedKey := Copy(Res, P + 1, Length(Res));
    Log('Chiavetta abbinata al negozio ' + PairedStore);
    Result := (PairedStore <> '') and (Length(PairedKey) = 64);
  end;
  if not Result then begin
    if Copy(Res, 1, 4) = 'ERR|' then Res := Copy(Res, 5, Length(Res)) else Res := 'Nessuna risposta dal server: controlla la connessione a Internet.';
    MsgBox('Abbinamento non riuscito.' + #13#10#13#10 + Res, mbError, MB_OK);
    PairedStore := '';
    PairedKey := '';
  end;
end;

function WriteStoreIni(const Root: String): Boolean;
var
  L: TArrayOfString;
begin
  SetArrayLength(L, 6);
  L[0] := '; AvvioPC Pro - abbinamento della chiavetta al negozio. Non copiarlo su altre chiavette.';
  L[1] := '; Se la chiavetta viene persa: nuovo abbinamento e avviso al referente di AvvioPC.';
  L[2] := '[Cloud]';
  L[3] := 'store_id=' + PairedStore;
  L[4] := 'stick_key=' + PairedKey;
  L[5] := '';
  Result := SaveStringsToFile(Root + StoreIniName, L, False);
end;

{ ------------------------------------------------------ lavoro principale }

function CreateStick: Boolean;
var
  I: Integer;
  PpkgFile, ToolsFile, OutFile, Res, Letter, Root, Dest, Args, Line: String;
  Lines: TArrayOfString;
  PpkgSize: Int64;
  UpdateOnly: Boolean;
begin
  Result := False;
  ToolsCount := -1;
  Ejected := False;
  I := SelectedDisk;
  if I < 0 then Exit;
  UpdateOnly := UpdateOnlyBox.Checked and (Disks[I].AvvioLetter <> '');

  { 1. prima si scarica tutto: se il download fallisce la chiavetta resta com'era }
  if not DownloadAll(PpkgFile, ToolsFile) then Exit;

  PpkgSize := GetFileSize64(PpkgFile);
  if PpkgSize < 1048576 then begin
    MsgBox('Il pacchetto scaricato non e'' valido (' + MBText(PpkgSize) + '). Riprova piu'' tardi.', mbError, MB_OK);
    Exit;
  end;
  if PpkgSize + 104857600 > Disks[I].Size then begin
    MsgBox('La chiavetta e'' troppo piccola: il pacchetto occupa ' + SizeText(PpkgSize) +
      ', la chiavetta ' + SizeText(Disks[I].Size) + '.', mbError, MB_OK);
    Exit;
  end;

  ProgressPage.Show;
  try
    { 2. formattazione (o riuso della chiavetta AVVIOPC esistente) }
    if UpdateOnly then begin
      Letter := Disks[I].AvvioLetter;
    end else begin
      ProgressPage.SetText('Formattazione della chiavetta...', DiskDescription(I));
      ProgressPage.SetProgress(0, 100);
      OutFile := ExpandConstant('{tmp}\usb_format.txt');
      DeleteFile(OutFile);
      RunPS('usb_format.ps1', '-Disk ' + IntToStr(Disks[I].Number) + ' -OutFile "' + OutFile + '"');
      Res := '';
      if LoadStringsFromFile(OutFile, Lines) and (GetArrayLength(Lines) > 0) then Res := Trim(Lines[0]);
      if Copy(Res, 1, 3) <> 'OK|' then begin
        MsgBox('Formattazione non riuscita.' + #13#10#13#10 + Copy(Res, 5, Length(Res)) + #13#10#13#10 +
          'Togli e reinserisci la chiavetta, poi riprova.', mbError, MB_OK);
        Exit;
      end;
      Letter := Copy(Res, 4, 1);
    end;
    Root := Letter + ':\';
    Log('Chiavetta: ' + Root + ' (solo aggiornamento: ' + IntToStr(Ord(UpdateOnly)) + ')');

    { 3. copia del pacchetto con verifica }
    Dest := Root + 'AvvioPC.ppkg';
    if FileExists(Dest) then DeleteFile(Dest);
    try
      CopyWithProgress(PpkgFile, Dest);
    except
      MsgBox('Errore durante la copia sulla chiavetta:' + #13#10#13#10 + GetExceptionMessage, mbError, MB_OK);
      Exit;
    end;

    ProgressPage.SetText('Verifica della copia...', 'Controllo che il pacchetto sulla chiavetta sia identico a quello scaricato.');
    if GetSHA256OfFile(PpkgFile) <> GetSHA256OfFile(Dest) then begin
      MsgBox('La copia sulla chiavetta non corrisponde al pacchetto scaricato.' + #13#10 +
        'La chiavetta potrebbe essere difettosa: riprova o usane un''altra.', mbError, MB_OK);
      Exit;
    end;

    { 4. installazione manuale, strumenti, espulsione }
    ProgressPage.SetText('Copia degli strumenti della chiavetta...', '');
    if not WriteManualBat(Root) then Log('Avvia_Installazione_Manuale.bat non scritto');
    if not KeepStoreIni then begin
      if not WriteStoreIni(Root) then begin
        MsgBox('Non riesco a scrivere l''abbinamento al negozio sulla chiavetta (' + StoreIniName + ').' + #13#10 +
          'Riprova con l''opzione "aggiorna senza formattare".', mbError, MB_OK);
        Exit;
      end;
    end;

    OutFile := ExpandConstant('{tmp}\usb_finish.txt');
    DeleteFile(OutFile);
    Args := '-Drive ' + Letter + ' -Eject -OutFile "' + OutFile + '"';
    if ToolsFile <> '' then Args := Args + ' -ToolsZip "' + ToolsFile + '"';
    ProgressPage.SetText('Espulsione della chiavetta...', '');
    RunPS('usb_finish.ps1', Args);
    if LoadStringsFromFile(OutFile, Lines) then
      for I := 0 to GetArrayLength(Lines) - 1 do begin
        Line := Trim(Lines[I]);
        Log('usb_finish: ' + Line);
        if Copy(Line, 1, 6) = 'TOOLS|' then ToolsCount := StrToIntDef(Copy(Line, 7, 10), -1);
        if Line = 'EJECT|OK' then Ejected := True;
      end;

    if ToolsCount <= 0 then
      MsgBox('La chiavetta funziona, ma gli strumenti di servizio (ripristino, installazione manuale, copia dati, log) non sono stati copiati.' + #13#10 +
        'Puoi rifare la chiavetta piu'' tardi con l''opzione "aggiorna senza formattare".', mbInformation, MB_OK);
    Result := True;
  finally
    ProgressPage.Hide;
  end;
end;

{ ------------------------------------------------------------ wizard }

procedure InitializeWizard;
begin
  DiskPage := CreateInputOptionPage(wpWelcome,
    'Scelta della chiavetta',
    'Su quale chiavetta vuoi creare AvvioPC Pro?',
    'Sono elencati solo i dischi USB. Se la chiavetta non compare, inseriscila e premi "Aggiorna elenco".',
    True, True);
  DiskPage.CheckListBox.OnClickCheck := @DiskListClick;
  { dal basso verso l'alto: pulsante, casella, poi l'elenco occupa lo spazio che resta }
  RefreshButton := TNewButton.Create(DiskPage);
  RefreshButton.Parent := DiskPage.Surface;
  RefreshButton.Caption := 'Aggiorna elenco';
  RefreshButton.Width := ScaleX(120);
  RefreshButton.Height := WizardForm.NextButton.Height;
  RefreshButton.Left := 0;
  RefreshButton.Top := DiskPage.SurfaceHeight - RefreshButton.Height;

  UpdateOnlyBox := TNewCheckBox.Create(DiskPage);
  UpdateOnlyBox.Parent := DiskPage.Surface;
  UpdateOnlyBox.Width := DiskPage.SurfaceWidth;
  UpdateOnlyBox.Height := ScaleY(17);
  UpdateOnlyBox.Top := RefreshButton.Top - ScaleY(10) - UpdateOnlyBox.Height;
  UpdateOnlyBox.Caption := 'Chiavetta AvvioPC gia'' pronta: aggiorna senza formattare';

  DiskPage.CheckListBox.Height := UpdateOnlyBox.Top - ScaleY(10) - DiskPage.CheckListBox.Top;
  RefreshButton.OnClick := @RefreshButtonClick;

  DownloadPage := CreateDownloadPage('Download del pacchetto',
    'Scarico l''ultima versione di AvvioPC Pro da Cloudflare R2.', @OnDownloadProgress);
  WaitPage := CreateOutputMarqueeProgressPage('Ricerca delle chiavette',
    'Cerco i dischi USB collegati a questo PC.');
  ProgressPage := CreateOutputProgressPage('Preparazione della chiavetta',
    'Non togliere la chiavetta e non spegnere il PC.');

  PairPage := CreateInputQueryPage(DiskPage.ID,
    'Abbinamento al negozio',
    'La chiavetta ricevera'' solo i PC registrati dal tuo negozio.',
    'Nella web app AvvioPC Pro apri le impostazioni operatore e tocca "Collega demone di stampa o chiavetta". ' +
    'Scrivi qui il codice di 6 cifre: vale 10 minuti e si usa una sola volta.');
  PairPage.Add('Codice di abbinamento:', False);
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = DiskPage.ID then RefreshDisks;
  if CurPageID = PairPage.ID then begin
    if ExistingStoreIni <> '' then
      PairPage.PromptLabels[0].Caption := 'Codice di abbinamento (vuoto = tieni quello gia'' sulla chiavetta):'
    else
      PairPage.PromptLabels[0].Caption := 'Codice di abbinamento:';
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  I: Integer;
  Msg, Code: String;
begin
  Result := True;
  if CurPageID = DiskPage.ID then begin
    I := SelectedDisk;
    if (I < 0) or Disks[I].Blocked then begin
      MsgBox('Seleziona una chiavetta dall''elenco prima di continuare.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
    if not (UpdateOnlyBox.Checked and (Disks[I].AvvioLetter <> '')) then begin
      Msg := 'Tutti i dati su questo disco verranno cancellati:' + #13#10#13#10 + DiskDescription(I) + #13#10#13#10;
      if Disks[I].Size > BigDiskBytes then
        Msg := Msg + 'ATTENZIONE: il disco e'' molto grande, potrebbe essere un disco esterno e non una chiavetta.' + #13#10#13#10;
      Msg := Msg + 'Vuoi continuare?';
      Result := MsgBox(Msg, mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
    end;
  end else if CurPageID = PairPage.ID then begin
    Code := Trim(PairPage.Values[0]);
    StringChangeEx(Code, ' ', '', True);
    KeepStoreIni := False;
    if Code = '' then begin
      if ExistingStoreIni <> '' then begin
        KeepStoreIni := True;
      end else if PairedKey = '' then begin
        MsgBox('Scrivi il codice di abbinamento che la web app mostra con "Collega demone di stampa o chiavetta".', mbError, MB_OK);
        Result := False;
      end;
    end else if not IsSixDigits(Code) then begin
      MsgBox('Il codice di abbinamento ha 6 cifre.', mbError, MB_OK);
      Result := False;
    end else begin
      Result := PairStick(Code);
    end;
    if Result then PairPage.Values[0] := '';
  end else if CurPageID = wpReady then begin
    Result := CreateStick;
  end;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
var
  I: Integer;
begin
  I := SelectedDisk;
  Result := 'Chiavetta:' + NewLine + Space + DiskDescription(I) + NewLine + NewLine + 'Operazione:' + NewLine + Space;
  if UpdateOnlyBox.Checked and (Disks[I].AvvioLetter <> '') then
    Result := Result + 'aggiornamento senza formattare (unita'' ' + Disks[I].AvvioLetter + ':)'
  else
    Result := Result + 'formattazione NTFS (etichetta AVVIOPC): tutti i dati verranno cancellati';
  Result := Result + NewLine + NewLine + 'Negozio:' + NewLine + Space;
  if KeepStoreIni then
    Result := Result + 'abbinamento gia'' presente sulla chiavetta (non cambia)'
  else
    Result := Result + PairedStore + ' (la chiavetta riceve solo i PC di questo negozio)';
  Result := Result + NewLine + NewLine + 'Da scaricare:' + NewLine +
    Space + 'AvvioPC.ppkg (ultima versione pubblicata)' + NewLine +
    Space + 'strumenti della chiavetta (ripristino, installazione programmi, backup, log)';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssDone) and not Ejected then
    MsgBox('Non sono riuscito a espellere la chiavetta: espellila dalla barra delle applicazioni prima di toglierla.', mbInformation, MB_OK);
end;
