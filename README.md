# gemini-web2api-watchdog

[English](README.md) | [简体中文](README.zh-CN.md)

Lightweight Windows background watchdog for [Gemini-Web2API](https://github.com/Peteroooooooo/Gemini-Web2API) remote session auto-renewal (`gemini-web2api.exe setup --remote <url> --renew`).

## What It Does

- **Hidden background execution**: Starts via `start-hidden.vbs` with no console window popping up.
- **Single-instance lock**: Uses a named mutex (`Local\GeminiWeb2ApiRemoteRenewDaemon`) so duplicate launches exit cleanly.
- **Local proxy wait**: Optionally waits for your local proxy port (e.g. `127.0.0.1:10808`) before starting the renewer on boot.
- **Crash recovery**: Restarts `gemini-web2api.exe` automatically if it exits unexpectedly.
- **Sleep/hibernate resume detection**: Checks wall-clock drift every 30 seconds; if the clock jumps more than 120 seconds (system woke from sleep/hibernate), it restarts the renewer immediately to resync sessions instead of waiting for the next scheduled cycle.
- **Log management**: Rotates `logs/daemon.log` when it exceeds 5 MB and keeps the previous run's `logs/renew.prev.log`.

## Prerequisites

- Windows 10 / 11 (uses built-in `powershell.exe` and `wscript.exe`, no third-party runtime needed)
- `gemini-web2api.exe` already initialized for remote renewal (`gemini-web2api.exe setup --remote <your-url>` completed once so `data/remote-renewals.json` exists)

## Quick Start

1. Clone this repository (or download the files) into the same folder as `gemini-web2api.exe`, or keep it in a separate folder and point `exePath` to your binary.

2. Create `config.json` from the template:

```powershell
Copy-Item config.example.json config.json
```

Edit `config.json` and set `remoteUrl` to your Gemini-Web2API server URL:

```json
{
  "remoteUrl": "https://your-gemini-web2api.example.com",
  "exePath": "gemini-web2api.exe",
  "proxyHost": "127.0.0.1",
  "proxyPort": 10808,
  "proxyWaitTimeoutSec": 60,
  "tickIntervalSec": 30,
  "wakeJumpThresholdSec": 120,
  "restartDelaySec": 15,
  "maxLogBytes": 5242880
}
```

Set `proxyPort` to `0` if you do not need to wait for a local proxy.

3. Start the watchdog in the background:

```powershell
wscript .\start-hidden.vbs
```

4. (Optional) Enable auto-start on Windows login:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-startup.ps1
```

To remove the login startup entry later:

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall-startup.ps1
```

## Configuration

| Key | Default | Description |
| --- | --- | --- |
| `remoteUrl` | *(required)* | Target Gemini-Web2API server URL passed to `--remote` |
| `exePath` | `gemini-web2api.exe` | Relative (to script directory) or absolute path to `gemini-web2api.exe` |
| `proxyHost` | `127.0.0.1` | Local proxy host to probe before starting |
| `proxyPort` | `0` (`10808` in example) | Local proxy TCP port to wait for; `0` disables waiting |
| `proxyWaitTimeoutSec` | `60` | Max seconds to wait for the local proxy before starting anyway |
| `tickIntervalSec` | `30` | Watchdog polling interval in seconds |
| `wakeJumpThresholdSec` | `120` | Wall-clock jump threshold in seconds that triggers a wake restart |
| `restartDelaySec` | `15` | Delay in seconds before restarting after an unexpected exit |
| `maxLogBytes` | `5242880` | Max `daemon.log` size in bytes before rotating to `daemon.log.1` |

You can also pass `-ConfigPath` or `-RemoteUrl` directly when invoking `run-renew-daemon.ps1`:

```powershell
powershell -ExecutionPolicy Bypass -File .\run-renew-daemon.ps1 -RemoteUrl "https://your-gemini-web2api.example.com"
```

## Logs & Process Control

All logs and PID files are written to `./logs/`:

- `logs/daemon.log` — watchdog lifecycle, proxy wait, wake detection, and restart events
- `logs/renew.log` — stderr output from `gemini-web2api.exe` (where renewer logs are written)
- `logs/renew.prev.log` — snapshot of `renew.log` from the previous run
- `logs/daemon.pid` — current watchdog PowerShell PID

Check recent logs:

```powershell
Get-Content .\logs\daemon.log -Tail 20
Get-Content .\logs\renew.log -Tail 30
```

Stop the running watchdog (terminating the daemon also stops its child renewer process):

```powershell
Stop-Process -Id (Get-Content .\logs\daemon.pid)
```

## License

[MIT](./LICENSE)
