# AvvioPC Pro USB Maker - elenco dei dischi USB collegati.
# Uso: usb_list.ps1 <file di uscita>
# Una riga per disco: numero|byte|nome|lettere|etichette|lettera AVVIOPC (vuota se assente)|1 se disco esterno
# Solo ASCII nel file: l'installer lo legge come testo semplice.
# Usa le classi Win32 (veloci): Get-Disk/Get-Volume caricano il provider Storage, che
# puo' impiegare decine di secondi (per esempio quando un disco esterno e' in standby).
param([Parameter(Mandatory = $true)][string]$OutFile)

$ErrorActionPreference = 'SilentlyContinue'
$rows = @()
$sysDrive = $env:SystemDrive

$volNames = @{}
foreach ($l in @(Get-CimInstance -ClassName Win32_LogicalDisk)) { $volNames[$l.DeviceID] = $l.VolumeName }

$clean = { param($s) (("$s" -replace '[^\x20-\x7E]', '') -replace '\|', ' ').Trim() }

foreach ($d in @(Get-CimInstance -ClassName Win32_DiskDrive)) {
    $isUsb = ($d.InterfaceType -eq 'USB') -or ($d.PNPDeviceID -like 'USBSTOR*') -or
             ($d.MediaType -like 'Removable*') -or ($d.MediaType -like 'External*')
    if (-not $isUsb) { continue }

    $letters = @()
    foreach ($p in @(Get-CimAssociatedInstance -InputObject $d -ResultClassName Win32_DiskPartition)) {
        foreach ($l in @(Get-CimAssociatedInstance -InputObject $p -ResultClassName Win32_LogicalDisk)) {
            if ($l.DeviceID) { $letters += $l.DeviceID }
        }
    }
    # Mai il disco con Windows
    if ($letters -contains $sysDrive) { continue }

    $labels = @()
    $avvioLetter = ''
    foreach ($l in $letters) {
        $v = $volNames[$l]
        if ($v) {
            $labels += $v
            if ($v -eq 'AVVIOPC') { $avvioLetter = $l.Substring(0, 1) }
        }
    }
    $name = & $clean $d.Model
    if (-not $name) { $name = "Disco USB $($d.Index)" }
    $external = if ($d.MediaType -like 'External*') { 1 } else { 0 }
    $rows += "{0}|{1}|{2}|{3}|{4}|{5}|{6}" -f $d.Index, $d.Size, $name, ($letters -join ' '), (& $clean ($labels -join ' ')), $avvioLetter, $external
}

# Prima un file temporaneo, poi la rinomina
$tmp = "$OutFile.tmp"
Set-Content -Path $tmp -Value ([string]::Join("`r`n", [string[]]$rows)) -Encoding ASCII
Move-Item -Path $tmp -Destination $OutFile -Force
