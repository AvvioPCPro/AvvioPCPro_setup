; AvvioPC Pro - installer della chiavetta USB per i negozi
; Ricostruito a dicembre 2026 a partire dalla release 1.1.0 (sorgenti originali persi).
;
; Cosa fa, su un PC dell'esposizione collegato a Internet:
;   1. elenca i dischi USB e fa scegliere la chiavetta;
;   2. scarica da R2 l'ultimo AvvioPC.ppkg e gli strumenti della chiavetta;
;   3. formatta la chiavetta (MBR, NTFS, etichetta AVVIOPC), oppure aggiorna una chiavetta
;      AVVIOPC esistente senza formattarla;
;   4. copia il pacchetto (con verifica SHA-256), il .bat di installazione manuale e gli
;      strumenti, poi espelle la chiavetta.
; Il risultato e' la stessa chiavetta di Script\AvvioPC_USB_maker.ps1.
;
; Compilazione: GitHub Actions (.github/workflows/build.yml) oppure ISCC.exe di Inno Setup 6.

#define AppVer "2.0.0"
#define R2Base "https://pub-3250215e87014a658073fbee3eb66e1a.r2.dev/SecureDeploy_v2_Vault98231"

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
OutputBaseFilename=AvvioPC-Pro-Setup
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
Source: "scripts\usb_list.ps1"; Flags: dontcopy
Source: "scripts\usb_format.ps1"; Flags: dontcopy
Source: "scripts\usb_finish.ps1"; Flags: dontcopy

