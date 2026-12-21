# <img src="console/brand.png" width="38" alt=""> DiveCue

**让脚本和 AI 调用 Skydive，按任务编号取回结果。**

Send a task to Skydive from HTTP, WebSocket or MCP. Get a result, a timeline and an optional recording.

DiveCue 是 Windows 上的非官方本地中转工具。你可以在 Flutter 控制台调试接口，把几个只读查询串成任务，再从脚本或 AI 客户端发起执行。应用按编号返回结果，保留步骤耗时和执行状态。

| 你想做什么 | 入口 |
| --- | --- |
| 在界面里试跑 | 打开 `DiveCue.exe`，选择「接口与编排」 |
| 程序提交任务 | HTTP `POST /tasks`，WebSocket `/ws` |
| 让 AI 调用桌面 | MCP `relay_submit`、`relay_get`、`relay_health` |
| 查一次执行的结果 | 在「执行记录」查看回执和已录制的任务面板 |

仅限本机可信调用端。桌面执行需要已登录且可交互的 Skydive，运行时会使用前台键鼠。远程桌面环境可能受图形捕获限制。请先收起敏感内容。

HTTP、WebSocket、MCP 均通过本机官方 Skydive 回执验证。v0.2.1 使用模拟物流接口实测 WebSocket 先执行、MCP 排队后自动接续，两条回答和录像均已核对存档，期间没有额外 UAC。该样例不覆盖其他设备、真实业务系统或长时间运行。

在普通权限的 Windows 交互桌面运行。启动时由用户确认一次 RelayCheck.exe 的 UAC，同一工作进程持续串行处理 HTTP 任务，空闲时只留托盘图标。重启服务需再次确认。没有累计三条上限，不注册系统服务。登录自启默认关闭，可在控制台为当前用户单独开启。

