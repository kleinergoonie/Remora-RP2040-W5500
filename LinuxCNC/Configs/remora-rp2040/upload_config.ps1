param(
    [Parameter(Mandatory = $true)]
    [string]$ConfigPath,

    [string]$BoardIp   = "10.10.10.10",
    [int]   $BoardPort = 69,
    [string]$LocalIp   = "10.10.10.11",
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---- Paths ----
$scriptDir   = $PSScriptRoot
$projectRoot = Split-Path (Split-Path (Split-Path $scriptDir))

$configFull = if ([System.IO.Path]::IsPathRooted($ConfigPath)) { $ConfigPath }
              else { Join-Path $projectRoot $ConfigPath }

if (-not (Test-Path $configFull -PathType Leaf)) {
    throw "Konfigurationsdatei nicht gefunden: $configFull"
}

# ---- JSON-Validierung ----
try {
    $null = Get-Content $configFull -Raw | ConvertFrom-Json
    Write-Host "JSON gueltig: $configFull"
} catch {
    throw "Ungueltige JSON-Datei: $($_.Exception.Message)"
}

if ($DryRun) {
    Write-Host "DryRun - kein Upload."
    exit 0
}

# ---- Python finden ----
$venvPython = Join-Path $projectRoot ".venv\Scripts\python.exe"
$python = if (Test-Path $venvPython) { $venvPython }
          else {
              $py = Get-Command python -ErrorAction SilentlyContinue
              if (-not $py) { throw "Python nicht gefunden. Bitte venv unter '$venvPython' einrichten." }
              $py.Source
          }

$pyScript = Join-Path $scriptDir "upload_config.py"
if (-not (Test-Path $pyScript)) {
    throw "upload_config.py nicht gefunden: $pyScript"
}

Write-Host "Python  : $python"
Write-Host "Skript  : $pyScript"
Write-Host "Config  : $configFull"
Write-Host "Board   : $BoardIp : $BoardPort  (lokal: $LocalIp)"
Write-Host ""

# ---- Upload via Python/tftpy ----
& $python $pyScript $configFull

if ($LASTEXITCODE -ne 0) {
    throw "Upload fehlgeschlagen (Python exit $LASTEXITCODE)"
}
Write-Host "Upload erfolgreich."
exit 0

# ---- Nicht erreichter Code: nur als Referenz fuer native TFTP-Implementierung ----
# (bei Bedarf reaktivierbar, wenn kein Python vorhanden)

$FwRuleName = "RemOra-TFTP-Upload-Temp"

function Add-TftpFirewallRule {
    param([string]$BoardIp)
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Write-Warning "Kein Admin-Rechte - Firewall-Regel wird nicht angelegt. Upload kann scheitern."
        return $false
    }
    $existing = Get-NetFirewallRule -DisplayName $FwRuleName -ErrorAction SilentlyContinue
    if ($existing) {
        Remove-NetFirewallRule -DisplayName $FwRuleName -ErrorAction SilentlyContinue
    }
    New-NetFirewallRule -DisplayName $FwRuleName `
        -Direction Inbound -Protocol UDP `
        -RemoteAddress $BoardIp `
        -Action Allow -Profile Any `
        -Enabled True | Out-Null
    Write-Host "Temporaere Firewall-Regel fuer UDP von $BoardIp angelegt."
    return $true
}

function Remove-TftpFirewallRule {
    Remove-NetFirewallRule -DisplayName $FwRuleName -ErrorAction SilentlyContinue
    Write-Host "Temporaere Firewall-Regel entfernt."
}

function Write-UInt32LE {
    param(
        [byte[]]$Buffer,
        [int]$Offset,
        [uint32]$Value
    )

    $Buffer[$Offset + 0] = [byte]($Value -band 0xFF)
    $Buffer[$Offset + 1] = [byte](($Value -shr 8) -band 0xFF)
    $Buffer[$Offset + 2] = [byte](($Value -shr 16) -band 0xFF)
    $Buffer[$Offset + 3] = [byte](($Value -shr 24) -band 0xFF)
}

