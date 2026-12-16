# 把 Mirror Journal 接到自己的日记

[返回首页](../README.md) · [手动体验](../templates/manual.md) · [手机接入](#mobile) · [暂停](#暂停与恢复) · [排错](#常见故障) · [卸载](#完整卸载)

**先选一个入口试通。** 只想让助手起草、自己保存，就用[手动提示词](../templates/manual.md)，不用做下面的配置。只用手机直接跳到[手机接入](#mobile)。以下第 1～6 步适用于 Mac。

Mac 上有三个角色。你用自己的 Google 账号持有文档，专用服务账号让本机程序访问这一份文档，AI 助手只负责把当前对话里适合记录的事实交给程序。安装工具不会自动启用观察。

| 进度 | 如何判断完成 | 对真实日记的影响 |
| --- | --- | --- |
| 体验 | `make demo` 显示六行记录和 `DUPLICATE_SKIPPED` | 只在内存中演示 |
| 安装 | 所选入口的 `self-check` 显示 `OFFLINE_OK` | 尚未连接 Google |
| 准备公钥 | `prepare` 返回 `PUBLIC_CERT_READY` | 在本机生成或复用签名密钥 |
| 核对目标 | `check` 返回 `DOCUMENT_CONFIRMED` | 联网读取目标文档 |
| 验证写入 | `verify` 返回 `TEST_APPENDED_VERIFIED_REMOVED` | 真实追加并移除一条模拟记录 |
| 启用规则 | 在新会话确认启用范围，随后亲自核对第一条日记 | 符合条件的事实会保留在文档里 |

<details>
<summary>不熟悉终端？复制这段话，让助手一步一步带你配置</summary>

```text
请根据 https://github.com/iur33/mirror-journal/blob/main/docs/setup.md 指导我配置。先问我用什么设备和助手、是否愿意使用 Google 文档，帮我选最简单的入口。每次只解释一个操作、它会改变什么和成功标志，等我确认后再继续。只提供指导，不代我执行命令、申请权限、修改规则或写入日记。只询问不含个人信息的状态码，不要索取配置文件、邮箱、文档链接、密钥、截图或日记正文。不具备条件就教我用手动模板。
```

如果助手无法打开仓库，给它复制本页的公开步骤即可。

</details>

## 1. 先确认助手能否使用本机工具

Mac 入口需要助手能启动一个本机进程，等进程提示后，再向**同一进程**单独输入一行数据。若只能执行一条完整命令，先用手动方式。可以在准备 Google 账号之前，把下面这段发给你打算使用的助手。

```text
这只是离线能力测试，禁止访问日记、读取配置、联网或记录本次操作。
请启动下面这条命令，保留交互式终端，等看到 READY_FOR_DEMO 后，再通过同一进程的标准输入单独发送 demo 和换行。不要用管道、重定向、文件或把答案拼进命令。若工具不支持，请说明并停止。
/bin/bash -c 'echo READY_FOR_DEMO; IFS= read -r -t 45 value && test "$value" = demo && echo INPUT_OK'
```

看到 `INPUT_OK` 且确实分两次操作，说明当前会话有这种输入能力。生产环境仍需本机执行权限。实际记录不得放进命令行参数、临时文件或剪贴板。请先读[隐私与权限边界](../SECURITY.md)，不要在共享账号上启用。

## 2. 下载并安装 Mac 工具

[下载源码 ZIP](https://github.com/iur33/mirror-journal/archive/refs/heads/main.zip) 并解压。打开「终端」，输入 `cd ` 后把解压目录拖入终端，按回车。运行 `ls` 应能看到 `Makefile`、`Sources` 和 `templates`。

需要 Xcode 命令行工具提供的 Swift、Clang、Make 以及系统自带的 codesign。若未安装，先执行 `xcode-select --install`，等安装完成再继续。下面的命令每步成功再执行下一步，无需 sudo。

```sh
make demo
make install
```

演示结束后不会生成真实日记。`make install` 会编译、运行离线测试并安装两个写入程序和一个管理程序。首次安装还会生成占位配置，重新安装保留已有配置和状态。请确认该目录没有同步到共享位置。

```sh
MJ="$HOME/Library/Application Support/Mirror Journal"
"$MJ/bin/codex-writer" self-check
"$MJ/bin/antigravity-writer" self-check
```

预期看到 `OFFLINE_OK Codex Mac` 和 `OFFLINE_OK Antigravity Mac`。这只验证程序能处理合成数据，不检查配置、网络或助手权限。**每次重开终端都要先重新执行设置 MJ 的那一行。**

## 3. 创建一份 Google 文档和专用服务账号

1. 用自己的账号新建一份空白 [Google 文档](https://docs.google.com/document/)，取一个明确的标题。只保留一个文档标签页，不加子标签页。文档末尾留一个普通段落。
2. 在 [Google Cloud 控制台](https://console.cloud.google.com/)选择一个自己有权管理的项目，建议单独创建。打开「API 和服务 → 库」，搜索并启用 [Google Docs API](https://console.cloud.google.com/apis/library/docs.googleapis.com)。如尚未启用 IAM API，按[服务账号创建说明](https://docs.cloud.google.com/iam/docs/service-accounts-create)启用。
3. 打开「IAM 和管理 → [服务账号](https://console.cloud.google.com/iam-admin/serviceaccounts)」，创建一个专用服务账号。可把名称取为 `mirror-writer`。跳过可选的项目角色和委派，记下它的完整邮箱。不要创建或下载 JSON 私钥。
4. 回到刚才的文档，点「共享」，将**这一个文档**共享给服务账号邮箱，角色选「编辑者」。常规访问保持「受限」。不要共享父文件夹。Google 的[编辑权限](https://developers.google.com/workspace/drive/api/guides/ref-roles)允许修改已有内容，程序只在末尾追加的限制由本机实现。

如果组织不允许外部共享、创建服务账号或上传公钥，请联系管理员，或改用手动记录。

## 4. 填写本机配置

在刚才的终端打开安装目录下的配置文件。也可以用自己熟悉的本地纯文本编辑器。仓库中的 [config.example.json](../examples/config.example.json) 只是样例。

```sh
nano "$MJ/config.json"
```

| 字段 | 从哪里拿 | 常见错误 |
| --- | --- | --- |
| `documentID` | 地址里 `/document/d/` 与下一个 `/` 之间的那一段 | 粘贴了整个网址、编辑参数或标签页 ID |
| `documentTitle` | 文档左上角的完整标题 | 填成了标签页名称，或漏了空格 |
| `serviceAccount` | Google Cloud 服务账号页面显示的完整邮箱 | 填成个人邮箱、项目 ID 或账号显示名 |
| `timeZone` | 所有入口统一使用的时区，例如 `Asia/Shanghai` | 直接填城市中文名或时差 |

保留原来的四个键和英文双引号，替换占位符时连同尖括号一起替换。nano 中按 Control + O、回车保存，Control + X 退出。不要把配置贴进聊天或提交到仓库。

如果已安装 Python 3，可以做一次可选的语法检查。看到 `JSON_OK` 说明文件能解析，字段和授权还需要在下一步核对。

```sh
python3 -m json.tool "$MJ/config.json" >/dev/null && echo JSON_OK
```

## 5. 登记公钥并验证文档

这些管理命令由文档所有者本人执行。钥匙串弹窗出现时先核对来源，不向助手提供系统密码。

**准备公钥。** 先运行下面的命令。看到 `PUBLIC_CERT_READY` 后再执行第二行，Finder 会选中生成的公开证书。

```sh
"$MJ/bin/journal-admin" prepare
open -R "$MJ/public.pem"
```

回到 Google Cloud 的同一个服务账号，选择「密钥 → 添加密钥 → 上传现有密钥」，选择 **public.pem** 并确认上传。私钥留在 Mac 登录钥匙串。若只看到「创建新密钥」或上传被策略阻止，请停下核对权限，参见 [Google 公钥登记说明](https://docs.cloud.google.com/iam/docs/keys-upload)。

**先只读核对。** 这一步联网读取文档，核对 ID、标题和版式，终端不显示正文。只有看到 `DOCUMENT_CONFIRMED` 才继续。

```sh
"$MJ/bin/journal-admin" check
```

**确认允许一次真实写入后再验证。** 请确认没有其他人或程序正在编辑这份文档。程序会在末尾追加带随机标记的模拟记录，回读后只移除该片段，并核对恢复结果。Google 版本历史可能保留这些操作。

```sh
"$MJ/bin/journal-admin" verify
```

看到 `TEST_APPENDED_VERIFIED_REMOVED` 才说明日常写入已解锁。如果报错，先看[故障表](#常见故障)，不要删除状态文件或反复执行命令。

## 6. 只启用自己需要的助手

先选一个入口。规则只放在你控制的个人配置中，避免把个人日记规则加入团队仓库。保留已有指令，每个入口只留一份观察规则。

| 入口 | 把哪一段放到哪里 |
| --- | --- |
| Codex Mac | 将 [Codex 模板](../templates/codex.md) 合并进 `~/.codex/AGENTS.md`。若设置了 `CODEX_HOME`，使用该目录。若有非空 `AGENTS.override.md`，优先使用覆盖文件，请确认合并到生效的那一份。[官方发现顺序](https://developers.openai.com/codex/guides/agents-md/) |
| Antigravity Mac | 将 [Antigravity 模板](../templates/antigravity.md) 保存为 `~/.gemini/config/rules/mirror-journal.md`。保留文件开头两个 `---` 之间的配置和分隔符，包括 `trigger: always_on`。已有文件要先检查，避免覆盖。[官方规则说明](https://antigravity.google/docs/rules/) |

打开一个新会话，可先问「先不记录，也不要调用任何程序。请只根据已加载的规则，说明什么情况下会记录、怎样暂停、哪个入口负责写入。」如果回答和模板不符，先检查规则位置和客户端版本。

准备好后明确告诉助手「我同意从现在起在这台 Mac 上启用当前入口，只记录符合规则的事实，不补记之前的内容。」操作配置、复制示例都不属于行为证据。下一次自然作出一个愿意记录的选择后，自己打开文档核对日期、来源、行为和理由。没有记录时先确认该事件是否符合规则，不要要求重发。

Mac 入口只向助手返回写入状态。想复盘时，自己选取愿意提供的脱敏片段，再用[复盘模板](../templates/review.md)。

<a id="mobile"></a>
## 手机接入

手机可以单独使用，不依赖 Mac。仓库只提供[手机模板](../templates/mobile.md)，没有内置连接器。连接器由所用助手提供，以下条件需逐项确认。

1. 能核对当前授权账号、文档 ID、完整标题和单一标签页。检查它是否还会获得其他文件的读取权限。
2. 能在指定文档末尾追加，提交时能要求文档版本与读取时一致，并能回读核实。仅能搜索、阅读或覆盖整份文件时不启用。
3. 在助手的私有设置中填入模板里的账号、文档 ID、标题、时区和来源。两端共用时应选同一份文档、同一时区，用不同来源名。确认权限范围后再明确启用。不要把填好的模板公开。

任何一项不确定，先用[手动记录](../templates/manual.md)。Mac 的写入锁、验证和暂停均不约束手机。手机助手若能读取这份文档，也可能读到电脑端的记录。

## 暂停与恢复

先告诉所有已启用的助手停止记录。要在这台 Mac 上同时阻止两个写入程序接受新记录，运行下面的命令。

```sh
MJ="$HOME/Library/Application Support/Mirror Journal"
"$MJ/bin/journal-admin" pause
```

返回 `PAUSED` 后，本机两个入口都拒绝新追加。已经发出的请求不能撤回。手机连接器需要单独暂停。本人决定恢复时运行 `"$MJ/bin/journal-admin" resume`，看到 `PAUSE_CLEARED` 后再向选定的助手明确恢复。暂停期间的内容不补记。

## 常见故障

| 现象或状态 | 下一步 |
| --- | --- |
| 找不到 Makefile 或提示没有 demo 目标 | 进入含 Makefile 的源码根目录，检查命令行工具是否装好 |
| `OFFLINE_OK` 后没有日记 | 只完成本机自检。继续核对文档、验证写入并启用助手 |
| `INVALID_CONFIG` / `STORAGE_NOT_PRIVATE` | 核对四个字段、文件所有者和路径。目录权限为 700，配置为 600，避免符号链接和共享目录 |
| `KEY_NOT_AVAILABLE` / `KEY_POLICY_UNCONFIRMED` | 核对登录钥匙串、文档与服务账号绑定，不导出私钥或降低策略 |
| `AUTH_400` / `DOCS_403` / `DOCS_404` | 核对系统时间、公钥登记、服务账号、Docs API、文档 ID 与单文件共享权限 |
| `DOCUMENT_MISMATCH` / `MULTIPLE_TABS_REQUIRE_SELECTION` / `NO_EDIT_REVISION` | 核对文档 ID、标题、编辑权限。使用只有一个标签页且没有子标签页的文档 |
| `INACTIVE` / `REVERIFY_REQUIRED` | 核对暂停状态、验证记录、文档和配置变更。不要手工写入验证标志 |
| `TEST_MISMATCH_NO_DELETION` / `TEST_CLEANUP_UNCONFIRMED` / `TEST_NOT_PRESENT_RECHECK_BEFORE_RETRY` | 停止其他写入，由所有者核对文档和验证回执。只有确认安全后才再次执行 verify 处理未完成的清理或重新验证 |
| `UNCONFIRMED_NO_RETRY` 或其他未知错误 | 停止提交，交由本人核对目标。不要改道、重试或补发 |

## 换机与轮换

公开证书有效期为 365 天，请提前安排轮换。修改文档标题或时区后需要重新验证。更换文档 ID 或服务账号会改变密钥绑定。

1. 逐一暂停所有入口。核对未确认写入和待清理的验证，处理完再迁移。记录旧授权对应的服务账号和证书标识，避免误撤其他用途的密钥。
2. 换机时在新 Mac 上从源码安装，用同一目标的配置重新准备和登记新机公钥。不要复制私钥或 state。证书续期时，先将旧 public.pem 安全移出工作目录，再运行 prepare。相同绑定会复用已有私钥，更新证书不等于换钥。
3. 如需真正更换密钥，在独立的新机或新服务账号绑定下准备，保留旧配置作为回退。按上文重新 check。核实所有助手规则仍已停用，若新通道处于暂停状态，先在该通道 resume 再 verify，核对模拟条目的清理结果。确认新通道有效后再停用相应旧公钥，撤销已不用的旧账号共享。不要同时恢复两套写入规则。

## 完整卸载

- 分别暂停并移除各助手中添加的观察规则，保留其他全局指令。单独断开手机连接器。
- 在目标文档移除专用服务账号的共享，撤销不用的公钥。若其他设备仍使用该账号，只处理已确认停用的绑定。
- 核对验证回执后，按需保留配置和状态备份。移除本机 `~/Library/Application Support/Mirror Journal` 中的安装文件、配置、状态和公开证书。登录钥匙串中的密钥独立存在，确认绑定后再移除对应密钥对。同名条目可能有多个，无法区分时先保留。
- 卸载和撤销共享都不会删除云端文档、版本历史和其他副本。由文档所有者另行决定是否保留或删除。
