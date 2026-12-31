# gemini-web2api-watchdog

[English](README.md) | [简体中文](README.zh-CN.md)

适用于 [Gemini-Web2API](https://github.com/Peteroooooooo/Gemini-Web2API) 远程会话自动续签（`gemini-web2api.exe setup --remote <url> --renew`）的轻量级 Windows 后台守护脚本。

## 功能特性

- **无窗口后台运行**：通过 `start-hidden.vbs` 静默启动，不弹黑框。
- **单实例互斥锁**：使用命名 Mutex（`Local\GeminiWeb2ApiRemoteRenewDaemon`）防止重复启动。
- **等待本地代理就绪**：开机启动时可先探测本地代理端口（如 `127.0.0.1:10808`），就绪后再启动续签进程。
- **异常退出自动重启**：子进程意外退出后自动等待并拉起。
- **休眠/唤醒立即续签**：每 30 秒检查一次系统墙钟，若时间跳变超过 120 秒（判定为休眠或睡眠唤醒），立即重启续签进程触发同步，避免等到下一个周期。
- **日志轮转与留档**：`logs/daemon.log` 超过 5 MB 自动归档为 `.1`，每次重启前自动备份上次的 `logs/renew.prev.log`。

## 前置条件

- Windows 10 / 11（仅依赖系统自带的 `powershell.exe` 和 `wscript.exe`，无需额外运行环境）
- 已准备好 `gemini-web2api.exe`，并已完成过一次远程绑定（执行过 `gemini-web2api.exe setup --remote <你的地址>`，本地已生成 `data/remote-renewals.json`）

## 快速开始

1. 将本仓库克隆或下载到 `gemini-web2api.exe` 所在目录（也可放在独立目录，然后在配置里填写 `exePath` 绝对路径）。

2. 复制配置模板并修改 `remoteUrl`：

```powershell
Copy-Item config.example.json config.json
```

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

如果不需要等待本地代理，将 `proxyPort` 设为 `0` 即可。

3. 后台启动守护脚本：

```powershell
wscript .\start-hidden.vbs
```

4. （可选）注册 Windows 开机自启：

```powershell
powershell -ExecutionPolicy Bypass -File .\install-startup.ps1
```

如需取消开机自启：

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall-startup.ps1
```

## 配置说明

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `remoteUrl` | *（必填）* | 传给 `--remote` 的 Gemini-Web2API 服务端地址 |
| `exePath` | `gemini-web2api.exe` | `gemini-web2api.exe` 的路径（相对脚本目录或绝对路径） |
| `proxyHost` | `127.0.0.1` | 启动前探测的本地代理主机 |
| `proxyPort` | `0`（示例为 `10808`） | 启动前等待的本地代理端口，设为 `0` 跳过等待 |
| `proxyWaitTimeoutSec` | `60` | 等待代理的最长秒数，超时后仍会继续启动 |
| `tickIntervalSec` | `30` | 守护进程轮询间隔（秒） |
| `wakeJumpThresholdSec` | `120` | 判定为休眠唤醒的墙钟跳变阈值（秒） |
| `restartDelaySec` | `15` | 子进程异常退出后的重启等待时间（秒） |
| `maxLogBytes` | `5242880` | `daemon.log` 轮转阈值（字节） |

也可以直接通过命令行参数覆盖配置：

```powershell
powershell -ExecutionPolicy Bypass -File .\run-renew-daemon.ps1 -RemoteUrl "https://your-gemini-web2api.example.com"
```

## 日志与进程管理

所有日志和 PID 文件保存在 `./logs/`：

- `logs/daemon.log` — 守护进程启停、代理探测、休眠唤醒与重启记录
- `logs/renew.log` — `gemini-web2api.exe` 的标准错误输出（续签日志）
- `logs/renew.prev.log` — 上一次运行的 `renew.log` 备份
- `logs/daemon.pid` — 当前守护进程 PID

查看日志：

```powershell
Get-Content .\logs\daemon.log -Tail 20
Get-Content .\logs\renew.log -Tail 30
```

停止守护进程（停止时会自动清理子续签进程）：

```powershell
Stop-Process -Id (Get-Content .\logs\daemon.pid)
```

## 开源协议

[MIT](./LICENSE)