function Get-Crc32 {
    param([byte[]]$Data)

    [uint64]$poly = 3988292384
    [uint64]$mask32 = 4294967295
    [uint64[]]$table = New-Object 'System.UInt64[]' 256
    for ($i = 0; $i -lt 256; $i++) {
        [uint64]$c = [uint64]$i
        for ($j = 0; $j -lt 8; $j++) {
            if (($c -band 1) -ne 0) {
                $c = ($poly -bxor ($c -shr 1)) -band $mask32
            }
            else {
                $c = ($c -shr 1) -band $mask32
            }
        }
        $table[$i] = $c
    }

    [uint64]$crc = $mask32
    foreach ($b in $Data) {
        $idx = ($crc -bxor [uint64]$b) -band 0xFF
        $crc = ($table[$idx] -bxor ($crc -shr 8)) -band $mask32
    }

    return [uint32](($crc -bxor $mask32) -band $mask32)
}

function New-TftpWrqPacket {
    param([string]$Filename)

    $fileBytes = [System.Text.Encoding]::ASCII.GetBytes($Filename)
    $modeBytes = [System.Text.Encoding]::ASCII.GetBytes("octet")

    $packet = New-Object byte[] (2 + $fileBytes.Length + 1 + $modeBytes.Length + 1)
    $packet[0] = 0
    $packet[1] = 2
    [Array]::Copy($fileBytes, 0, $packet, 2, $fileBytes.Length)
    $packet[2 + $fileBytes.Length] = 0
    [Array]::Copy($modeBytes, 0, $packet, 3 + $fileBytes.Length, $modeBytes.Length)
    $packet[$packet.Length - 1] = 0

    return $packet
}

function New-TftpDataPacket {
    param(
        [int]$Block,
        [byte[]]$Chunk
    )

    $packet = New-Object byte[] (4 + $Chunk.Length)
    $packet[0] = 0
    $packet[1] = 3
    $packet[2] = [byte](($Block -shr 8) -band 0xFF)
    $packet[3] = [byte]($Block -band 0xFF)
    if ($Chunk.Length -gt 0) {
        [Array]::Copy($Chunk, 0, $packet, 4, $Chunk.Length)
    }

    return $packet
}

function Get-TftpAckBlock {
    param([byte[]]$Packet)

    if ($Packet.Length -lt 4) {
        return $null
    }

    if ($Packet[0] -ne 0 -or $Packet[1] -ne 4) {
        return $null
    }

    return (($Packet[2] -shl 8) -bor $Packet[3])
}

if (-not (Test-Path -Path $ConfigPath -PathType Leaf)) {
    throw "Konfigurationsdatei nicht gefunden: $ConfigPath"
}

# Validate JSON
try {
    $null = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
    Write-Host "Valid JSON config file, uploading to NVEM board"
}
catch {
    throw "Incorrectly formatted JSON configuration file: $($_.Exception.Message)"
}

# Read file bytes
[byte[]]$config = [System.IO.File]::ReadAllBytes((Resolve-Path $ConfigPath))
$jsonLength = $config.Length
$lengthWords = [int][Math]::Ceiling($jsonLength / 4.0)
$mod = $jsonLength % 4

Write-Host "Config file length (words) = $lengthWords"
Write-Host "Config file length (bytes) = $jsonLength"
Write-Host "Remainder = $mod"

$paddingCount = if ($mod -gt 0) { 4 - $mod } else { 0 }
if ($paddingCount -gt 0) {
    $padding = New-Object int[] $paddingCount
    Write-Host "Padding added = $($padding -join ', ')"
}

$paddedLength = $jsonLength + $paddingCount
[byte[]]$paddedConfig = New-Object byte[] $paddedLength
[Array]::Copy($config, 0, $paddedConfig, 0, $jsonLength)

Write-Host "Config file length with padding (bytes) = $paddedLength"

[uint32]$crc32 = Get-Crc32 -Data $paddedConfig
Write-Host ("CRC-32 = 0x{0:x8}" -f $crc32)

# Build metadata block (512 bytes)
[byte[]]$metadata = New-Object byte[] 512
Write-UInt32LE -Buffer $metadata -Offset 0 -Value $crc32
Write-UInt32LE -Buffer $metadata -Offset 4 -Value ([uint32]$lengthWords)
Write-UInt32LE -Buffer $metadata -Offset 8 -Value ([uint32]$jsonLength)