[Code]
const
  PpkgUrl = '{#R2Base}/AvvioPC.ppkg';
  ToolsUrl = '{#R2Base}/AvvioPC_Tools_Chiavetta.zip';
  ChunkSize = 4194304;          { 4 MB per blocco di copia }
  BigDiskBytes = 130000000000;  { oltre ~128 GB probabilmente non e' una chiavetta }

type
  TUsbDisk = record
    Number: Integer;
    Size: Int64;
    Name: String;
    Letters: String;
    Labels: String;
    AvvioLetter: String;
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
  Ejected: Boolean;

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
  WizardForm.NextButton.Enabled := I >= 0;
end;

function VStr(const V: Variant): String;
begin
  if VarIsNull(V) or VarIsEmpty(V) then Result := '' else Result := V;
end;

{ Elenco dei dischi USB via WMI, direttamente dall'installer: niente PowerShell,
  risponde in circa un secondo. BusType 7 = USB (comprese le chiavette UASP). }
function ListDisksWMI: Boolean;
var
  Locator, Svc, Cim, Rows, Row, Vols: Variant;
  I, J, N, Count, DiskNo, P, Bus: Integer;
  IsBootDisk, IsSysDisk: Boolean;
  S, Dep, L, Lab: String;
begin
  Result := False;
  SetArrayLength(Disks, 0);
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Svc := Locator.ConnectServer('.', 'root\Microsoft\Windows\Storage');
    Rows := Svc.ExecQuery('SELECT Number, Size, FriendlyName, BusType, IsBoot, IsSystem FROM MSFT_Disk');
    Count := Rows.Count;
    N := 0;
    for I := 0 to Count - 1 do begin
      Row := Rows.ItemIndex(I);
      Bus := Row.BusType;
      IsBootDisk := Row.IsBoot;
      IsSysDisk := Row.IsSystem;
      if (Bus = 7) and not IsBootDisk and not IsSysDisk then begin
        SetArrayLength(Disks, N + 1);
        Disks[N].Number := Row.Number;
        Disks[N].Size := StrToInt64Def(VStr(Row.Size), 0);
        Disks[N].Name := Trim(VStr(Row.FriendlyName));
        if Disks[N].Name = '' then Disks[N].Name := 'Disco USB ' + IntToStr(Disks[N].Number);
        Disks[N].Letters := '';
        Disks[N].Labels := '';
        Disks[N].AvvioLetter := '';
        N := N + 1;
      end;
    end;
    WaitPage.Animate;

    if N > 0 then begin
      { lettere ed etichette: partizione "Disk #N, Partition #M" -> unita' "X:" }
      Cim := Locator.ConnectServer('.', 'root\CIMV2');
      Rows := Cim.ExecQuery('SELECT Antecedent, Dependent FROM Win32_LogicalDiskToPartition');
      Count := Rows.Count;
      for I := 0 to Count - 1 do begin
        Row := Rows.ItemIndex(I);
        S := VStr(Row.Antecedent);
        Dep := VStr(Row.Dependent);
        P := Pos('Disk #', S);
        if P = 0 then Continue;
        Delete(S, 1, P + 5);
        P := Pos(',', S);
        if P = 0 then Continue;
        DiskNo := StrToIntDef(Copy(S, 1, P - 1), -1);
        P := Pos('DeviceID="', Dep);
        if P = 0 then Continue;
        L := Copy(Dep, P + 10, 1);
        for J := 0 to N - 1 do
          if Disks[J].Number = DiskNo then begin
            Disks[J].Letters := Trim(Disks[J].Letters + ' ' + L + ':');
            Lab := '';
            Vols := Cim.ExecQuery('SELECT VolumeName FROM Win32_LogicalDisk WHERE DeviceID=''' + L + ':''');
            if Vols.Count > 0 then Lab := Trim(VStr(Vols.ItemIndex(0).VolumeName));
            if Lab <> '' then Disks[J].Labels := Trim(Disks[J].Labels + ' ' + Lab);
            if CompareText(Lab, 'AVVIOPC') = 0 then Disks[J].AvvioLetter := L;
          end;
      end;
    end;
    Result := True;
  except
    Log('Elenco dischi via WMI non riuscito: ' + GetExceptionMessage);
    SetArrayLength(Disks, 0);
  end;
end;

{ Piano B, se WMI non risponde: lo script PowerShell (piu' lento) }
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
      if Disks[N].Number >= 0 then N := N + 1 else SetArrayLength(Disks, N);
    end;
  end;
end;

procedure RefreshDisks;
var
  I, Pick: Integer;
begin
  WizardForm.NextButton.Enabled := False;
  DiskPage.CheckListBox.Items.Clear;

  WaitPage.Show;
  try
    WaitPage.Animate;
    if not ListDisksWMI then begin
      WaitPage.SetText('Ricerca piu'' lenta in corso...', 'Attendi, potrebbe volerci qualche secondo.');
      ListDisksPS;
    end;
  finally
    WaitPage.Hide;
  end;

  Pick := -1;
  for I := 0 to GetArrayLength(Disks) - 1 do begin
    DiskPage.Add(DiskDescription(I));
    { una chiavetta AVVIOPC gia' pronta viene proposta per prima }
    if (Pick < 0) and (Disks[I].AvvioLetter <> '') then Pick := I;
  end;
  if (Pick < 0) and (GetArrayLength(Disks) = 1) then Pick := 0;
  if Pick >= 0 then begin
    DiskPage.SelectedValueIndex := Pick;
    if Disks[Pick].AvvioLetter <> '' then UpdateOnlyBox.Checked := True;
  end;
  UpdateOptionState;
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

function OnDownloadProgress(const Url, FileName: String; const Progress, ProgressMax: Int64): Boolean;
begin
  Result := True;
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
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = DiskPage.ID then RefreshDisks;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  I: Integer;
  Msg: String;
begin
  Result := True;
  if CurPageID = DiskPage.ID then begin
    I := SelectedDisk;
    if I < 0 then begin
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
  Result := Result + NewLine + NewLine + 'Da scaricare:' + NewLine +
    Space + 'AvvioPC.ppkg (ultima versione pubblicata)' + NewLine +
    Space + 'strumenti della chiavetta (ripristino, installazione programmi, backup, log)';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssDone) and not Ejected then
    MsgBox('Non sono riuscito a espellere la chiavetta: espellila dalla barra delle applicazioni prima di toglierla.', mbInformation, MB_OK);
end;
