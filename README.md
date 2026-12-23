<p align="center">
  <img src="console/brand.png" width="76" alt="">
</p>

<h1 align="center">DiveCue</h1>

<p align="center">
  <strong>Call Skydive from your code.</strong><br>
  通过 HTTP、WebSocket 或 MCP 派发任务，按编号查看执行回执。
</p>

<p align="center">
  <a href="https://github.com/huangchengsir/DiveCue/releases/latest/download/DiveCue-win-x64.zip"><strong>下载 Windows x64 便携版</strong></a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#界面预览">界面预览</a> ·
  <a href="#任务编排">任务编排</a> ·
  <a href="#接入方式">接入方式</a> ·
  <a href="#构建和验证">源码构建</a> ·
  <a href="LICENSE">MIT License</a>
</p>

> [下载 v0.3.11-beta.4 预发布版](https://github.com/huangchengsir/DiveCue/releases/download/v0.3.11-beta.4/DiveCue-win-x64.zip) · 支持流程复用、多时段计划和草稿清理，包含可选 .NET 10 工作进程。顶部下载链接指向稳定版。

![DiveCue 演示，从调试订单接口、串联物流查询到查看 Skydive 回执](docs/media/workflow.gif)

<p align="center">
  <em>演示用模拟订单 A1024 查询物流，再生成一句预计送达时间的回复。</em>
</p>

**DiveCue 是 Windows x64 上的非官方 Skydive 本地中转工具。** 保存可复用的桌面任务，手动、按计划或由已授权的本机程序触发。每次执行都有独立编号。

客服收到“我的包裹什么时候到？”时，只需提供订单号。DiveCue 先查出运单号，用它查询物流，再请 Skydive 根据返回字段拟一条回复。你可以在 Flutter 控制台调通这套流程，再交给程序调用。

> [!IMPORTANT]
> 需要已登录、可交互的官方 Skydive。它会使用在线服务和前台键鼠，执行前请收起敏感窗口。DiveCue 仅监听本机回环地址，请只接入可信程序。远程桌面环境可能受图形捕获限制。

## 快速开始

1. **打开控制台。** 解压完整的 `DiveCue-win-x64.zip`，以普通用户身份打开 `DiveCue.exe`。只有源码时，先按[构建说明](#构建和验证)生成程序。
2. **启动服务。** 确认 Skydive 输入框没有草稿，点击「启动服务」，核对 `DiveCueHost.exe` 路径后确认 UAC。同一工作进程可以连续执行多条任务，重启服务时需再次确认。
3. **发送第一条任务。** 在「概览」中点击「新建任务」，输入指令并选择「仅保存」或「保存并执行」。保持桌面解锁，暂时留出键鼠，在「执行记录」里查看结果。

如果旧版弹出「请使用普通用户启动中转」，请检查 `DiveCue.exe` 和 `SkydiveRelay.exe` 的「属性 → 兼容性」，取消「以管理员身份运行此程序」，再从文件资源管理器双击打开。新版启动器检测到管理员权限时会尝试以当前用户的普通权限重新启动一次。若系统策略阻止降权，启动器会停止并提示原因。仅在主动启动服务时确认 UAC。默认方式核对 `DiveCueHost.exe`，可选 .NET 10 测试方式见下文。

### 任务库

- 任务库保存在 `%LOCALAPPDATA%\SkydiveRelay\tasks.sqlite`。任务名称、指令、固定参数、节点、布局和触发设置以明文存储，请勿填写凭据。旧版执行记录没有保存指令，无法自动转为任务。
- 在任务库编辑、运行或删除任务。开启「定时运行」后，选择每天、周一至周五、周末或逐个选择星期。点击时间可修改，每天最多 24 个不同时间点。预览和执行都使用 Windows 本地时间，托盘需保持在线。暂停、桌面忙、会话断开或错过该分钟时不会排队补跑。保持 Skydive 已登录、桌面解锁且可交互。
- 「允许外部触发」默认关闭。开启后，复制任务库里的触发编号。持有本次访问密钥和编号的本机客户端可以运行已保存的操作，不能改写指令。关闭开关即可撤销后续调用。删除任务不删除执行历史。
- 正式托盘仅使用 `DiveCueHost.exe`，无需手动打开。旧版验证表单只用于开发测试。

<details>
<summary>运行环境、托盘和版本升级</summary>

便携包自带 Node.js、运行依赖和编码器，需要 Windows .NET Framework 4.8 和 Media Foundation。使用便携包无需安装 Visual Studio。当前测试包未签名。

- 关闭控制台后，服务仍在托盘运行。左键打开控制台，右键暂停或恢复派发、复制连接信息、打开工具或退出。登录自启默认关闭。
- 托盘绿点表示就绪，蓝色播放标记表示执行中，黄色表示暂停，红色感叹号表示异常。
- 升级前先从旧托盘退出。移动安装目录前先关闭旧位置的自启设置。`SkydiveRelay.exe` 保留给原有启动脚本和自启项。
- 只想调试接口时，可单独打开 `RelayTools.exe`，无需启动中转或管理员权限。调试请求会真实发送。

</details>

### 桌面执行（实验功能）

「新建任务」直接使用桌面执行。默认让 Skydive 按自然语言打开、选择或切换应用，无需预先打开 Edge。DiveCue 不设置应用白名单。实际能否操作取决于 Skydive、Windows 权限和目标应用。旧版服务仅提供 Edge 模式，升级时请退出旧托盘并启动新版。

启动服务时核对 `DiveCueHost.exe` 并完成一次 UAC。保持 Skydive 输入框为空。每条指令限单行 700 字符，立即占用桌面，最长等待 120 秒。桌面任务与其他任务互斥。请在场监督，遇到登录和验证码时手动接管。应用范围由指令约束，无法隔离系统桌面。

也可以在 PowerShell 中通过本机控制通道提交。每项新任务用独立编号。DiveCue 只在发送前失败、仍聚焦同一输入框、确认本次刚写入的指令逐字匹配时尝试清理。已有草稿、失焦或发送情况不确定时会保留内容。未确认上次任务状态前切勿再次提交。

```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$id = [guid]::NewGuid().ToString('N')
@{id=$id; action='desktop'; app='auto'; prompt='打开计算器计算 125 乘 36，把结果写到记事本的新标签页，不要保存。'} | ConvertTo-Json -Compress | .\relay.exe desktop
.\relay.exe get $id
```

省略 `app` 或选择 `auto` 时，Skydive 自行选择应用。观察到执行结束后回执为 `review`，请在目标应用核对实际结果。DiveCue 不会扫描所有应用查找预期文字。桌面录屏默认关闭。普通访问密钥只能触发明确开放的任务。

如需兼容旧任务，选择「仅 Edge」或传入 `app='msedge'`，保持一个可见的 Edge 窗口。仅此模式可选填 `expected`，限 160 字符，匹配新增的可见窗口元素完整名称或值。开始前已存在相同文字会拒绝派发。即使 `verified` 也只证明出现了该文字。超时或结果异常时暂停，先查看实际结果再恢复。

#### 在真实输入框验证自动清理

保持 Skydive 空输入框可用。下面的自检会写入随机标记，在发送前取消并再次读取输入框。查询结果中应同时看到 `bridgeState=draft_cleaned`、`verified=true` 和 `submitted=false`。自检不会调用模型。已有草稿会阻止自检。

```powershell
$id = [guid]::NewGuid().ToString('N')
@{id=$id; action='desktop'; app='auto'; probe='draft'} | ConvertTo-Json -Compress | .\relay.exe desktop
.\relay.exe get $id
```

#### 清理上次运行遗留的草稿

确认任务没有发出后，在「连接与设置 → 核对草稿」选择原任务或对应的桌面节点，核对指令，点击「核对并清理」。也可填写原指令，或通过本机管理通道使用 `recover`。将原任务的 `prompt` 原样传入，保留标点和空格，无需添加 DiveCue 的英文前缀。普通任务不会自动清除已有草稿。

```powershell
# $originalPrompt 为上次提交时保存的原始字符串
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$id = [guid]::NewGuid().ToString('N')
# app 需要与原任务一致，旧版 Edge 任务使用 msedge
@{id=$id; action='desktop'; app='auto'; probe='recover'; prompt=$originalPrompt} | ConvertTo-Json -Compress | .\relay.exe desktop
.\relay.exe get $id
```

DiveCue 会尝试从预览恢复编辑框，连续两次比对完整指令，再清空并检查状态。回执应包含 `bridgeState=draft_recovered`、`verified=true` 和 `submitted=false`。若无法确认控件或正文，应用会保留草稿并暂停。清理不会重新发送原任务。

### Skydive 存活检测

托盘每 1.3 秒检查当前 Windows 会话中的 Skydive 进程。关闭控制台后仍会检查。无需启动中转，也可以在便携包目录运行 `.\relay.exe skydive` 查看本次检测结果。该命令不申请 UAC、不读取屏幕、不发送任务。

- **未检测到进程**　暂停接收新任务。空闲时重新打开 Skydive 可自动恢复。手动暂停、存档故障或有任务被中断时，确认执行记录和等待队列后再点「恢复派发」。
- **检测异常**　检测失败或超过 6 秒没有收到托盘心跳时暂停接收。检查托盘、当前登录会话及官方客户端。
- **执行中断**　已派发的任务等待原回执，不自动重试。编排会等当前查询返回，跳过后续查询和桌面派发。待执行任务保留在本次服务的队列里。

进程存在只说明当前会话运行着 Skydive。登录状态、网络、输入框和图形捕获能力需要另行确认。

## 界面预览

在控制台查看服务状态、等待队列和最近的任务回执。点击任一记录可查看执行详情。

[![DiveCue 控制台，显示队列、任务来源、耗时和核验状态](docs/media/overview.png)](docs/media/overview.png)

| 接口调试 | 任务编排 |
| :--- | :--- |
| [![接口调试，预览 JSON 和提取的 data.code 字段](docs/media/debug.png)](docs/media/debug.png) | [![任务编排，第二步引用第一步的订单查询结果](docs/media/flow.png)](docs/media/flow.png) |
| 对照请求和 JSON 响应，选择要交给下一步的字段。 | 串联 1–5 个查询，设置执行条件和失败处理。 |

以上截图和动图来自 Flutter 界面测试，使用模拟接口和回执。点击截图可看原图。

## 任务编排

### 多步骤任务与条件分支

点击「新建任务 → 流程任务」，可新建画布、载入示例或从任务库复制已有流程。使用「保存为任务」设置名称、时间和外部触发。任务库的编辑按钮会打开原流程，点「更新任务」覆盖原版本，点「另存为」创建独立副本。副本默认关闭定时和外部触发。

在「流程画布」中连接数据、条件和桌面节点。数据可以使用固定值或已保存的 GET 查询字段，后续查询可以引用上游参数。每个条件支持 1–8 条比较规则，可选择全部满足或任一满足。仅可引用所有上游路径都经过的数据节点。一个流程最多 24 个节点，不允许循环。

本地预演仅使用模拟数据，不会调用接口或派发任务。保存时固定查询版本，工具变更后需要重新核对并保存。运行时由托盘判断分支，桌面节点只执行预先填写的指令，随后停下核对。关闭控制台不影响已提交的任务。没有桌面节点的路径仅在本机执行。

### 接口查询编排

在「接口与编排」中调试两个只读 GET 接口，分别保存为 `orders` 和 `shipping`。在「任务编排」中添加查询，给第一步命名为 `order`，第二步的参数填 `$order`，即可引用第一步提取的运单号。

| 步骤 | 工具 | 参数 | 示例结果 |
| --- | --- | --- | --- |
| 1 · `order` | `orders` | `A1024` | `A233` |
| 2 · `shipping` | `shipping` | `$order` | 运输中，预计周三 17 点送达 |
| 最终回答 | Skydive | 核对订单与物流状态，用一句话告诉我预计到达时间。 | 订单 A1024 正在运输中，预计周三 17 点送达。 |

点击「运行编排」并确认。调试器将所选字段与指令合并后交给 Skydive 操作桌面，合计超出 700 字会停止。该页用于单次调试。可复用的流程请在「流程画布」使用数据节点选择已保存查询。

<details>
<summary>如何调试、保存和更新 GET 查询</summary>

1. 选择 HTTP 方法，填写 HTTPS 地址或本机回环 HTTP 地址。按行填写请求头，不要把密钥写进 URL。调试器支持 GET、POST、PUT、PATCH 和 DELETE，只有成功提取字段的 GET 可以保存为编排工具。
2. 以 `orders` 为例，将 `https://example.com/orders/{value}` 换成自己的接口地址。输入测试值 `A1024`，返回字段填 `data.code`，点「发送」核对响应内容和字段预览。
3. 点「保存查询」，再点「加入编排」。配置通过 Windows DPAPI 按当前用户保护。只保存允许共享的只读查询。
4. 切换调试和编排标签会保留输入，离开工作区会清空未保存的草稿。浏览器中的执行记录页只提供离线接口示例。

工具名和参数只接受字母、数字、下划线或短横线。仅保存只读查询。

</details>

## 接入方式

仅监听 `127.0.0.1`。从托盘复制本次地址和密钥，HTTP 和 WebSocket 均需请求头 `Authorization: Bearer <本次密钥>`。勿在 URL 中放密钥。每次成功触发都会生成新的运行编号，不要在超时后直接重发。

| 客户端 | 触发已开放任务 | 查询本次执行 |
| --- | --- | --- |
| HTTP | `POST /trigger`，JSON 请求体 `{"id":"<触发编号>"}` | `GET /tasks/<运行编号>` |
| WebSocket | 连接 `/ws`，发送 `{"type":"task.trigger","task":{"id":"<触发编号>"}}` | `{"type":"task.get","id":"<运行编号>"}` |
| MCP | `relay_trigger`，参数 `{"id":"<触发编号>"}` | `relay_get`，参数 `{"id":"<运行编号>"}` |

在「连接与设置」复制 MCP 配置。先调用 `relay_health` 检查状态。适配器通过当前 Windows 用户的本机会话连接，建议为触发操作开启人工确认。旧版任意文字提交接口已停用，请迁移为已保存任务。临时桌面指令可在本机使用 `relay.exe desktop`。

```powershell
.\relay.exe health
.\relay.exe trigger "<任务库复制的触发编号>"
.\relay.exe get "<上一步返回的运行编号>"
# 也可通过本机 PowerShell 调用 HTTP 并等待回执
.\Invoke-Relay.ps1 -Trigger "<触发编号>" -Wait
```

`review` 表示观察到 Skydive 结束，实际结果需人工核对。`verified` 仅表示满足预期窗口文字检查或本地流程已完成。桌面忙返回 409，服务暂停或不可用返回 503。每次只运行一个桌面任务。

## 执行记录和录像

「执行记录」展示最近 200 条任务的元数据。可按编号、来源、工具或步骤名搜索，组合「已核验」「需处理」「有录像」筛选。已核验的任务若有查询或录像异常，也会出现在「需处理」中。打开详情可以复制任务编号，点击列表中的播放图标或详情中的播放按钮可在控制台内回放 MP4。支持拖动进度、0.5 至 2 倍速、放大以及空格暂停和方向键前后跳转 5 秒。当前会话中尚未淘汰的回答可以复制，历史索引不保存回答正文。

中转接单后会尝试发送。看到「等待执行确认」表示已经操作发送控件，只有观察到官方客户端进入执行状态时才显示「Skydive 执行中」。若输入框仍留有文字，请先检查执行记录中的发送阶段和错误码，避免重复提交。

若提示 `enter_failed`，在「执行记录」打开对应条目，点击「复制发送诊断」。诊断包含状态、耗时、发送阶段、按键计数、错误码和进程权限信息，不含任务正文。Windows 返回 0/2 表示这次没有插入按键事件，1/2 表示可能已经触发，切勿直接重发。Win32 0 表示系统没有提供额外的错误码。仅当首轮没有送入任何按键、错误允许重试且仍能核对同一编辑框、指令与焦点时，才会尝试一次扫描码回车。

### .NET 10 工作进程测试

1. 将测试包完整解压到新目录。打开 DiveCue → 连接与设置 → 运行自检。此项无需 UAC，检查包内 x64 运行时、UI Automation 初始化和三次通信，不发按键。
   如果旧版报（6）或（0x80131506），请用 beta.4 重测。自检和会话都通过包内微软 `dotnet.exe` 加载固定的 `DiveCueWorker.dll`，无需安装系统 SDK。新版分别显示工作进程提前退出、等待连接超时（12）、等待首次回复超时（13）和后续回复超时（14）。
2. 确认没有等待任务，检查已启用的定时计划。若中转正在运行，先退出中转。点击「用 .NET 10 启动」，核对 UAC 中的 `net10\dotnet.exe` 及同目录下的 `DiveCueWorker.dll` 参数。启动后「派发进程」应显示 .NET 10 和 PID。
3. 先做下方记事本对照。确认换行后，再派发一条无副作用的计算器任务。执行记录与复制诊断会标注 `workerRuntime`。检查 `sender` 与工作进程 PID 是否一致。
4. 该选择仅在本次中转会话生效，包括任务库、定时和外部触发的任务。退出中转后从概览启动仍使用 .NET Framework。两条路径共用 SendInput 与防重复提交检查。没有虚拟键盘驱动，通信通过不能证明自动发送成功。

**本机回车诊断**  保持中转就绪，打开 Skydive 输入框和一个普通权限的空白 Windows 经典记事本。在「连接与设置 → 运行诊断 → 记事本对照」确认后，15 秒内切到空白编辑区，松开键鼠。工作进程只尝试一次回车并核对换行，不录屏、不保存文件、不向 Skydive 发送消息。多个窗口、已有内容或不支持的编辑器会停止检查。请在执行记录查看或复制诊断。

- `workerPid` 来自启动时核对过的工作进程，`processInfo.sender` 在调用 SendInput 时采集。检查 `workerPidMatch` 和 `tokenElevation`，并比较工作进程、记事本与可见 Skydive 的 `integrityRid` 和 `tokenUIAccess`。缺失或 null 表示未取得对应信息。单独的 Win32 0 无法确定拦截原因。
- 控制台派发时自动发送。写入后如 Windows 确认未插入任何按键，DiveCue 会复查同一编辑框、焦点和指令全文。确认清空后记录 `draft_removed`，保留原失败信息并暂停派发。部分送达或结果不确定时保留草稿，避免重复提交。

从托盘打开「执行记录与回放」可搜索、查看时间线、变速播放和另存 MP4。退出应用后可打开 `%LOCALAPPDATA%\SkydiveRelay\history\index.html` 查看本地快照。

> [!WARNING]
> 视频为未加密的本地 MP4，不录音。桌面录屏会包含所有显示器上的可见窗口和通知，即使任务范围选了仅 Edge。请先收起敏感内容，登录或输入密码前停止录屏。

默认录屏关闭时，可以在「新建任务」、流程画布或接口编排中单独勾选录屏。保存后，标有「独立录屏」的任务每次运行都会录制。可以编辑任务取消勾选，或在托盘点「停止本次录屏」保留已录片段并继续执行。任务结束后进入「执行记录 → 有录像 → 播放桌面录像」。草稿检查与清理不录屏。

桌面录像从派发前开始，到收到回执或提前停录为止。多屏等比缩放至 1920 × 1080，目标 5 帧/秒，黄圈跟踪 Skydive 的虚拟指针。无法判定指针位置时隐藏黄圈，避免标错远程用户的鼠标。最长录制 3 分钟。锁屏、远程连接变化、受保护窗口或安全桌面可能导致黑屏或提前结束。录像不能证明任务成功。

「新任务默认录屏」适用于跟随默认设置的任务，旧任务保持原来的行为。定时和外部触发沿用任务库中保存的选项，外部调用方无法覆盖。

<details>
<summary>保留期限、异常处理和历史兼容性</summary>

启动时取得本地存档的独占写入权。其他实例不会恢复或覆盖当前会话。若无法打开存档，服务会在弹出 UAC 前停止启动。运行期间存档写入失败会暂停新派发，健康接口返回 history=error。已执行的任务保留其实际状态，historyError 标记写入异常。检查磁盘和目录权限后在托盘恢复，只有存档重新写入成功才继续处理队列。录像编码失败单独标记 recording=failed，不会重发已完成任务。

已登记的录像按策略保留 30 天，总量上限为 1 GiB，优先保留新录像。启动、保存和每小时执行清理。超过 200 条记录后，旧记录和相关录像会轮换。接口去重使用独立的 256 条进程内缓存。异常退出或文件占用可能留下未关联的录像。

托盘菜单提供状态、点击复制地址、复制本次访问密钥、暂停或恢复派发、退出中转。暂停时保留队列，让当前任务完成，拒绝新任务。选择「完成当前任务后退出」会拒绝新任务、取消排队，等待已经派发的桌面任务返回回执和录像后再结束。编排仍在查询时，等当前请求结束，跳过剩余步骤和桌面派发。意外终止进程时已发送的操作仍可能继续。要立即中止已发送的操作，请使用官方 Skydive 的停止按钮。

- 桌面管理命令通过当前用户的独立会话凭据校验。提交任务使用的 Bearer 密钥不能单独访问管理接口。存档短暂占用仅重试文件替换，持续失败保持暂停。修复后点击恢复派发。不会自动重放任务。

</details>

## 构建和验证

在 Windows x64 上使用 PowerShell 7、Node.js 24 x64、.NET Framework 4.8 和 Flutter 3.47.8。Visual Studio 需安装「使用 C++ 的桌面开发」及 Windows SDK。录像使用 Windows Media Foundation。普通用户使用便携包时无需安装开发工具。

从仓库根目录执行以下命令。构建会从 Windows 自带的 UI Automation 类型库生成互操作程序集，编译原生组件，并构建 Flutter 控制台。所需桥接源码和上游许可证已包含在仓库内。

```powershell
npm.cmd ci --ignore-scripts
.\build.ps1
.\build\bin\DiveCue.exe
```

`build.ps1 -SkipConsole` 仅编译 Windows 组件。已有 Flutter 依赖缓存时可使用 `-Offline`。开发版从仓库加载中转脚本，移动源码后需重新构建。若要发给其他用户，请使用便携包。

### 离线测试

以下测试使用模拟回执或本机回环接口，不向真实 Skydive 派发任务。查询测试使用 Windows 当前用户的数据保护功能。录像测试需要已构建的原生组件、普通权限的交互会话和可用的 H.264 编码器。

```powershell
npm.cmd test
npm.cmd run verify
.\scripts\test-launcher.ps1
.\scripts\test-queries.ps1
.\scripts\test-video.ps1
# 需要 FFmpeg，短暂显示测试色块，仅录制色块区域并解码核对
.\scripts\test-desktop-video.ps1 -FFmpeg ffmpeg.exe
Push-Location console
flutter analyze --no-pub
flutter test --no-pub
Pop-Location
```

在 Windows 机器上设置环境变量 `RELAY_PREVIEW` 为已存在目录中的 PNG 绝对路径，可额外渲染示例界面和分享封面。此项需要微软雅黑、Segoe UI 和 Consolas 字体。示例数据与真实任务记录无关。

隔离验证使用 `scripts/test-video.ps1` 启动临时回环接口和离屏窗口，模拟点 Query API、填写、核验，编码视频。该测试不启动 Skydive，也不能替代真实客户端的点击验收。

### 打包

构建本次预发布版需要 Windows x64 .NET 10 SDK。用 `.\build.ps1 -WithNet10` 编译，再用 `.\package-release.ps1 -WithNet10` 打包。脚本仅随包复制运行时和许可文件，用户无需另装 SDK。以下默认命令保留原有单运行时便携包。

```powershell
.\package-release.ps1
```

先完成依赖安装和完整构建。发布脚本从锁文件离线安装运行依赖，按清单打包，并将 ZIP 解压到另一位置检查模块和路径。仅分发 `dist/DiveCue-win-x64.zip`。请勿分发开发用的 `build/`，其中包含本机路径和测试文件。

### 实机验收

先用一条无写入的计算器任务核对桌面派发、执行记录与回放。应用更新后从托盘正常退出原服务再启动新版。请勿在 CI 中执行实机验收。

## 源码结构

| 路径 | 内容 |
| --- | --- |
| `console/` | Flutter 桌面控制台、调试器与任务编排界面 |
| `relay/` | 中转服务、队列、HTTP、WebSocket、MCP、历史记录 |
| `native/` | Windows 托盘、桌面桥接、查询工具及视频编码 |
| `scripts/`、`test/` | 构建辅助脚本及隔离测试 |
| `third_party/` | Windows 桥接源码子集和原许可证 |

安全注意事项见 [SECURITY.md](SECURITY.md)。

## 许可证

DiveCue 采用 [MIT License](LICENSE)。第三方组件保留各自的许可证和版权声明，详见 [THIRD_PARTY.md](THIRD_PARTY.md)。
