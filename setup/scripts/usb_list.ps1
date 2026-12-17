# AvvioPC Pro Setup - elenco dei dischi USB collegati.
# Uso: usb_list.ps1 <file di uscita>
# Una riga per disco: numero|byte|nome|lettere|etichette|lettera AVVIOPC (vuota se assente)
# Solo ASCII nel file: l'installer lo legge come testo semplice.
param([Parameter(Mandatory = $true)][string]$OutFile)

$ErrorActionPreference = 'SilentlyContinue'
$rows = @()

$disks = Get-Disk | Where-Object { $_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem }
foreach ($d in $disks) {
    $letters = @()
    $labels = @()
    $avvioLetter = ''
    foreach ($p in @(Get-Partition -DiskNumber $d.Number)) {
        if ($p.DriveLetter) { $letters += "$($p.DriveLetter):" }
        $v = Get-Volume -Partition $p
        if ($v -and $v.FileSystemLabel) {
            $labels += $v.FileSystemLabel
            if ($v.FileSystemLabel -eq 'AVVIOPC' -and $p.DriveLetter) { $avvioLetter = "$($p.DriveLetter)" }
        }
    }
    $clean = { param($s) (($s -replace '[^\x20-\x7E]', '') -replace '\|', ' ').Trim() }
    $name = & $clean $d.FriendlyName
    if (-not $name) { $name = "Disco USB $($d.Number)" }
    $rows += "{0}|{1}|{2}|{3}|{4}|{5}" -f $d.Number, $d.Size, $name, ($letters -join ' '), (& $clean ($labels -join ' ')), $avvioLetter
}

# Prima un file temporaneo, poi la rinomina: l'installer aspetta che OutFile compaia
$tmp = "$OutFile.tmp"
Set-Content -Path $tmp -Value ([string]::Join("`r`n", [string[]]$rows)) -Encoding ASCII
Move-Item -Path $tmp -Destination $OutFile -Force
