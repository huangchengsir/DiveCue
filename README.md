<p align="center">
  <img src="console/brand.png" width="76" alt="">
</p>

<h1 align="center">DiveCue</h1>

<p align="center">
  <strong>Call Skydive from your code.</strong><br>
  通过 HTTP、WebSocket 或 MCP 派发任务，按编号取回回答。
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

![DiveCue 演示，从调试订单接口、串联物流查询到查看 Skydive 回执](docs/media/workflow.gif)

<p align="center">
  <em>演示用模拟订单 A1024 查询物流，再生成一句预计送达时间的回复。</em>
</p>

**DiveCue 是 Windows x64 上的非官方 Skydive 本地中转工具。** 让脚本或 AI 客户端提交文字任务，桌面端依次执行。每个任务都有独立编号，可查询进度、复制回答，也可回放任务面板。

客服收到“我的包裹什么时候到？”时，只需提供订单号。DiveCue 先查出运单号，用它查询物流，再请 Skydive 根据返回字段拟一条回复。你可以在 Flutter 控制台调通这套流程，再交给程序调用。

> [!IMPORTANT]
> 需要已登录、可交互的官方 Skydive。它会使用在线服务和前台键鼠，执行前请收起敏感窗口。DiveCue 仅监听本机回环地址，请只接入可信程序。远程桌面环境可能受图形捕获限制。

## 快速开始

