# OpenDevice

[中文](README.md)

> Let multiple AI agents share the iPhones, iPads and simulators on one Mac without fighting over them or grinding the machine to a halt.

The command-line tool is called `device-lock`.

## The problem

Running several coding agents (Claude Code, Codex and so on) on iOS apps at the same time tends to go wrong in three ways:

- Two agents install apps or run tests on the same phone and interrupt each other.
- Each agent boots a few simulators and never shuts them down. Memory fills up, system processes crash and tests time out for no clear reason.
- One agent runs `simctl shutdown all` and kills the simulators the others are using.

OpenDevice makes everyone reserve, queue and return devices, and reclaims whatever they forget to return.

## Features

- **Exclusive devices**: one session per physical device, first come, first served. Ask for several at once, or for any free one.
- **Simulator cap**: limits how many simulators are booted across the whole Mac (4 by default). You can also reserve a specific one.
- **Automatic shutdown**: idle simulators are shut down, longest idle first when someone is waiting for a slot. Simulators that are reserved, running tests, or being used by you in the foreground are left alone.
- **Short holds**: `xcodebuild test` is split in two, so building happens outside the lock and the device is held only while tests run.
- **Transparent interception**: agents keep calling `xcrun` and `xcodebuild` as usual and are queued automatically. A `simctl shutdown all` that would hit someone else is blocked.
- **Notifications**: block until it is your turn, or get a macOS notification. In T3 Code, the waiting thread gets a message.
- **Self-healing**: devices are reclaimed when a process exits, a lease expires, or a granted reservation goes unused.
- **No dependencies**: one Python file and two tiny shell scripts, run by the system Python. No network access.

## Requirements

- macOS with Xcode installed
- Physical devices already paired with Xcode

Only tested on one M2 Max running macOS 27.2. **The CLI output and the bundled skill are currently in Chinese only.**

## Install

```bash
git clone https://github.com/AfeiFun/OpenDevice.git
cd OpenDevice
./install.sh --skill ~/.claude/skills    # or just ./install.sh without the skill
```

Know what this does before you run it:

- Puts three files in `~/.local/bin`: `device-lock`, plus wrappers named `xcrun` and `xcodebuild`. Unrelated calls go straight to the system tools.
- Installs a launchd job that runs every 15 seconds.
- **From then on, any simulator idle for 30 minutes is shut down**, no matter who booted it. Its data is kept. Set `idle_minutes` to `0` to turn this off.

`~/.local/bin` must come before `/usr/bin` in `PATH` for interception to work. The installer checks this and tells you what to change.

To upgrade, `git pull` and run `./install.sh` again. To uninstall, run `./install.sh --uninstall`.

## Usage

```bash
# Run one command: queue, execute, release
device-lock run iphone -- xcodebuild test -scheme MyApp -destination 'platform=iOS,id={udid}'

# Reserve: returns immediately, either granted or queued
device-lock reserve iphone --note "screenshots"
device-lock reserve sim:ipad
device-lock renew <token>        # extend, or confirm once your turn comes
device-lock release <token>      # release; also shuts the simulator down

# Inspect
device-lock status               # who holds what, the queue and estimated waits
device-lock sims                 # booted simulators and how long they have been idle
device-lock log                  # history
```

| Device | Meaning |
|---|---|
| `iphone`, `ipad` | A physical device, named by `device-lock setup` |
| `any`, `any:iphone` | Any free physical device |
| `iphone,ipad` | Both at once |
| `sim`, `sim:ipad`, `sim:watch` | Any simulator of that type, preferring booted ones |
| `sim:iPhone 18 Pro@27.2` | A specific model and OS version |
| `sim:<UDID>` | A specific simulator |

Exit code `75` means the queue timed out; `64` means bad usage or a blocked operation. `run` passes through the exit code of the command it ran.

## Getting agents to cooperate

The wrappers cannot see tools that bypass them (mobile-mcp, XcodeBuildMCP and similar) or absolute paths such as `/usr/bin/xcrun`, so agents also need to reserve devices themselves. [`skill/device-lock/SKILL.md`](skill/device-lock/SKILL.md) contains the instructions for agents. It also helps to add a line to your `AGENTS.md` or `CLAUDE.md`:

> Before touching a device or simulator, read the `device-lock` skill and reserve one. Build outside the lock, release as soon as you are done, and shut down any simulator you booted.

This is cooperative coordination, not a security boundary: processes running as the same user can bypass it and see each other's notes and tokens, so keep secrets out of notes.

## Configuration

Settings live in `~/.config/device-lock/devices.json`; see [`devices.example.json`](devices.example.json). `device-lock setup` generates the physical device entries, which include UDIDs and ECIDs, so keep that file private.

| Setting | Default | Meaning |
|---|---|---|
| `sim.max_booted` | 4 | Maximum booted simulators, 0 for no limit. Lower it on Macs with less memory. |
| `sim.idle_minutes` | 30 | Minutes of idleness before shutdown, 0 to disable |

Useful environment variables: `DEVICE_LOCK_TOKEN` (use an existing reservation), `DEVICE_LOCK_WAIT` (maximum queueing time in seconds), `DEVICE_LOCK_NOTE` (a note), `DEVICE_LOCK_DISABLE=1` (skip interception).

## How it works

State lives in `/tmp/device-lock-<uid>/state.json` (private to your user), guarded by a file lock. Every access also reclaims expired holds and hands devices to the next in line. Whether a simulator is booted or in use is inferred from the process table, so simulators opened by other means are covered too.

## Tests

```bash
/usr/bin/python3 -m unittest discover -s tests -v
```

Tests use temporary directories and fake commands, and never touch real devices.

## License

[MIT](LICENSE)
