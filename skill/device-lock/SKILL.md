---
name: device-lock
description: 真机和模拟器的预约、排队与回收。多个 Agent（Claude / Codex / Antigravity / T3 里的线程）共用这台 Mac：真机同一时间只给一个 Agent；模拟器限制同时开机台数、可独占预约、闲置自动关机。只要会碰真机或 iOS / iPadOS / watchOS 模拟器——跑测试、安装/启动 App、截图、UI 自动化、simctl / devicectl、mobile-mcp / XcodeBuildMCP / Xcode MCP / T3 设备面板——动手前必须先读这个 skill。
---

# device-lock：真机与模拟器的预约、排队

只用模拟器的话，直接看下面的「模拟器」一节。

这台 Mac 连着的真机由所有 Agent 共用，**同一台设备同一时间只给一个 Agent**。`device-lock` 负责预约、排队、通知和回收，原则是先来先得。

设备名由 `device-lock setup` 自动生成（如 `iphone`、`ipad`、`iphone-<名字>`），用 `device-lock devices` 查看。

也可以写 `any`（哪台空闲用哪台）、`any:iphone`、`any:ipad`，或者用 `iphone,ipad` 同时要两台。在 `-destination 'id=iphone'` 和 `devicectl --device ipad` 里可以直接写设备名，会自动替换成 UDID。

## 核心原则：只在真正操作设备的那段时间占用设备

1. **不需要设备的事都在锁外做完**：写代码、编译（`xcodebuild build-for-testing`）、准备测试数据。
2. **准备好了再预约**，拿到设备后马上用。
3. **用完立刻释放**，然后再去分析结果、改代码。

## 用法一：跑一条命令（最常用）

```bash
DEVICE_LOCK_NOTE="MyApp UI 测试" xcodebuild test -scheme MyApp -destination 'platform=iOS,id=iphone'
# 或者
device-lock run iphone --note "MyApp UI 测试" -- xcodebuild test -scheme MyApp -destination 'platform=iOS,id={udid}'
```

- 对真机执行 `xcodebuild test` 时会**自动拆成两段**：先在锁外跑 `build-for-testing`，这期间不占设备；排到设备后只跑 `test-without-building`。scheme 不支持拆分时，会在锁内自动改跑完整的 `test`。
- 对真机执行 `xcrun devicectl device …`（`info` 除外）也会自动排队，结束后自动释放。
- 默认阻塞排队最多 8 分钟（`--wait`，或环境变量 `DEVICE_LOCK_WAIT`），超时退出码为 **75**。把 shell 工具的 timeout 设得比「排队 + 执行」更长。
- 预计要排很久时，改用下面的预约方式，不要干等。

## 用法二：预约（跨多次调用、用 MCP 工具、或者设备正忙）

```bash
device-lock reserve iphone --note "MyApp 真机截图"
```

命令立即返回，结果只有两种：

- **`status=granted`**：设备已经归你了。按 token 操作，用完释放。
- **`status=queued`**：已经排上队，并给出排第几位、预计等多久。**不要轮询**，先去做不需要设备的事。轮到你时：
  - **在 T3 里**：系统会给你的线程发一条消息「轮到你用真机 … 了，token=…」，你忙着也不会被打断，下一轮就能收到。收到后先执行 `device-lock renew <token>`，确认开始使用。**设备只为你保留 5 分钟**，超时没确认就会让给下一位。
  - **不在 T3 里**：在后台执行 `device-lock wait <token>`（Claude Code 用 `run_in_background`），命令一结束就是轮到你了，同时也会弹 macOS 通知。

拿到设备后：

```bash
DEVICE_LOCK_TOKEN=<token> xcrun devicectl device install app --device iphone build/App.app   # 带 token 直接执行，不排队
device-lock run iphone --token <token> -- xcodebuild test-without-building …
# mobile-mcp / XcodeBuildMCP / Xcode MCP 这些工具照常调用（它们拦截不到，全靠你先拿到设备）
device-lock renew <token>             # 租约默认 15 分钟，快到期时会收到提醒，没做完就续
device-lock release <token>           # 用完立刻释放；不想等了也用它取消预约
```

## 模拟器

这台 Mac 默认最多**同时开 4 台**（全部 Agent 合计）。开多了整机会卡死，系统进程成批崩溃，测试也会莫名超时。

```bash
device-lock reserve sim --note "MyApp 截图"    # 任一台 iPhone，优先给已经开着的；返回 token 和 UDID
xcrun simctl bootstatus <UDID> -b                # 提示没开机时才需要
xcrun simctl install <UDID> build/App.app        # 同一个会话不用带 token；之后一律写 UDID
device-lock release <token>                      # 用完立刻释放，会顺带关机
```

