# ☕ Claudeffeine

Keep your Mac awake while Claude Code, Codex or another coding agent works, even with the lid closed. When the last task ends, macOS can sleep normally. You can leave your terminals open.

## Install or update

Run this in Terminal to install the latest version from GitHub.

```bash
curl -fsSL https://raw.githubusercontent.com/imranhwafa/claudeffeine/master/install.sh | bash
```

If you already have a local checkout, run its installer instead.

```bash
./install.sh
```

Enter your administrator password in Terminal when prompted. The installer replaces the daemon and menu bar app and keeps your settings in `/etc/claudeffeine.conf`. To build a disk image, run `./make-dmg.sh` and open **Install Claudeffeine.command** in `dist/Claudeffeine.dmg`.

Install Xcode Command Line Tools with `xcode-select --install` for task detection and the menu bar app. Without `swiftc`, the daemon uses process activity. Rerun the installer after adding the tools.

## Choose a mode

Click the cup in the menu bar. **Wait for the filled cup before closing the lid.** The first scan can take about five seconds.

- **Auto** is the default. Claudeffeine protects running tasks with the lid open or closed. The menu shows which agents are working. When all tasks have finished, the cup empties and the normal sleep schedule resumes.
- **Always On** keeps the Mac awake even with no agents running. The selection persists across restarts.
- **Pause** temporarily allows normal sleep in either mode. **Resume** returns to the selected mode. Quitting the menu bar app leaves the daemon running.

Both modes keep the battery safeguards. At 20% on battery, a chime and notification start a five-minute countdown. Plugging in cancels it. At 10%, protection stops immediately. Keep a closed MacBook on a hard, ventilated surface.

The menu app dims the built-in display on a protected lid close and restores brightness when you reopen the lid or protection ends. A lid-close sound confirms protection. A completion sound plays when Auto releases the Mac after work finishes.

## CLI

```bash
claudeffeine status
claudeffeine mode              # show the selected mode
claudeffeine mode auto
claudeffeine mode always
claudeffeine pause
claudeffeine resume
claudeffeine watch --dry-run   # log decisions without changing power or menu status
```

To remove the app and daemon, run `claudeffeine uninstall-menubar` followed by `sudo claudeffeine uninstall`.

## How Auto works

Every five seconds the daemon matches a process snapshot with task status for the signed-in user. It uses the local status files available on supported versions. No Claude or Codex hooks are required.

| Agent | Signal |
|---|---|
| Claude Code | Matches a session in `~/.claude/sessions` to its live process. Busy sessions count even at zero CPU. Idle sessions and prompts waiting for input can sleep. |
| Codex | Reads the newest turn from `~/.codex/thread_history_1.sqlite` for each thread that Codex still holds open. A running turn keeps protection on. Completed, interrupted and failed turns release it on the next scan. |
| One-shot commands | Commands such as `codex exec` and `claude -p` count while running. |
| Other terminal agents | Uses CPU activity with an idle grace period. This also covers Claude and Codex terminals when task status is unavailable. |
| Antigravity | Counts a busy `language_server` process. |

The helper reads session metadata as the console user and opens the Codex database read-only. It reports agent activity without copying prompts or command arguments to the log or menu. Local status formats can change. With CPU detection, long network waits can look idle. Use **Always On** for runs that need uninterrupted protection in that situation.

The daemon skips process scans while paused or in Always On. It checks the battery only when requesting protection and monitors lid changes only while protected. Mode changes wake the native helper. The menu watches for status updates.

## Configuration

The daemon reads `/etc/claudeffeine.conf` as shell syntax at startup. Keep this file writable only by root. Run `sudo launchctl kickstart -k system/com.claudeffeine.daemon` to reload changes.

| Key | Default | Meaning |
|---|---|---|
| `POLL_INTERVAL` | `5` | Seconds between agent scans |
| `ACTIVE_CPU` | `2` | Minimum CPU percentage for terminal activity fallback |
| `IDLE_GRACE` | `12` | Consecutive quiet terminal polls before release, about 60 seconds |
| `CPU_THRESHOLD` | `3` | Minimum CPU percentage for a GUI language server |
| `BATTERY_WARN` / `BATTERY_GRACE` | `20` / `300` | Warning percentage and seconds before release |
| `BATTERY_FLOOR` | `10` | Battery percentage that forces protection off |
| `SOUNDS` | `1` | Set to `0` to silence chimes |
| `SOUND_LID` / `SOUND_DONE` / `SOUND_BATT` | Submarine / Glass / Ping | Sound file paths |
| `TTY_PATTERNS` / `CPU_PATTERNS` / `EXCLUDE_PATTERNS` | See config | Process detection patterns |

The root daemon controls `pmset disablesleep`. It resets the flag on startup, normal exit and uninstall. State transitions go to `/var/log/claudeffeine.log`. Mode and menu state are shared across the Mac in `/Users/Shared/.claudeffeine/`.

## Development

The Bash script embeds the Swift helper and menu bar sources. Run the tests on macOS without sudo. They use temporary state and leave power settings unchanged.

```bash
bash tests/test_detection.sh && bash tests/test_watch.sh && bash tests/test_activity.sh && bash tests/test_install.sh
```

## License

MIT
