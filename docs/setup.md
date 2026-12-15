# 从零接入自己的文档

先运行 `make demo`。只有准备开通自己的独立日记时，才需要继续。以下步骤都在 Mac 上执行，手机接入可单独使用[移动端模板](../templates/mobile.md)。

## 1. 安装到本机

所需工具为 macOS、Xcode Command Line Tools 中的 Swift、Clang、Make 和 codesign。隐私检查另需 Python 3。先确认用户资源库没有被第三方备份或同步到共享位置。

```sh
make install
MJ="$HOME/Library/Application Support/Mirror Journal"
"$MJ/bin/codex-writer" self-check
"$MJ/bin/antigravity-writer" self-check
```

`make install` 先编译、跑合成测试，再安装至上述目录。首次生成权限为 600 的占位配置，重复安装会更新三个程序并保留已有配置。自检返回 `OFFLINE_OK` 和来源名，仅验证本地格式及合成去重。此时尚未创建密钥、接入网络、配置助手或写入真实文档。

## 2. 准备 Google 侧的最小权限

1. 用本人控制的 Google 账号创建一份单标签页文档，保留可写的末尾段落。记下完整标题和地址中 `/d/` 与下一个斜杠之间的文档 ID。
2. 在[Google Cloud 控制台](https://console.cloud.google.com/)选用独立项目，启用 Google Docs API。在 IAM 和管理中建立专用服务账号。无需授予项目角色、委派或云盘全盘权限。组织若禁止公钥上传，联系管理员，勿绕过策略。
3. 用本地编辑器修改 `$MJ/config.json`，不要在聊天窗口填写或把文件复制回仓库。保留 [样例](../examples/config.example.json) 中的四项。填写文档 ID、精确标题、服务账号邮箱和时区，如 `Asia/Shanghai`。所有入口应约定同一时区。
4. 仅将该文档授权给专用服务账号，角色选编辑者。保持一般访问为受限，复核权限清单。编辑者的实际权限高于追加。参见 [Google 文件角色](https://developers.google.com/workspace/drive/api/guides/ref-roles)。

## 3. 本机签名与连接验证

以下命令使用第 1 步设置的 MJ 变量，新终端中要重新设置。由文档所有者本人操作。

```sh
"$MJ/bin/journal-admin" prepare
```

此操作会在本机登录钥匙串中生成或复用专用签名密钥，校验不可导出策略，并在 `$MJ/public.pem` 生成公开证书。将这份**公开证书**上传至对应服务账号的密钥页面。不要创建、下载或上传私钥 JSON。见 [Google 公钥登记说明](https://docs.cloud.google.com/iam/docs/keys-upload)。

```sh
"$MJ/bin/journal-admin" check
```

检查通过会返回 `DOCUMENT_CONFIRMED`。它会通过服务账号联网读取指定文档、核对 ID、标题和版式，不输出正文。确认当前无人编辑文档后再执行下一步。

```sh
"$MJ/bin/journal-admin" verify
```

**此步骤会真实修改文档。** 程序在末尾追加一条带随机标记的合成记录，回读后仅移除该记录，再核对恢复结果。Google 版本历史可能保留这些操作。只有返回 `TEST_APPENDED_VERIFIED_REMOVED` 才解锁日常写入。发生并发冲突或中断时保留恢复信息，先由所有者核对文档与回执，勿删除状态文件强行解锁。确认只有原测试条目仍在末尾时，可由所有者再次执行 verify 处理未完成的清理。

## 4. 按需启用助手

将 [Codex 模板](../templates/codex.md) 合并到实际生效的个人全局指令中。保留已有内容，检查全局覆盖文件。参见 [Codex 指令发现顺序](https://learn.chatgpt.com/docs/agent-configuration/agents-md)。

将 [Antigravity 模板](../templates/antigravity.md) 保存为 `~/.gemini/config/rules/mirror-journal.md`，保留文件开头的常驻触发设置。不同版本的规则位置请核对[官方规则说明](https://antigravity.google/docs/rules/)。

每种助手只启用一份观察规则。先在新会话核对规则及独立标准输入能力。不要把安装过程记成行为证据。若客户端只有单条命令执行能力，无法在启动后安全输入正文，就停用这个入口。无需额外设置后台进程或定时任务。

## 暂停与恢复

```sh
"$MJ/bin/journal-admin" pause
```

暂停后两个 Mac 入口都拒绝新的追加。已发出的请求不能撤回。通知手机端另行暂停。明确决定恢复后再运行 `"$MJ/bin/journal-admin" resume`。恢复不会补交旧记录。

## 常见故障

| 状态 | 处理 |
| --- | --- |
| INVALID_CONFIG / STORAGE_NOT_PRIVATE | 检查四个配置字段、真实路径、本机所有者与权限。目录为 700，配置为 600。 |
| KEY_NOT_AVAILABLE / KEY_POLICY_UNCONFIRMED | 核对登录钥匙串、文档与服务账号绑定，不要导出私钥或降低策略。 |
| AUTH_400 / DOCS_403 | 检查系统时间、登记的公钥、服务账号、Docs API 和单文件共享权限。 |
| DOCUMENT_MISMATCH / MULTIPLE_TABS_REQUIRE_SELECTION | 检查文档 ID 和标题。当前版本只支持单标签页。 |
| INACTIVE / REVERIFY_REQUIRED | 核对暂停状态、未清理的验证记录和目标配置。不要手工写入验证标志。 |
| UNCONFIRMED_NO_RETRY 或其他未知错误 | 停止提交，请所有者核对目标。没有自动重试队列。 |

证书按 365 天生成，提前计划轮换。换机或切换目标时不要复制旧的验证标志。更换文档或服务账号会更换本机密钥标识，旧证书存在时程序拒绝自动换钥。管理员应先停写并确认无未完成的验证，记录原绑定，安全分离旧配置和公开证书，再按新绑定重新准备和验证。撤销旧授权前确认新通道能用。

## 换机与轮换

1. 逐一暂停所有入口。核对未确认写入和待清理的验证，处理完再迁移。记录旧授权对应的服务账号和证书标识，避免误撤其他用途的密钥。
2. 换机时从新的空目录安装，用同一目标的配置重新准备和登记新机公钥。不要复制私钥或 state。证书续期时，先将旧 public.pem 安全移出工作目录，再运行 prepare。相同绑定会复用已有私钥，更新证书不等于换钥。
3. 如需真正更换密钥，在独立的新机或新服务账号绑定下准备，保留旧配置作为回退。按上文重新 check。核实所有助手规则仍已停用，若新通道处于暂停状态，先在该通道 resume 再 verify，核对模拟条目的清理结果。确认新通道有效后再停用相应旧公钥，撤销已不用的旧账号共享。不要同时恢复两套写入规则。

## 完整卸载

- 分别暂停并移除各助手中添加的观察规则，保留其他全局指令。单独断开手机连接器。
- 在目标文档移除专用服务账号的共享，撤销不用的公钥。若其他设备仍使用该账号，只处理已确认停用的绑定。
- 核对验证回执后，按需保留配置和状态备份。移除本机 `~/Library/Application Support/Mirror Journal` 中的安装文件、配置、状态和公开证书。登录钥匙串中的密钥独立存在，确认绑定后再移除对应密钥对。同名条目可能有多个，无法区分时先保留。
- 卸载和撤销共享都不会删除云端文档、版本历史和其他副本。由文档所有者另行决定是否保留或删除。
