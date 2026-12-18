# AvvioPC Pro USB Maker - formattazione della chiavetta.
# Uso: usb_format.ps1 -Disk <numero> -OutFile <file di uscita>
# Stessa procedura di AvvioPC_USB_maker.ps1: MBR, una partizione attiva, NTFS, etichetta AVVIOPC.
# Scrive "OK|<lettera>" oppure "ERR|<messaggio>" (solo ASCII).
param(
    [Parameter(Mandatory = $true)][int]$Disk,
    [Parameter(Mandatory = $true)][string]$OutFile
)

$ErrorActionPreference = 'Stop'

function Write-Result([string]$Text) {
    Set-Content -Path $OutFile -Value ($Text -replace '[^\x20-\x7E]', '') -Encoding ASCII
}

try {
    $d = Get-Disk -Number $Disk
    # Ultimo controllo di sicurezza: mai il disco di sistema, solo dischi USB
    if ($d.BusType -ne 'USB' -or $d.IsBoot -or $d.IsSystem) { throw "Il disco $Disk non e' una chiavetta USB." }
    # Mai un disco esterno grande (es. l'archivio delle immagini OEM)
    if ($d.Size -gt 270000000000) { throw "Il disco $Disk e' troppo grande per essere una chiavetta: non lo formatto." }

    Set-Disk -Number $Disk -IsOffline $false -ErrorAction SilentlyContinue
    Set-Disk -Number $Disk -IsReadOnly $false -ErrorAction SilentlyContinue

    if ($d.PartitionStyle -ne 'RAW') {
        Clear-Disk -Number $Disk -RemoveData -RemoveOEM -Confirm:$false
        Start-Sleep -Seconds 2
    }

    $d = Get-Disk -Number $Disk
    if ($d.PartitionStyle -eq 'RAW') {
        Initialize-Disk -Number $Disk -PartitionStyle MBR | Out-Null
    } elseif ($d.PartitionStyle -ne 'MBR') {
        Set-Disk -Number $Disk -PartitionStyle MBR
    }
    Start-Sleep -Seconds 2

    $part = New-Partition -DiskNumber $Disk -UseMaximumSize -IsActive
    Start-Sleep -Seconds 2
    Format-Volume -Partition $part -FileSystem NTFS -NewFileSystemLabel 'AVVIOPC' -Confirm:$false -Force | Out-Null
    Start-Sleep -Seconds 2

    $part = Get-Partition -DiskNumber $Disk -PartitionNumber $part.PartitionNumber
    if (-not $part.DriveLetter) {
        Add-PartitionAccessPath -DiskNumber $Disk -PartitionNumber $part.PartitionNumber -AssignDriveLetter | Out-Null
        Start-Sleep -Seconds 2
        $part = Get-Partition -DiskNumber $Disk -PartitionNumber $part.PartitionNumber
    }
    if (-not $part.DriveLetter) { throw "Windows non ha assegnato una lettera alla chiavetta." }

    Write-Result "OK|$($part.DriveLetter)"
} catch {
    Write-Result "ERR|$($_.Exception.Message)"
}
