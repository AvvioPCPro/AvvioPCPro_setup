# AvvioPC Pro USB Maker - strumenti della chiavetta ed espulsione.
# Uso: usb_finish.ps1 -Drive <lettera> [-ToolsZip <zip>] [-Eject] -OutFile <file di uscita>
# Scrive "TOOLS|<n file>" (o "TOOLS|ERR <messaggio>") e "EJECT|OK" / "EJECT|NO".
param(
    [Parameter(Mandatory = $true)][string]$Drive,
    [string]$ToolsZip = '',
    [switch]$Eject,
    [Parameter(Mandatory = $true)][string]$OutFile
)

$ErrorActionPreference = 'Stop'
$root = "$($Drive.TrimEnd(':', '\')):\"
$lines = @()

if ($ToolsZip -and (Test-Path $ToolsZip)) {
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ToolsZip)
        $n = 0
        try {
            foreach ($e in $zip.Entries) {
                # Solo file nella radice dello zip, mai percorsi relativi
                if (-not $e.Name -or $e.FullName -ne $e.Name) { continue }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $root $e.Name), $true)
                $n++
            }
        } finally { $zip.Dispose() }
        $lines += "TOOLS|$n"
    } catch {
        $lines += "TOOLS|ERR $($_.Exception.Message)"
    }
}

if ($Eject) {
    try {
        [System.GC]::Collect()
        Start-Sleep -Seconds 3
        $shell = New-Object -ComObject Shell.Application
        $item = $shell.Namespace(17).ParseName("$($Drive.TrimEnd(':', '\')):")
        if ($item) { $item.InvokeVerb('Eject'); $lines += 'EJECT|OK' } else { $lines += 'EJECT|NO' }
    } catch { $lines += 'EJECT|NO' }
}

Set-Content -Path $OutFile -Value ($lines | ForEach-Object { $_ -replace '[^\x20-\x7E]', '' }) -Encoding ASCII