1. **打开控制台。** 解压完整的 `DiveCue-win-x64.zip`，以普通用户身份打开 `DiveCue.exe`。只有源码时，先按[构建说明](#构建和验证)生成程序。
2. **启动服务。** 确认 Skydive 输入框没有草稿，点击「启动服务」，核对 `RelayCheck.exe` 路径后确认 UAC。同一工作进程可以连续执行多条任务，重启服务时需再次确认。
3. **发送第一条任务。** 在「概览」中点击「新建任务」，输入文字并确认派发。保持桌面解锁，暂时留出键鼠，在「执行记录」里查看结果。

如果旧版弹出「请使用普通用户启动中转」，请检查 `DiveCue.exe` 和 `SkydiveRelay.exe` 的「属性 → 兼容性」，取消「以管理员身份运行此程序」，再从文件资源管理器双击打开。新版启动器检测到管理员权限时会尝试以当前用户的普通权限重新启动一次。若系统策略阻止降权，启动器会停止并提示原因。仅在主动启动服务时确认 `RelayCheck.exe` 的 UAC 请求。

也可以在便携包目录打开 PowerShell，运行下面的命令。第一行只检查服务，第二行会向 Skydive 提交真实任务并等待回答。

```powershell
.\relay.exe health
.\relay.exe ask "请写一句发给客户的物流通知。包裹已发货，预计周三 17 点送达。"
```

<details>
<summary>运行环境、托盘和版本升级</summary>

便携包自带 Node.js、运行依赖和编码器，需要 Windows .NET Framework 4.8 和 Media Foundation。使用便携包无需安装 Visual Studio。当前测试包未签名。

- 关闭控制台后，服务仍在托盘运行。左键打开控制台，右键暂停或恢复派发、复制连接信息、打开工具或退出。登录自启默认关闭。
- 托盘绿点表示就绪，蓝色播放标记表示执行中，黄色表示暂停，红色感叹号表示异常。
- 升级前先从旧托盘退出。移动安装目录前先关闭旧位置的自启设置。`SkydiveRelay.exe` 保留给原有启动脚本和自启项。
- 只想调试接口时，可单独打开 `RelayTools.exe`，无需启动中转或管理员权限。调试请求会真实发送。

</details>

### 桌面执行（实验功能）

在「新建任务」中选择「桌面执行」。默认让 Skydive 按自然语言打开、选择或切换应用，无需预先打开 Edge。DiveCue 不设置应用白名单。实际能否操作取决于 Skydive、Windows 权限和目标应用。旧版服务仅提供 Edge 模式，升级时请退出旧托盘并启动新版。

启动服务时核对 `RelayCheck.exe` 并完成一次 UAC。保持 Skydive 输入框为空。每条指令限单行 700 字符，立即占用桌面，最长等待 120 秒。桌面任务与其他任务互斥。请在场监督，遇到登录和验证码时手动接管。应用范围由指令约束，无法隔离系统桌面。

也可以在 PowerShell 中通过本机控制通道提交。每项新任务用独立编号。DiveCue 只在发送前失败、仍聚焦同一输入框、确认本次刚写入的指令逐字匹配时尝试清理。已有草稿、失焦或发送情况不确定时会保留内容。未确认上次任务状态前切勿再次提交。

```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$id = [guid]::NewGuid().ToString('N')
@{id=$id; action='desktop'; app='auto'; prompt='打开计算器计算 125 乘 36，把结果写到记事本的新标签页，不要保存。'} | ConvertTo-Json -Compress | .\relay.exe desktop
.\relay.exe get $id
```

省略 `app` 或选择 `auto` 时，Skydive 自行选择应用。观察到执行结束后回执为 `review`，请在目标应用核对实际结果。DiveCue 不会扫描所有应用查找预期文字。桌面录屏默认关闭。普通任务密钥、WebSocket 和 MCP 不能提交桌面操作。

如需兼容旧任务，选择「仅 Edge」或传入 `app='msedge'`，保持一个可见的 Edge 窗口。仅此模式可选填 `expected`，限 160 字符，匹配新增的可见窗口元素完整名称或值。开始前已存在相同文字会拒绝派发。即使 `verified` 也只证明出现了该文字。超时或结果异常时暂停，先查看实际结果再恢复。

#### 在真实输入框验证自动清理

保持 Skydive 空输入框可用。下面的自检会写入随机标记，在发送前取消并再次读取输入框。查询结果中应同时看到 `bridgeState=draft_cleaned`、`verified=true` 和 `submitted=false`。自检不会调用模型。已有草稿会阻止自检。

```powershell
$id = [guid]::NewGuid().ToString('N')
@{id=$id; action='desktop'; app='auto'; probe='draft'} | ConvertTo-Json -Compress | .\relay.exe desktop
.\relay.exe get $id
```

#### 清理上次运行遗留的草稿

仅当上次任务的 `attempted` 和 `submitted` 都为 `false`，并且保留了原始指令时，才使用本机管理通道的 `recover`。将原任务的 `prompt` 原样传入，保留标点和空格，无需添加 DiveCue 的英文前缀。普通任务不会自动清除已有草稿。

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

点击控制台顶部的「流程画布」，也可以从「新建任务 → 多步骤任务」进入。先点「本地预演」，在示例中填入 `9` 会走加急分支，改成 `6` 则走常规分支。预演只使用填写的模拟回答，不调用 Skydive。点工具栏上的新建图标可以从空白流程开始。

- 选择「新建流程或载入示例 → 七节点示例」可测试两层判断和分支汇合。预演时填 `21` 走翻倍，`24` 走加五，`12` 走减三。汇合节点引用起点的回答并加一百。真实运行前可将起点问题中的乘数从 7 改为 8 或 4。
- 桌面会话断开时，流程在下一次派发前停止。请重新连接同一会话并核对历史，避免重复执行已完成的步骤。
- 选择节点后添加问答、条件或桌面操作。空闲出口会自动连接，也可从输出圆点拖线到目标，或在右侧更改去向。拖动卡片重新排布，滚轮缩放，空白处平移。「自动布局」按依赖层级整理画布。
- 每个条件可组合 1 至 8 条规则，支持全部满足或任一满足。文字去除首尾空白后比较，可区分大小写。数值比较要求回答和比较值均为有限数字，无法解析时停止。每条路径可以结束、嵌套判断或汇合。
- 流程从文字问答开始，最多 24 个节点。只能引用所有上游路径都经过的问答。带入回答的文字问题合计最多 500 字。桌面指令必须预先填写并确认，不能自动插入模型输出，执行后停下核对。
- 「运行流程」才会实际派发。每个已派发任务单独记录，判断在本地完成。停止后续步骤不会打断当前操作。回执不明、核验失败或服务忙时停止，不自动重发。运行时请保持画布打开。返回控制台再打开画布可继续编辑，关闭控制台会清除草稿。不支持循环或并行。

### 接口查询编排

在「接口与编排」中调试两个只读 GET 接口，分别保存为 `orders` 和 `shipping`。在「任务编排」中添加查询，给第一步命名为 `order`，第二步的参数填 `$order`，即可引用第一步提取的运单号。

| 步骤 | 工具 | 参数 | 示例结果 |
| --- | --- | --- | --- |
| 1 · `order` | `orders` | `A1024` | `A233` |
| 2 · `shipping` | `shipping` | `$order` | 运输中，预计周三 17 点送达 |
| 最终回答 | Skydive | 核对订单与物流状态，用一句话告诉我预计到达时间。 | 订单 A1024 正在运输中，预计周三 17 点送达。 |

点击「运行编排」并确认。编排页会显示每一步的耗时和最终回答。队列已满或工具配置变化时，页面会说明原因，修正后可手动提交。没有收到回执时，先点「按原编号查询」，避免重复派发。「停止跟踪」仅结束本页跟踪，原任务仍可能执行。`verified` 表示任务窗口和工作进程回执匹配，回答内容仍需自行核实。

<details>
<summary>如何调试、保存和更新 GET 查询</summary>

1. 选择 HTTP 方法，填写 HTTPS 地址或本机回环 HTTP 地址。按行填写请求头，不要把密钥写进 URL。调试器支持 GET、POST、PUT、PATCH 和 DELETE，只有成功提取字段的 GET 可以保存为编排工具。
2. 以 `orders` 为例，将 `https://example.com/orders/{value}` 换成自己的接口地址。输入测试值 `A1024`，返回字段填 `data.code`，点「发送」核对响应内容和字段预览。
3. 点「保存查询」，再点「加入编排」。配置通过 Windows DPAPI 按当前用户保护。持有本机访问密钥的程序可用其他参数调用保存的工具，只保存允许共享的只读查询。
4. 切换调试和编排标签会保留输入，离开工作区会清空未保存的草稿。浏览器中的执行记录页只提供离线接口示例。

单次 Query API 模式限一个查询。工具名为 1 至 32 位小写字母、数字、下划线或短横线，以字母开头。value 为 1 至 64 位英文字母、数字、下划线或短横线。仅替换模板中的路径或查询参数，不允许动态主机或重定向。提取的 JSON 标量最长 240 字符。配置中不要保存有副作用的 GET。模型可看到提取值和前台桌面，先关闭含有敏感信息的窗口。

派发前会核对保存的工具版本。无可用配置时返回 422。调试器确认后配置已变更时返回 409。已排队的任务如果在派发前发现工具被替换或删除，会取消并记录 tool_changed 和 submitted=false。已经派发的任务在点击 Query API 时还会再核对一次，版本不同会阻止业务请求。检查历史记录后再决定是否重新提交。相同 ID 的重复请求仍返回原回执。

</details>

<details>
<summary>展开查看请求 JSON、条件执行和失败处理</summary>

下面的请求增加了第三个工具 `tracking`。只有 `status` 返回「运输中」时才查询预计到达时间，查询失败时仍用已有数据拟稿。使用前需保存示例中的三个查询。

HTTP 直接提交到 `POST /tasks`。WebSocket 将对象放进 `task.submit` 的 `task` 字段。MCP 调用 `relay_submit` 时去掉 `action`。单次请求上限 4096 字节，`steps` 与单工具参数 `tool`、`value` 互斥。

```json
{
  "id": "delivery-01", "action": "ask", "record": false,
  "steps": [
    {"name":"parcel","tool":"orders","value":"A1024"},
    {"name":"status","tool":"shipping","value":"$parcel"},
    {"name":"eta","tool":"tracking","value":"$parcel","when":{"step":"status","equals":"运输中"},"onError":"continue"}
  ],
  "prompt": "根据查询结果拟一条物流回复，缺少到达时间就明确说明。"
}
```

- 步骤名与工具名格式相同。步骤名必须唯一，`$步骤名` 只能引用前序步骤。传给下一接口的值仍须满足 value 限制。when 按字符串精确比较，条件未满足会跳过。只将每步选定的标量值作为数据展示给 Skydive。
- 默认查询失败即停止本任务，不派发桌面操作。可对非必要步骤指定 onError 为 continue。配置版本变化或没有可用数据时始终停止。每次查询最多等待约 15 秒。中转进程在普通权限下串行执行查询，提权进程只接收固定操作类型和随机编号。
- 查询进度可通过 GET /tasks/{id} 的 steps、WebSocket 的 task.step 及执行时间线查看。记录里有步骤名、工具名、耗时、结果与错误码，请勿将隐私信息写进名称。单接口任务的事件为 task.tool。
- 当前最后一步为 Skydive 面板内文字回答。核验只验证窗口回执流程。不会自动操作 Excel 或其他软件，也不能保证生成内容准确。尽量选用短字段，滚动区域内的内容可能没有被完整读取。

</details>

## 接入方式

三种入口共用同一队列和任务编号。每个新任务使用唯一 ID。请求中断时，请保留原编号查询。

可通过 HTTP `GET /health`、WebSocket `{"type":"health.get"}` 返回的 `health` 字段或 MCP `relay_health` 检查 `accepting`。未检测到进程时新任务返回 `skydive_missing`，检测异常时返回 `skydive_unknown`，HTTP 和 WebSocket 的错误码为 503。已有编号仍能查询。

| 使用场景 | 提交任务 | 取回结果 |
| --- | --- | --- |
| [HTTP](#http) · 本机脚本、服务 | `POST /tasks` | `GET /tasks/{id}` |
| [WebSocket](#websocket) · 实时展示进度 | `task.submit` | `task.step`、`task.verified` 等事件 |
| [MCP](#mcp) · AI 客户端 | `relay_submit` | `relay_get` |

### MCP

打开「连接与设置」中的「MCP · stdio」，点击「复制配置」，将配置粘贴到 AI 客户端。先调用 `relay_health` 检查服务，再用 `relay_submit` 派发任务。建议为派发操作开启人工确认。

适配器通过 `relay.exe` 读取当前用户的本机会话，无需在客户端保存访问密钥，也不会主动启动服务。

<details>
<summary>手动配置 MCP 和工具参数</summary>

以下假设便携包解压到 `C:\Apps\DiveCue`。源码模式下把 `command` 换成本机 Node.js 的路径，把 `args` 中的脚本换成仓库里的 `relay/mcp.mjs` 绝对路径。

```json
{
  "mcpServers": {
    "divecue": {
      "command": "C:\\Apps\\DiveCue\\node.exe",
      "args": ["C:\\Apps\\DiveCue\\mcp.mjs"]
    }
  }
}
```

| 工具 | 参数 | 用途 |
|---|---|---|
| relay_health | `{}` | 检查本机服务和队列 |
| `relay_submit` | `{"id":"daily-01","prompt":"用一句话概括本周修复 7 个缺陷的进展。"}` | 发起一次文字任务，需要使用前台桌面和在线服务 |
| `relay_get` | `{"id":"daily-01"}` | 查询进度或文字结果 |

MCP 调用失败时查看 structuredContent.error 中的 code、stage、retryable、message 和可用的 HTTP status。offline 表示连接不可用，id_conflict 表示编号参数冲突，queue_full 表示排队已满。结果未知时先用原编号查询。业务查询错误在回执的 toolError 或 steps[].error 中查看。

</details>

### HTTP

在解压目录或仓库根目录打开 PowerShell 7。下面的脚本读取本机会话，提交请求并立即查询一次。若任务还在排队或执行，再运行最后一行即可。

```powershell
$cli = '.\Invoke-Relay.ps1'
$s = & $cli -Connection
$id = [guid]::NewGuid().ToString('N')
$json = @{id=$id; action='ask'; record=$false; prompt='请给咖啡店起三个中文名字。'} | ConvertTo-Json -Compress
Invoke-RestMethod -Uri "$($s.Url)/tasks" -Headers $s.Headers -Method Post `
  -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json))
& $cli -Get $id
```

| 请求 | 结果 |
|---|---|
| GET /health | state 为 starting、ready、paused、draining 或 stopped。accepting 表示能否接收任务，skydiveStatus 为 running、missing 或 unknown。requests 为 UAC 请求次数，round 为已派发次数，active 为当前任务编号，queued 为等待数 |
| POST /tasks | 成功入队 202。相同 ID 和参数返回已有结果 200，参数冲突 409 |
| GET /tasks/{id} | 返回 queued、running、verified、unverified 或 cancelled。未知或已淘汰的任务返回 404 |

<details>
<summary>认证、请求格式、错误码和重试规则</summary>

服务仅监听 127.0.0.1 的随机端口，每次启动随机生成新的 256 位密钥。托盘进程使用 Windows DPAPI 按当前用户保护 `%LOCALAPPDATA%\SkydiveRelay\session-<会话编号>.bin`。同一用户的其他本地程序也可能访问该密钥，请只接入可信程序。避免转发端口、共享密钥或将其粘贴到日志。

也可以直接执行 `& $cli -Prompt '请给咖啡店起三个中文名字。' -Wait`。本机其他平台可调用 CLI 子进程，或按如下协议对接。每次请求携带 `Authorization: Bearer <key>`，不接受带有 Origin 的浏览器请求。请求头 Host 必须与监听地址和端口一致。POST 使用 UTF-8 的 application/json 和 Content-Length，上限 4096 字节。

自定义文字任务的请求示例

```json
{"id":"daily-01","action":"ask","prompt":"将这段记录概括成一句简短的周报，保留数字。修复了 7 个缺陷，新增了 12 项自动化测试，尚有 2 项待复核。"}
```

完成后查询得到的主要字段

```json
{"id":"daily-01","action":"ask","state":"verified","verified":true,"source":"window","text":"本周修复了7个缺陷，新增12项自动化测试，尚有2项待复核。"}
```

- id 为 1 至 40 个字母、数字、下划线或短横线。每次新任务使用唯一 ID。服务在内存保存最近 256 条接口结果，旧记录淘汰或重启后不再去重。队列最多等待 24 条，满时返回 429。未就绪或暂停返回 503，未授权返回 401。
- ask 接受最多 500 个 UTF-16 代码单元，允许换行和制表符。结果最多 1500 个代码单元。普通权限程序将问题显示在窗口。提权进程只收到固定操作类型和随机编号，通过上游桥接向 Skydive 提交固定指令。实际回答由 Skydive 写入 Answer 框并点击 Verify。长问题需要屏幕可读，超出可见区域时准确性可能下降。
- 支持自定义文字问答、改写、摘要和结构化输出。当前没有开放跨应用桌面操作、系统命令或读取官方聊天原文。指令约束无法提供操作系统级隔离，请使用可信输入。verified 证明收到匹配的窗口和工作进程回执，语义正确性需调用方核实。
- 单条 ask 的桥接超时为 120 秒。未核验时不自动重发，取消后续等待任务并暂停。先查询 bridgeState 和 submitted，检查面板后从托盘恢复。关闭窗口或工作进程意外退出时请先确认任务状态再重新启动。
- 兼容 `fill` 的六位数字 code、`add` 的整数 a 和 b（各 100000 至 499999）、`write` 的小写英文单词 word（2 至 24 个字母）和 `brief` 的 feature（sync、search、export）及 passed、failed（各 1 至 99）。

单次查询也可用下面的请求通过 HTTP 或 WebSocket 提交，MCP 的 relay_submit 接受相同的 id、prompt、tool、value。任务执行时，Skydive 需在指定窗口点一次 Query API，读取 Data 后填入回答并点击 Verify。只有在接口返回有效值后才允许提交结果。查询失败不自动重试。

```json
{"id":"order-01","action":"ask","tool":"orders","value":"A1024","prompt":"查询这笔订单的物流状态，拟一句给客户的回复。"}
```

</details>

### WebSocket

与 HTTP 共用端口。将本次地址的 http 改为 ws，再追加 /ws。握手传递同一个 Authorization 头。使用能设置请求头的本机客户端，禁止将密钥写入 URL。在已安装依赖的目录用 Node.js 运行以下示例，RELAY_URL 和 RELAY_KEY 由当前进程安全注入，切勿提交真实值。

<details>
<summary>查看 Node.js 订阅示例和断线恢复方式</summary>

```js
import WebSocket from 'ws';
import { randomUUID } from 'node:crypto';
const ws = new WebSocket(process.env.RELAY_URL.replace('http:', 'ws:') + '/ws', {
  headers: { Authorization: 'Bearer ' + process.env.RELAY_KEY }
});
const id = randomUUID();
ws.on('open', () => ws.send(JSON.stringify({
  type: 'task.submit', task: { id, action: 'ask', prompt: '用一句话介绍 DiveCue。' }
})));
ws.on('message', raw => {
  const e = JSON.parse(raw);
  console.log(e);
  if (['error', 'task.verified', 'task.cancelled', 'task.unverified'].includes(e.type)) ws.close();
});
ws.on('error', err => console.error(err.message));
```

每条连接从 `seq=1` 计数，只推送该连接提交或查询的任务。提交后收到 task.queued、task.running 和最终状态，任务内容在 task 字段。断线不会取消已提交任务。重连发送 `{"type":"task.get","id":"原编号"}` 获取当前快照并订阅后续事件，不回放旧事件。每帧上限为 4608 字节，服务至多接受 16 条连接。错误示例为 `{"type":"error","code":409,"id":"demo-01","seq":2}`。

</details>

## 执行记录和录像

「执行记录」展示最近 200 条任务的元数据。可按编号、来源、工具或步骤名搜索，组合「已核验」「需处理」「有录像」筛选。已核验的任务若有查询或录像异常，也会出现在「需处理」中。打开详情可以复制任务编号，点击列表中的播放图标或详情中的播放按钮可在控制台内回放 MP4。支持拖动进度、0.5 至 2 倍速、放大以及空格暂停和方向键前后跳转 5 秒。当前会话中尚未淘汰的回答可以复制，历史索引不保存回答正文。

从托盘打开「执行记录与回放」可搜索、查看时间线、变速播放和另存 MP4。退出应用后可打开 `%LOCALAPPDATA%\SkydiveRelay\history\index.html` 查看本地快照。

> [!WARNING]
> 视频为未加密的本地 MP4，不录音。面板录像只包含任务面板，可见问题、返回字段和回答。桌面录屏会包含所有显示器上的可见窗口和通知，即使任务范围选了仅 Edge。请先收起敏感内容，登录或输入密码前停止录屏。

在「偏好设置 → 桌面录屏」或托盘「录制桌面任务」开启一次，后续桌面任务会自动录屏。可在「新建任务 → 桌面执行」取消本次录制，或在托盘点「停止本次录屏」保留已录片段并继续执行。任务结束后进入「执行记录 → 有录像 → 播放桌面录像」。草稿检查与清理不录屏。

桌面录像从派发前开始，到收到回执或提前停录为止。多屏等比缩放至 1920 × 1080，目标 5 帧/秒，黄圈跟踪 Skydive 的虚拟指针。无法判定指针位置时隐藏黄圈，避免标错远程用户的鼠标。最长录制 3 分钟。锁屏、远程连接变化、受保护窗口或安全桌面可能导致黑屏或提前结束。录像不能证明任务成功。

控制台的编排页默认不录制本次任务。HTTP、WebSocket 和 MCP 请求可传 `"record": false` 单次关闭录像，省略时跟随托盘设置。请求无法强制开启录像。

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

<details>
<summary>开发版 CLI 与托盘操作</summary>

1. 打开已设置好的官方 Skydive，保持面板可用、输入框无草稿。关闭敏感窗口。Skydive 会使用前台桌面和在线服务。
2. 已构建时双击本目录的 `start-tray.cmd` 或源码构建目录 `build/bin/DiveCue.exe`，用普通用户启动。核对 UAC 窗口的可执行文件路径。已有实例时启动器直接返回。
3. 在仓库根目录运行下面的命令。任务运行期间保持桌面解锁，避免操作键鼠。结果窗口会在任务结束后隐藏。

```powershell
.\build\bin\relay.exe health
.\build\bin\relay.exe ask "把这段记录改成一句周报，今天上线了搜索功能，修复了两个问题。"
.\build\bin\relay.exe submit "给 DiveCue 写一句简短的欢迎语。"
.\build\bin\relay.exe get "<submit 返回的 id>"
```

`ask` 最多等待 5 分钟，任务编号写入标准错误，JSON 写入标准输出。等待结束后仍为 queued 或 running 时用 get 查询，避免重复提交。`submit` 直接返回编号。命令行参数可能出现在本机历史记录中，敏感信息请勿提交。

</details>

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

```powershell
.\package-release.ps1
```

先完成依赖安装和完整构建。发布脚本从锁文件离线安装运行依赖，按清单打包，并将 ZIP 解压到另一位置检查模块和路径。仅分发 `dist/DiveCue-win-x64.zip`。请勿分发开发用的 `build/`，其中包含本机路径和测试文件。

### 实机验收

使用独立测试会话，先退出已有的 DiveCue 托盘实例。执行 `node test/verify.mjs --live` 或 `node test/verify.mjs --text` 会向真实 Skydive 发送测试任务并请求 UAC。请先收起敏感窗口，测试时留出键鼠。可选的 `--save-log` 将输入和输出保留在本机 `build/logs/` 下。切勿在 CI 中执行实机验收。

v0.2.1 曾在本机用模拟物流接口验证官方 Skydive 连续执行两条任务，WebSocket 提交的任务先执行，MCP 提交的任务随后自动接续。两次均取得窗口回执和录像，期间未重复请求 UAC。这个样例没有覆盖其他设备、真实业务系统或长时间运行。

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