[构建源码](#构建和验证) · [接入 MCP](#ai-客户端与-mcp) · [WebSocket](#websocket)

## Windows x64 便携包

将整个 DiveCue-win-x64.zip 解压到自己管理的本机目录。用普通用户打开 `DiveCue.exe` 进入控制台。保留的 `SkydiveRelay.exe` 兼容原有启动脚本与自启项。确认官方 Skydive 已就绪，点「启动服务」并确认本次 UAC。发行包自带 Node、JS 依赖和编码器，依赖 Windows .NET Framework 4.x 与 Media Foundation。无须安装 Visual Studio。此测试包未签名。

单独打开 RelayTools.exe 可调试接口，不会启动中转。派发桌面任务之前请先打开托盘程序。命令行在解压目录执行 `./relay.exe health`，MCP 的 command 和 args 分别填包内 node.exe 与 mcp.mjs 的绝对路径。开发源码模式见后文。

## 控制台与托盘

- 左键托盘图标打开控制台，右键查看队列、暂停或恢复派发、打开查询工具、复制连接信息及退出。绿点表示就绪，蓝色播放标记表示执行中，黄色暂停和红色感叹号分别表示暂停、异常。
- 关闭控制台不会退出托盘。重新打开控制台可查看状态、发起文字任务、置顶或取消排队任务。队列操作按任务编号和记录键校验，仅影响未开始的任务。使用「连接与设置」检查服务、进程和存档，复制 MCP 配置、设置录像及自启或退出服务。
- 旧服务只支持只读状态。升级请先用旧托盘的退出菜单结束旧版，再打开新版控制台并启动。便携包移动前请先在旧位置关闭自启。
- 桌面管理命令通过当前用户的独立会话凭据校验。提交任务使用的 Bearer 密钥不能单独访问管理接口。存档短暂占用仅重试文件替换，持续失败保持暂停；修复后点击恢复派发。不会自动重放任务。
- 记录页可查看最近 200 条记录。当前会话中尚未淘汰的文字回答可从详情中复制。录像仅录制任务面板。

## 用业务接口辅助任务

v0.3.0 起，在 Flutter 控制台打开「接口与编排」，或从托盘进入「接口调试与工具配置」。双击发行包中的 `RelayTools.exe` 可单独打开同一个 Flutter 工作区。切换「接口调试」和「任务编排」会保留本次输入，离开工作区会清空未保存的草稿。动效跟随系统的减少动画设置。调试器本身不启动中转，不需要管理员权限。浏览器中的执行记录页只带离线接口样例。

1. 选择 GET、POST、PUT、PATCH 或 DELETE，填写 HTTPS 地址或本机回环 HTTP 地址。按行填写请求头。请求正文仅在非 GET 请求使用。调试请求会真实发送，可能改变业务数据。不要在 URL 中写入密钥。
2. 为只读查询设置工具名，例如 orders。URL 示例为 `https://example.com/orders/{value}`，替换为自己的接口。设置测试值 A1024，返回字段填 `data.status`。点击发送，核对状态码、耗时、完整响应及提取出来的值。
3. 仅可保存成功取得字段的 GET 查询。保存配置后，按名称读取或删除。配置由当前用户的 Windows DPAPI 保护。持有本机访问密钥的程序可以对已保存工具使用其他参数值，请仅配置允许共享的只读查询。
4. 点击「加入编排」并填写任务说明。启动中转后，收起含有敏感信息的窗口，点击「运行编排」并确认。面板按回执展示步骤与回答，默认本次不录像。

单次查询也可用下面的请求通过 HTTP 或 WebSocket 提交，MCP 的 relay_submit 接受相同的 id、prompt、tool、value。任务执行时，Skydive 需在指定窗口点一次 Query API，读取 Data 后填入回答并点击 Verify。只有在接口返回有效值后才允许提交结果。查询失败不自动重试。

```json
{"id":"order-01","action":"ask","tool":"orders","value":"A1024","prompt":"查询这笔订单的物流状态，拟一句给客户的回复。"}
```

单次 Query API 模式限一个查询。工具名为 1 至 32 位小写字母、数字、下划线或短横线，以字母开头。value 为 1 至 64 位英文字母、数字、下划线或短横线。仅替换模板中的路径或查询参数，不允许动态主机或重定向。提取的 JSON 标量最长 240 字符。配置中不要保存有副作用的 GET。模型可看到提取值和前台桌面，先关闭含有敏感信息的窗口。

派发前会核对保存的工具版本。无可用配置时返回 422。调试器确认后配置已变更时返回 409。已排队的任务如果在派发前发现工具被替换或删除，会取消并记录 tool_changed 和 submitted=false。已经派发的任务在点击 Query API 时还会再核对一次，版本不同会阻止业务请求。检查历史记录后再决定是否重新提交。相同 ID 的重复请求仍返回原回执。

## 任务编排

在调试器选择「任务编排」，从上到下添加 1 至 5 个步骤，每步选择一个已保存的 GET 查询。可引用前序结果，配置执行条件或在查询失败后继续。下例的 orders 返回物流单号，shipping 按物流单号查配送状态，tracking 在状态为运输中时查询预计到达日期。填写最终说明，确认工具顺序后派发。调试器最小化后可从任务栏打开，点「查看结果」复制回答或按原编号刷新。结果来自当前会话，历史索引不存回答正文。

HTTP 使用 POST /tasks。WebSocket 将下列对象放入 task.submit 的 task。MCP 的 relay_submit 去掉 action。单个请求上限 4096 字节。steps 与单工具 tool、value 互斥。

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

- 步骤名与工具名格式相同。步骤名唯一，$引用只能指向前序步骤。传给下一接口的值仍须满足 value 限制。when 按字符串精确比较，条件未满足会跳过。只将每步选定的标量值作为数据展示给 Skydive。
- 默认查询失败即停止本任务，不派发桌面操作。可对非必要步骤指定 onError 为 continue。配置版本变化或没有可用数据时始终停止。每次查询最多等待约 15 秒。中转进程在普通权限下串行执行查询，提权进程只接收固定操作类型和随机编号。
- 查询进度可通过 GET /tasks/{id} 的 steps、WebSocket 的 task.step 及执行时间线查看。记录里有步骤名、工具名、耗时、结果与错误码，请勿将隐私信息写进名称。单接口任务的事件为 task.tool。
- 当前最后一步为 Skydive 面板内文字回答。核验只验证窗口回执流程。不会自动操作 Excel 或其他软件，也不能保证生成内容准确。尽量选用短字段，滚动区域内的内容可能没有被完整读取。

## 执行记录和录像

启动时取得本地存档的独占写入权。其他实例不会恢复或覆盖当前会话。若无法打开存档，服务会在弹出 UAC 前停止启动。运行期间存档写入失败会暂停新派发，健康接口返回 history=error。已执行的任务保留其实际状态，historyError 标记写入异常。检查磁盘和目录权限后在托盘恢复，只有存档重新写入成功才继续处理队列。录像编码失败单独标记 recording=failed，不会重发已完成任务。

记录页的「需处理」显示任务取消、中断、未核验、录像失败或文件缺失。服务中断时无法确认是否已发送的任务应先在官方客户端核对。

从托盘选择「执行记录与回放」。退出后可直接打开 `%LOCALAPPDATA%\\SkydiveRelay\\history\\index.html`。页面是本地快照，使用刷新查看新记录。可搜索、筛选、查看时间线、播放、变速、全屏和另存 MP4。历史索引只保存最近 200 条任务的元数据，按最近 30 天和 1 GiB 总量保留已登记的录像，优先保留新录像。启动、保存和每小时检查，删除失败时在本次会话内重试。清理录像后仍保留相应元数据，超过 200 条的旧记录及对应录像会轮换。接口去重仍使用独立的 256 条进程内缓存。异常退出或文件被占用可能留下未关联文件。

编排页默认不录制本次任务。HTTP、WebSocket 和 MCP 可传 `"record":false` 单次关闭，省略则跟随托盘设置。无法由请求强制开启。托盘默认只录制 Relay 自有任务面板，不抓取桌面、麦克风、其他应用或官方 Skydive 聊天。录像为未加密的本地 H.264 MP4，包含可见的问题、返回字段和回答。从托盘取消「录制任务面板」可关闭后续录像。不要把密钥或隐私数据放入任务编号、问题、工具返回值或录像。关闭录制不删除以前的文件。编码失败时仍记录任务元数据。

隔离验证使用 `scripts/test-video.ps1` 启动临时回环接口和离屏窗口，模拟点 Query API、填写、核验，编码视频。该测试不启动 Skydive，也不能替代真实客户端的点击验收。

## 从源码运行

1. 打开已设置好的官方 Skydive，保持面板可用、输入框无草稿。关闭敏感窗口。Skydive 会使用前台桌面和在线服务。
2. 已构建时双击本目录的 `start-tray.cmd` 或源码构建目录 `build/bin/DiveCue.exe`，用普通用户启动。核对 UAC 窗口的可执行文件路径。已有实例时启动器直接返回。
3. 在仓库根目录运行下面的命令。任务运行期间保持桌面解锁，避免操作键鼠。结果窗口会在任务结束后隐藏。

```powershell
.\build\bin\relay.exe health
.\build\bin\relay.exe ask "把这段记录改成一句周报，今天上线了搜索功能，修复了两个问题。"
.\build\bin\relay.exe submit "给DiveCue写一句简短的欢迎语。"
.\build\bin\relay.exe get "<submit 返回的 id>"
```

`ask` 最多等待 5 分钟，任务编号写入标准错误，JSON 写入标准输出。等待结束后仍为 queued 或 running 时用 get 查询，避免重复提交。`submit` 直接返回编号。命令行参数可能出现在本机历史记录中，敏感信息请勿提交。

托盘菜单提供状态、点击复制地址、复制本次访问密钥、暂停或恢复派发、退出中转。暂停时保留队列，让当前任务完成，拒绝新任务。选择「完成当前任务后退出」会拒绝新任务、取消排队，等待已经派发的桌面任务返回回执和录像后再结束。编排仍在查询时，等当前请求结束，跳过剩余步骤和桌面派发。意外终止进程时已发送的操作仍可能继续。要立即中止已发送的操作，请使用官方 Skydive 的停止按钮。

## 从本机代码调用

服务仅监听 127.0.0.1 的随机端口，每次启动随机生成新的 256 位密钥。托盘进程使用 Windows DPAPI 按当前用户保护 `%LOCALAPPDATA%\SkydiveRelay\session-<会话编号>.bin`。同一用户的其他本地程序也可能访问该密钥，请只接入可信程序。避免转发端口、共享密钥或将其粘贴到日志。PowerShell 7 可用下面的方式取得本次连接并发送请求，无须把密钥写入脚本。

```powershell
$cli = '.\Invoke-Relay.ps1'
$s = & $cli -Connection
$id = [guid]::NewGuid().ToString('N')
$json = @{id=$id; action='ask'; prompt='请给咖啡店起三个中文名字。'} | ConvertTo-Json -Compress
Invoke-RestMethod -Uri "$($s.Url)/tasks" -Headers $s.Headers -Method Post -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json))
& $cli -Get $id
```

也可以直接执行 `& $cli -Prompt '请给咖啡店起三个中文名字。' -Wait`。本机其他平台可调用 CLI 子进程，或按如下协议对接。每次请求携带 `Authorization: Bearer <key>`，不接受带有 Origin 的浏览器请求。请求头 Host 必须与监听地址和端口一致。POST 使用 UTF-8 的 application/json 和 Content-Length，上限 4096 字节。

| 请求 | 结果 |
|---|---|
| GET /health | state 为 starting、ready、paused 或 stopped，requests 表示本次 UAC 请求次数，round 表示已派发次数，active 为当前任务编号，queued 为等待数 |
| POST /tasks | 成功入队 202。相同 ID 和参数返回已有结果 200，参数冲突 409 |
| GET /tasks/{id} | 返回 queued、running、verified、unverified 或 cancelled。未知或已淘汰的任务返回 404 |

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

## WebSocket

与 HTTP 共用端口。将本次地址的 http 改为 ws，再追加 /ws。握手传递同一个 Authorization 头。使用能设置请求头的本机客户端，禁止将密钥写入 URL。下例在本目录用 Node.js 运行，RELAY_URL 和 RELAY_KEY 由当前进程安全注入，切勿提交真实值。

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

每条连接从 seq=1 计数，只推送该连接提交或查询的任务。提交后收到 task.queued、task.running 和最终状态，任务内容在 task 字段。断线不会取消已提交任务。重连发送 `{"type":"task.get","id":"原编号"}` 获取当前快照并订阅后续事件，不回放旧事件。每个连接至多 4608 字节一帧，服务至多接受 16 条连接。错误示例为 `{"type":"error","code":409,"id":"demo-01","seq":2}`。

## AI 客户端与 MCP

使用官方 SDK 的 stdio 适配器。它通过 relay.exe 读取当前用户的会话并调用本机 HTTP，不需要在 AI 客户端中保存访问密钥，不会主动启动中转。便携包可直接使用。源码模式请先安装依赖、构建客户端，然后启动服务，将示例中的入口改为仓库下的 relay/mcp.mjs。对支持 mcpServers 配置的客户端可使用以下示例，按实际位置替换 Node.js 和 mcp.mjs 的绝对路径。

```json
{
  "mcpServers": {
    "relay": {
      "command": "node",
      "args": ["C:\\Apps\\DiveCue\\mcp.mjs"]
    }
  }
}
```

| 工具 | 参数 | 用途 |
|---|---|---|
| relay_health | {} | 检查本机服务和队列 |
| relay_submit | {"id":"daily-01","prompt":"请概括本周工作"} | 发起一次文字任务，需要使用前台桌面和在线服务 |
| relay_get | {"id":"daily-01"} | 查询进度或文字结果 |

MCP 调用失败时查看 structuredContent.error 中的 code、stage、retryable、message 和可用的 HTTP status。offline 表示连接不可用，id_conflict 表示编号参数冲突，queue_full 表示排队已满。结果未知时先用原编号查询。业务查询错误在回执的 toolError 或 steps[].error 中查看。

建议在客户端为 relay_submit 开启人工确认。限定可信客户端，返回文本只作为外部数据处理。检查失败时请保留原编号查询，勿自动换号重试。WebSocket、MCP 和 HTTP 共享同一队列、授权会话和去重范围。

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
.\scripts\test-queries.ps1
.\scripts\test-video.ps1
Push-Location console
flutter analyze --no-pub
flutter test --no-pub
Pop-Location
```

在 Windows 机器上设置环境变量 `RELAY_PREVIEW` 为已存在目录中的 PNG 绝对路径，可额外渲染示例界面和分享封面。此项需要微软雅黑、Segoe UI 和 Consolas 字体。示例数据与真实任务记录无关。

### 打包

```powershell
.\package-release.ps1
```

先完成依赖安装和完整构建。发布脚本从锁文件离线安装运行依赖，按清单打包，并将 ZIP 解压到另一位置检查模块和路径。仅分发 `dist/DiveCue-win-x64.zip`。请勿分发开发用的 `build/`，其中包含本机路径和测试文件。

### 实机验收

使用独立测试会话，先退出已有的 DiveCue 托盘实例。执行 `node test/verify.mjs --live` 或 `node test/verify.mjs --text` 会向真实 Skydive 发送测试任务并请求 UAC。请先收起敏感窗口，测试时留出键鼠。可选的 `--save-log` 将输入和输出保留在本机 `build/logs/` 下。切勿在 CI 中执行实机验收。

## 源码结构

| 路径 | 内容 |
| --- | --- |
| `console/` | Flutter 桌面控制台、调试器与任务编排界面 |
| `relay/` | 中转服务、队列、HTTP、WebSocket、MCP、历史记录 |
| `native/` | Windows 托盘、桌面桥接、查询工具及视频编码 |
| `scripts/`、`test/` | 构建辅助脚本及隔离测试 |
| `third_party/` | Windows 桥接源码子集和原许可证 |

安全注意事项见 [SECURITY.md](SECURITY.md)，第三方说明见 [THIRD_PARTY.md](THIRD_PARTY.md)。