| 写法 | 含义 |
|---|---|
| `sim` / `sim:ipad` / `sim:duo` / `sim:watch` | 该类型任一台，系统新的优先 |
| `sim:iPhone 18 Pro`、`sim:iphone@27.0` | 指定机型 / 系统版本 |
| `sim:<UDID>` | 指定某一台 |
| `sim:iphone,sim:ipad` | 同时要两台 |

- **谁用谁关（强制）**：任务用完模拟器，必须自己关掉再收尾，失败、中断、交接前也一样，不要指望自动回收。
  - 预约的：`device-lock release <token>`，会顺带关机；正好有人在排这台时，会直接交给对方。
  - 没预约直接开的，或者通过 MCP、T3 设备面板开的：`xcrun simctl shutdown <UDID>`。
  - 收尾前跑一次 `device-lock mine` 和 `device-lock sims`，确认没有自己留下的。
- **无头优先（不抢屏幕）**：构建、安装、启动、截图与 UI 自动化优先走 `xcrun simctl` 后台命令或 T3 设备工具（`agent-device`），非用户明确要求不要 `open -a Simulator` 把模拟器窗口拉到前台。
- **同一个任务中途不要反复开关**：每次开机都会让整机卡一两分钟。连续几轮测试或截图，先预约并开好机，全部做完再关。
- 排队、通知、`wait`、`mine` 和真机一样。区别是**在用时会自动续租**，15 分钟没有动静才会到期。
- `xcodebuild test` 指定模拟器时自动加锁：先在锁外编译，跑测试时才占用。按名字写的 destination 会换成 UDID。
- 没预约也能用，但开机要排名额，而且别人可以同时操作同一台。连续操作（截图、UI 自动化、MCP 工具、T3 设备面板）请先预约。
- 用 MCP 工具或 T3 设备面板时，先预约拿到 UDID，再把这个 UDID 传给工具。
- 派子代理时把 token 传过去，让它设 `DEVICE_LOCK_TOKEN=<token>`，否则会被当成别的会话拦下。
- 开机命令退出码 75 表示名额满了、大家都在用：用 `reserve` 排队，或者等一会儿再试，不要绕过。
- **优先用现成的模拟器**，不要为一次测试 `simctl create` 新的；确实要建，用完按 UDID `simctl delete`。
- 并行测试会克隆出多台模拟器，每台都占名额，默认加 `-parallel-testing-enabled NO`。

查看：`device-lock sims`（开着哪些、谁在用、闲置多久），`device-lock sims reap --dry-run`（现在会关掉哪些）。

自动关机只是兜底（数据保留，再开就行；`device-lock log` 能查到记录）：

- 闲置 30 分钟就关。已释放的，或者总数超过上限时，闲置 10 分钟就关。
- 有人在等名额时，闲置 3 分钟以上的从最久的开始关。
- 有预约、正在跑测试、或者用户正在前台操作模拟器窗口时，不会关。
- 想长时间留着某台不动：`device-lock reserve sim:<UDID> --ttl 4h`。

上限和闲置时间在 `~/.config/device-lock/devices.json` 的 `sim` 里，上限也可以用 `device-lock sims limit <台数>` 改（只给人用）。

## 常用查询

```bash
device-lock status      # 真机和模拟器的占用、排队、预计等待
device-lock mine        # 我这个会话持有/预约了什么（上下文被压缩、忘了 token 时用）
device-lock log         # 使用历史
```

## 自动回收（不用你管，但要知道）

- 轮到你后 5 分钟没确认 → 让给下一位，并通知你。
- 租约到期 → 收回；到期前 2 分钟会提醒你续租或释放。
- 预约排了 2 小时还没轮到 → 自动取消。
- 在 T3 外直接运行的 CLI 会话一旦退出，它的锁和预约自动清掉；单条命令执行结束、进程被杀也会自动释放。
- 后台 launchd 每 15 秒巡检一次，所以没有 Agent 在线时，回收和通知也会照常发生。

## 禁止

- 不要 `simctl shutdown all`、`erase all`、`killall Simulator`，会打断别人的任务；只对自己的 UDID 操作。
- 不要绕过锁：别用 `/usr/bin/xcrun`、`/usr/bin/xcodebuild` 这种绝对路径，也别设 `DEVICE_LOCK_DISABLE=1`。
- 不要 `force-release` 别人的锁，这个命令只给人用。
- 不要拿着设备去写代码、等用户回复或做长时间分析，这些之前先 release。
- 不要循环执行 `status` 来等待，用预约 + 通知，或者 `wait`。
