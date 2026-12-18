# AvvioPC Pro USB Maker - abbinamento della chiavetta al negozio.
# Uso: usb_pair.ps1 -Code <6 cifre> -Url <indirizzo del backend> -OutFile <file di uscita>
# Scambia il codice di abbinamento della web app (Impostazioni operatore, "Collega demone di stampa
# o chiavetta") con ID del negozio e chiave della chiavetta. Scrive "OK|<negozio>|<chiave>" oppure
# "ERR|<messaggio>". La chiave non viene mai scritta nel log dell'installer.
param(
    [Parameter(Mandatory = $true)][string]$Code,
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$OutFile
)

$ErrorActionPreference = 'Stop'
$line = ''
try {
    if ($Code -notmatch '^\d{6}$') { throw 'Il codice deve avere 6 cifre.' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $body = @{ action = 'pair_stick'; code = $Code } | ConvertTo-Json
    $resp = Invoke-RestMethod -Uri $Url -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) `
        -ContentType 'application/json; charset=utf-8' -Headers @{ 'User-Agent' = 'AvvioPC-USBMaker/2.0' } -TimeoutSec 60
    if ($resp.status -ne 'success') {
        $msg = if ($resp.message) { [string]$resp.message } else { 'Risposta non valida dal server.' }
        throw $msg
    }
    $store = [string]$resp.store_id
    $key = [string]$resp.stick_key
    if ($store -notmatch '^[A-Za-z0-9_\-]{1,32}$' -or $key -notmatch '^[0-9a-f]{64}$') { throw 'Risposta non valida dal server.' }
    $line = "OK|$store|$key"
} catch {
    $line = 'ERR|' + ($_.Exception.Message -replace '[\r\n|]', ' ')
}
Set-Content -Path $OutFile -Value ($line -replace '[^\x20-\x7E]', '') -Encoding ASCII
