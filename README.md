# OpenDevice

[English](README.en.md)

> 让多个 AI Agent 共用一台 Mac 上的 iPhone、iPad 真机和模拟器，不抢设备，也不把电脑拖垮。

命令行工具叫 `device-lock`。

## 它解决什么问题

同时开几个 Claude Code、Codex 之类的 Agent 开发 iOS App 时，常见三种麻烦：

- 两个 Agent 同时往一台真机上装 App、跑测试，互相打断。
- 每个 Agent 各开几台模拟器，用完不关，内存占满，系统进程成批崩溃，测试莫名超时。
- 某个 Agent 执行 `simctl shutdown all`，把别人正在用的模拟器一起关了。

OpenDevice 让大家先预约、再排队、用完归还，忘了归还也会自动回收。

## 特性

- **真机独占**：同一台设备同一时间只给一个会话，先来先得，可以同时要多台或“任一台空闲的”
- **模拟器限量**：限制全机同时开机的台数（默认 4 台），也能独占预约某一台
- **自动关机**：闲置的模拟器自动关掉；有人等名额时，先关闲得最久的。有预约、正在跑测试、或你正在前台操作模拟器时不会关
- **少占设备**：对真机或模拟器执行 `xcodebuild test` 时自动拆成两段，编译在锁外做，跑测试时才占用设备
- **自动拦截**：Agent 照常写 `xcrun`、`xcodebuild`，会自动排队加锁；会影响别人的 `simctl shutdown all` 直接拦下
- **轮到会通知**：可以阻塞等待，也可以收 macOS 通知；在 T3 Code 里会直接给对应线程发消息
- **不怕忘记释放**：进程退出、租约到期、轮到了却没来用，都会自动回收
- **零依赖**：一个 Python 文件加两个很小的 shell 脚本，用系统自带的 Python 运行，不联网

## 要求

- macOS，已安装 Xcode
- 真机需要先和 Xcode 配对

目前只在一台 M2 Max、macOS 27.2 上实测过。命令行输出目前只有中文。

## 安装

```bash
git clone https://github.com/AfeiFun/OpenDevice.git
cd OpenDevice
./install.sh --skill ~/.claude/skills    # 不需要 skill 就直接 ./install.sh
```

安装前请先知道它会做这些事：

- 往 `~/.local/bin` 放三个文件：`device-lock`，以及同名的拦截脚本 `xcrun` 和 `xcodebuild`。无关的调用会原样转给系统自带的命令
- 安装一个 launchd 后台任务，每 15 秒巡检一次
- **从此闲置 30 分钟的模拟器会被自动关机**，不管是谁开的。只是关机，数据都在；把 `idle_minutes` 设为 `0` 可以关掉这个功能

`~/.local/bin` 必须排在 `/usr/bin` 前面，拦截才会生效。安装脚本会检查，不对时会告诉你怎么改。

升级就是 `git pull` 后重新运行 `./install.sh`；卸载用 `./install.sh --uninstall`。

## 使用

```bash
# 跑一条命令：排队 → 执行 → 自动释放
device-lock run iphone -- xcodebuild test -scheme MyApp -destination 'platform=iOS,id={udid}'

# 预约：立即返回，空闲就直接给你，否则排队
device-lock reserve iphone --note "真机截图"
device-lock reserve sim:ipad
device-lock renew <token>        # 续租；排队轮到后也用它确认
device-lock release <token>      # 用完释放，模拟器会顺带关机

# 查看
device-lock status               # 谁在用、谁在排队、预计等多久
device-lock sims                 # 开着哪些模拟器、闲置多久
device-lock log                  # 使用历史
```

| 设备写法 | 含义 |
|---|---|
| `iphone`、`ipad` | 某一台真机，名字由 `device-lock setup` 生成 |
| `any`、`any:iphone` | 任一台空闲的真机 |
| `iphone,ipad` | 同时要两台 |
| `sim`、`sim:ipad`、`sim:watch` | 该类型任一台模拟器，优先用已经开着的 |
| `sim:iPhone 18 Pro@27.2` | 指定机型和系统版本 |
| `sim:<UDID>` | 指定某一台模拟器 |

退出码 `75` 表示排队超时，`64` 表示用法不对或操作被拦下；`run` 会原样返回所执行命令的退出码。

## 让 Agent 遵守规则

拦截脚本管不到直接调用系统接口的工具（mobile-mcp、XcodeBuildMCP 等），也管不到 `/usr/bin/xcrun` 这种绝对路径，所以还需要让 Agent 主动预约。[`skill/device-lock/SKILL.md`](skill/device-lock/SKILL.md) 就是写给 Agent 看的说明。另外建议在 `AGENTS.md` 或 `CLAUDE.md` 里加一句：

> 操作真机、模拟器前，先读 skill `device-lock` 并预约；编译在锁外做，用完立刻释放，自己开的模拟器自己关。

它靠大家配合来避免冲突，不是安全隔离：同一个用户下的进程可以绕过它，也能看到彼此的备注和 token，所以别在备注里写密码。

## 配置

配置在 `~/.config/device-lock/devices.json`，格式见 [`devices.example.json`](devices.example.json)。真机部分由 `device-lock setup` 自动生成，里面有设备的 UDID 和 ECID，不要公开。

| 配置项 | 默认 | 含义 |
|---|---|---|
| `sim.max_booted` | 4 | 同时开机上限，0 为不限。内存小的 Mac 建议调低 |
| `sim.idle_minutes` | 30 | 闲置多少分钟自动关机，0 为不自动关 |

常用环境变量：`DEVICE_LOCK_TOKEN`（使用已有的预约）、`DEVICE_LOCK_WAIT`（最多排队多少秒）、`DEVICE_LOCK_NOTE`（备注）、`DEVICE_LOCK_DISABLE=1`（跳过拦截）。

## 工作原理

状态存在 `/tmp/device-lock-<用户 ID>/state.json`（仅自己可读写），每次读写都用文件锁保护，并顺便回收过期的占用、把设备交给下一位。模拟器是否开着、有没有人在用，都从进程表推断，所以不经过它打开的模拟器也能管到。

## 测试

```bash
/usr/bin/python3 -m unittest discover -s tests -v
```

测试用临时目录和假的命令，不会碰到真实设备。

## 许可证

[MIT](LICENSE)
