# Background watchdog for Gemini-Web2API remote session renewal.
# Ensures a single instance, optionally waits for a local proxy, restarts on crash,
# and triggers an immediate renewal after system sleep/hibernate resume.

param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'config.json'),
    [string]$RemoteUrl = ''
)

$ErrorActionPreference = 'SilentlyContinue'

$baseDir   = $PSScriptRoot
$logDir    = Join-Path $baseDir 'logs'
$daemonLog = Join-Path $logDir 'daemon.log'
$renewLog  = Join-Path $logDir 'renew.log'
$renewOut  = Join-Path $logDir 'renew.out.log'
$pidFile   = Join-Path $logDir 'daemon.pid'

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

function Write-DaemonLog {
    param([string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Add-Content -LiteralPath $daemonLog -Value "[$ts] $Message" -Encoding UTF8
}

# Load configuration from config.json (if present)
$cfg = @{}
if (Test-Path -LiteralPath $ConfigPath) {
    try {
        $raw = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $raw.PSObject.Properties) {
            $cfg[$prop.Name] = $prop.Value
        }
    } catch {
        Write-DaemonLog "Failed to parse config file '$ConfigPath': $($_.Exception.Message)"
        exit 1
    }
}

function Get-ConfigValue {
    param([string]$Key, $Default)
    if ($cfg.ContainsKey($Key) -and $null -ne $cfg[$Key] -and "$($cfg[$Key])" -ne '') {
        return $cfg[$Key]
    }
    return $Default
}

$targetRemoteUrl      = if ($RemoteUrl) { $RemoteUrl } else { [string](Get-ConfigValue 'remoteUrl' '') }
$exeConfig            = [string](Get-ConfigValue 'exePath' 'gemini-web2api.exe')
$proxyHost            = [string](Get-ConfigValue 'proxyHost' '127.0.0.1')
$proxyPort            = [int](Get-ConfigValue 'proxyPort' 0)
$proxyWaitTimeoutSec  = [int](Get-ConfigValue 'proxyWaitTimeoutSec' 60)
$tickIntervalSec      = [int](Get-ConfigValue 'tickIntervalSec' 30)
$wakeJumpThresholdSec = [int](Get-ConfigValue 'wakeJumpThresholdSec' 120)
$restartDelaySec      = [int](Get-ConfigValue 'restartDelaySec' 15)
$maxLogBytes          = [int64](Get-ConfigValue 'maxLogBytes' 5242880)

if (-not $targetRemoteUrl -or $targetRemoteUrl -eq 'https://your-gemini-web2api.example.com') {
    Write-DaemonLog "Missing valid remoteUrl. Copy config.example.json to config.json and set remoteUrl (or pass -RemoteUrl)."
    exit 1
}

$exePath = if ([System.IO.Path]::IsPathRooted($exeConfig)) {
    $exeConfig
} else {
    Join-Path $baseDir $exeConfig
}

if (-not (Test-Path -LiteralPath $exePath)) {
    Write-DaemonLog "Executable not found: $exePath"
    exit 1
}

$workDir = Split-Path -Parent $exePath

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\GeminiWeb2ApiRemoteRenewDaemon', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

function Rotate-LogIfLarge {
    param([string]$Path, [int64]$MaxBytes = 5242880)
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path
        if ($item.Length -gt $MaxBytes) {
            $bak = "$Path.1"
            Move-Item -LiteralPath $Path -Destination $bak -Force
        }
    }
}

function Wait-LocalProxy {
    param([string]$TargetHost, [int]$TargetPort, [int]$TimeoutSec = 60)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
    while ([DateTime]::UtcNow -lt $deadline) {
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $iar = $tcp.BeginConnect($TargetHost, $TargetPort, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(1000, $false) -and $tcp.Connected) {
                $tcp.Close()
                return $true
            }
            $tcp.Close()
        } catch {}
        Start-Sleep -Seconds 2
    }
    return $false
}

function Archive-PreviousRenewLog {
    if (Test-Path -LiteralPath $renewLog) {
        $prev = Join-Path $logDir 'renew.prev.log'
        Copy-Item -LiteralPath $renewLog -Destination $prev -Force
    }
}

$proc = $null
try {
    Set-Content -LiteralPath $pidFile -Value $PID -Encoding ASCII
    Write-DaemonLog "Daemon started (PID=$PID, Remote=$targetRemoteUrl)."

    while ($true) {
        Rotate-LogIfLarge -Path $daemonLog -MaxBytes $maxLogBytes

        if ($proxyPort -gt 0 -and $proxyHost) {
            if (-not (Wait-LocalProxy -TargetHost $proxyHost -TargetPort $proxyPort -TimeoutSec $proxyWaitTimeoutSec)) {
                Write-DaemonLog "Local proxy ${proxyHost}:${proxyPort} not ready after ${proxyWaitTimeoutSec}s; starting renewer anyway."
            }
        }

        Archive-PreviousRenewLog

        $args = @('setup', '--remote', $targetRemoteUrl, '--renew')
        $proc = Start-Process -FilePath $exePath `
                              -ArgumentList $args `
                              -WorkingDirectory $workDir `
                              -WindowStyle Hidden `
                              -RedirectStandardOutput $renewOut `
                              -RedirectStandardError $renewLog `
                              -PassThru

        Write-DaemonLog "Started gemini-web2api renewer (ChildPID=$($proc.Id))."

        $lastTick = [DateTime]::UtcNow
        $restartedForWake = $false

        while (-not $proc.HasExited) {
            Start-Sleep -Seconds $tickIntervalSec
            $now = [DateTime]::UtcNow
            $elapsed = ($now - $lastTick).TotalSeconds
            $lastTick = $now

            # If wall-clock jumped more than threshold during a tick, system resumed from sleep/hibernate.
            if ($elapsed -gt $wakeJumpThresholdSec) {
                Write-DaemonLog "Detected sleep/resume clock jump ($([int]$elapsed)s); restarting renewer for immediate sync."
                $restartedForWake = $true
                try {
                    if (-not $proc.HasExited) {
                        $proc.Kill()
                        $proc.WaitForExit(5000) | Out-Null
                    }
                } catch {}
                break
            }
        }

        if ($restartedForWake) {
            Start-Sleep -Seconds 5
            continue
        }

        $code = $proc.ExitCode
        Write-DaemonLog "Renewer exited unexpectedly (ExitCode=$code); restarting in ${restartDelaySec}s."
        Start-Sleep -Seconds $restartDelaySec
    }
} finally {
    if ($proc -and -not $proc.HasExited) {
        try { $proc.Kill() } catch {}
    }
    Write-DaemonLog "Daemon stopping (PID=$PID)."
    $mutex.ReleaseMutex() | Out-Null
    $mutex.Dispose()
}
