# LicoUp Desktop Client

[English (normative)](README.md) · 简体中文本地化

LicoUp 是本地优先的开源桌面客户端。产品范围以
[`PRODUCT.md`](../../PRODUCT.md) 和
[`CLIENT-DESKTOP.md`](../../docs/functionality/CLIENT-DESKTOP.md) 为准。
本目录包含面向 macOS、Windows 和 Ubuntu 的桌面客户端外壳。

## 默认产品范围

客户端内置四类基础能力：

- Rust 轻量本机任务队列；
- 本机智能体执行及加密远程中转所需的 ACP 适配；
- MCP 请求与返回报文转发适配；
- macOS、Windows 和 Ubuntu 平台适配。

默认界面只承载以下用户场景：

- `Agents`：并发发现本机智能体，并与本机或明确配置的 OpenClaw/Hermes
  虚拟机目标创建、列出或继续原生对话；
- `Conversations`：检索、管理并备份全部或关键词命中的原生对话；
- `Skill Hub`：按智能体发现和展示本机已有技能、统计调用频率，并把选中的技能移入系统废纸篓；
- `Usage`：按智能体或模型统计 Token，用最近 30 天作为默认窗口；
- `Devices`：enroll 与配对桌面端点，并通过客户端自有 `licoarc-client` 线路
  交换受保护的会话消息；
- `Settings`：本机设置、平台授权和外部传输审批。

ACP 与 MCP 是内置协议适配基础，不占用独立导航入口。

`Devices` 会话通过 `licoarc-client` 和候选子协议 `licoarc.mailbox.v1` 连接到
显式配置的 `BadTower.js` 通讯站。Lico Arc Protocol 拥有线上可观测的
Pairwise Protection、Generic Message、Reliable Exchange、协商与 Transport
Profile 语义；LicoUp 继续拥有自己的私钥、Provider 配置、明文、历史、备份、
信任决定、审批和本地效果。

当前打包目标包括 Antigravity、Claude Code、Codex、DeepSeek Harness、
Copilot、Hermes、Kilo Code、Kimi Code、Lico Agent、OpenClaw、OpenCode 和 Pi Agent。发现到目标、读取到历史或
通过合成测试均不代表已支持对话；只有通过原生对话等价验收的 adapter 才能启用发送。
当前适配状态由原生驱动与 readiness 清单负责，记录在
[`tools/agent-conversation-readiness.json`](../../tools/agent-conversation-readiness.json)；未就绪
adapter 必须保持 fail closed。

## 本机数据边界

本机路径、配置、对话、用量、诊断、设备事实和文件默认只保存在客户端本机。任何将
这些信息发送到当前设备之外的动作都必须由用户逐次发起或直接审批，提交前可取消，
且不能复用历史审批。用户点击发送一条已明确目标的端到端加密消息，只授权该消息和
该目标。对于手动配置的虚拟机目标，对话页持续显示 SSH 目标；点击发送只授权把该条
提示交给虚拟机内选中的智能体。

## 智能体对话

对话优先通过智能体官方协议、SDK 或结构化 CLI 创建并继续同一个原生会话。适配器必须
保留原生会话身份、有效模型与权限设置、事件顺序、最终结果和错误语义。若原生接口不
支持执行中注入，客户端可以实时回显当前轮过程，但必须等该轮完成后再启动下一轮。

所有打包桌面适配器都把已接受轮次交给当前客户端数据根唯一的本机 CLI 宿主。关闭
LicoUp 只会移除 GUI 观察者，不会取消、steer、截断活动轮次或让它超时。替换后的客户端
或 stdio 代理使用进程内游标（GUI 完整重启后从零开始）重新附着同一个 Conversation 作用域
轮次句柄，按序重放已提交帧，再继续接收实时输出。宿主只使用客户端私有的本机 IPC；
canonical Conversation Event 是持久重放权威，每个活动轮次的 16 MiB 可丢弃缓存只保存热尾部，游标
低于缓存下界时回落到带索引的 Conversation 存储。最后一个客户端离开且全部已接受轮次
终止后，宿主退出。

每条用户消息下方只展示一个本轮生命周期，并与连续的思考和工具活动合并。普通提供方
记账事件会收敛为低强调的运行记录行，不再伪装成另一个过程卡片。展开后也只能显示
脱敏摘要，不得显示原始思维链、工具参数、凭据、原生标识或本机路径。

桌面端允许为 OpenClaw 或 Hermes 添加虚拟机 SSH 目标。客户端只保存主机、可选端口/
用户、虚拟机内程序和绝对工作目录，不接受密码或私钥。Rust 通过系统 OpenSSH 的严格
主机校验与非交互认证启动固定的 `openclaw acp` 或 `hermes acp`，并通过 ACP
列出、加载与继续会话；它不会读取或复制虚拟机内的历史数据库，也不会把本机 MCP
服务描述转发到虚拟机。

## 开发

```bash
npm run client:get
npm run client:analyze
npm run client:test
```

启动桌面端：

```bash
npm run client:run:macos
```

依赖与 Flutter 缓存必须位于源码树之外。需要覆盖缓存位置时使用项目支持的
`LICO_CLIENT_*_CACHE` 环境变量，并用 `<cache-root>` 一类占位路径，不把工作站路径写入
文档、日志或证据。

## 验证

从仓库根目录运行 `npm run verify:scoped -- --base origin/nightly --plan` 可列出改动影响的检查；
把 `--plan` 换成 `--run` 即可执行。提交前运行 `npm run verify`，它会依次执行
`guard:no-slop`、`client:format:check`、`client:analyze` 和 `client:test`。

如需验证真实会话，先在 `127.0.0.1:11434` 启动已安装 `gemma4:e4b` 的 Ollama，
再运行 `npm run verify:scoped -- --run --live-local-llm`。此检查不访问远程模型，也不会关闭你已启动的服务。

## 构建与打包

```bash
npm run client:package -- --platform macos --mode release --dry-run
npm run client:package -- --platform macos --mode release
```

在相应宿主上可将平台换为 `windows` 或 `linux`。本地打包不等于签名发行。
macOS 预检、签名与发布步骤见[发布指南](../../docs/releases/PROMOTION-GATES.zh-CN.md)。

macOS、Windows 和 Ubuntu 的构建、普通验证、GitHub Release 以及各平台
商店发布是互相独立的声明。缺少某个商店的发布身份或签名条件，只阻断该渠道，不阻断
源码开发、普通构建或其它已验证平台。公开制品只包含消费者验证所需的最小摘要、签名
或证明及公开验证材料，不包含用户或客户端运行信息。