# Final payload = metadata + padded JSON
[byte[]]$payload = New-Object byte[] ($metadata.Length + $paddedConfig.Length)
[Array]::Copy($metadata, 0, $payload, 0, $metadata.Length)
[Array]::Copy($paddedConfig, 0, $payload, $metadata.Length, $paddedConfig.Length)

$tmpFile = Join-Path ([System.IO.Path]::GetTempPath()) "remora_config_upload.bin"
[System.IO.File]::WriteAllBytes($tmpFile, $payload)
Write-Host "Temporary upload file: $tmpFile"

if ($DryRun) {
    Write-Host "DryRun aktiv - kein TFTP Upload ausgefuehrt."
    exit 0
}

# TFTP upload
$fwRuleAdded = Add-TftpFirewallRule -BoardIp $BoardIp

$serverIp = [System.Net.IPAddress]::Parse($BoardIp)
$serverEp = New-Object System.Net.IPEndPoint($serverIp, $BoardPort)

if ([string]::IsNullOrWhiteSpace($LocalIp)) {
    $udp = New-Object System.Net.Sockets.UdpClient(0)
}
else {
    $localEp = New-Object System.Net.IPEndPoint(([System.Net.IPAddress]::Parse($LocalIp)), 0)
    $udp = New-Object System.Net.Sockets.UdpClient($localEp)
}

$udp.Client.ReceiveTimeout = $TimeoutSec * 1000

try {
    $wrq = New-TftpWrqPacket -Filename $RemoteFilename
    $remoteEp = $serverEp
    $ack0Received = $false

    for ($attempt = 1; $attempt -le $Retries; $attempt++) {
        [void]$udp.Send($wrq, $wrq.Length, $remoteEp)

        try {
            $recvEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
            [byte[]]$resp = $udp.Receive([ref]$recvEp)
            $ackBlock = Get-TftpAckBlock -Packet $resp
            if ($ackBlock -eq 0) {
                $remoteEp = $recvEp
                $ack0Received = $true
                break
            }
        }
        catch [System.Net.Sockets.SocketException] {
            Write-Warning "Timeout waiting for WRQ ACK (attempt $attempt/$Retries)"
        }
    }

    if (-not $ack0Received) {
        throw "TFTP WRQ wurde nicht bestaetigt."
    }

    $offset = 0
    $block = 1

    while ($true) {
        if ($offset -lt $payload.Length) {
            $chunkLen = [Math]::Min(512, $payload.Length - $offset)
            [byte[]]$chunk = New-Object byte[] $chunkLen
            [Array]::Copy($payload, $offset, $chunk, 0, $chunkLen)
            $offset += $chunkLen
        }
        else {
            # Required for files with exact 512-byte multiple
            [byte[]]$chunk = New-Object byte[] 0
            $chunkLen = 0
        }

        $pkt = New-TftpDataPacket -Block $block -Chunk $chunk

        $acked = $false
        for ($attempt = 1; $attempt -le $Retries; $attempt++) {
            [void]$udp.Send($pkt, $pkt.Length, $remoteEp)
            try {
                $recvEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                [byte[]]$resp = $udp.Receive([ref]$recvEp)
                $ackBlock = Get-TftpAckBlock -Packet $resp
                if ($ackBlock -eq $block) {
                    $acked = $true
                    break
                }
            }
            catch [System.Net.Sockets.SocketException] {
                Write-Warning "Timeout waiting for ACK block $block (attempt $attempt/$Retries)"
            }
        }

        if (-not $acked) {
            throw "TFTP DATA block $block wurde nicht bestaetigt."
        }

        if ($chunkLen -lt 512) {
            break
        }

        $block = ($block + 1) -band 0xFFFF
        if ($block -eq 0) {
            $block = 1
        }
    }

    Write-Host "TFTP upload erfolgreich abgeschlossen."
}
finally {
    $udp.Close()
    if ($fwRuleAdded) {
        Remove-TftpFirewallRule
    }
}
