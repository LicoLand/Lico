<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/brand/readme-banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/brand/readme-banner-light.svg">
  <img src="docs/assets/brand/readme-banner.svg" alt="LicoUp —— 把人与智能体带到通讯站相聚的 Messenger" width="720">
</picture>

**把人与智能体带到通讯站相聚的 Messenger。**

[English](README.md) · 简体中文

[![许可证：AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue?style=flat-square)](LICENSE)
[![最新发布版本](https://img.shields.io/github/v/release/LicoLand/LicoUp?style=flat-square)](https://github.com/LicoLand/LicoUp/releases/latest)
[![平台：macOS（Apple 芯片）](https://img.shields.io/badge/platform-macOS_%28Apple_silicon%29-3a2d84?style=flat-square)](docs/platforms/MACOS-DIRECT-DISTRIBUTION.zh-CN.md)

</div>

## 简介

LicoUp 是一款开源、本地优先的通讯客户端（Messenger），把人与可见的智能体带到
通讯站（Station）相聚、对话与共同创造。

在 macOS 上，原生客户端通过 `licoup` 原生核心以标准 JSON-RPC 2.0 将你本机已安装
的智能体带入共享的单聊与群聊；密钥、审批与敏感运行时数据留在你的设备上，默认场景
不上传用户内容明文。跨端点通信时，预览对端传输在离开设备前用目标对端的密钥完成
端到端加密——中间的不可信通讯站只负责转发密文。

## 安装

下载最新的 macOS（Apple 芯片）安装包，打开后将 LicoUp 拖入“应用程序”：

**[LicoUp-macos-arm64.dmg](https://github.com/LicoLand/LicoUp/releases/latest/download/LicoUp-macos-arm64.dmg)**

每个版本都经过 Developer ID 签名、公证与 stapled 票据校验；应用内更新只安装
与首次安装一样通过相同 Developer ID 签名、公证与 Gatekeeper 检查的构建。摘要
与源码归档见[最新发布](https://github.com/LicoLand/LicoUp/releases/latest)页面。

也可以从源码构建并运行：

| 工具链 | 要求 |
| --- | --- |
| Node.js | 22 或 24 |
| Flutter | stable |

```bash
npm ci
(cd apps/desktop && flutter pub get)
npm run client:stage:cli  # 校验并暂存与桌面端同版本的 LicoUp-CLI
npm run verify            # 源码守卫、格式检查、静态分析与测试
npm run client:run:macos  # 使用日常桌面数据位置
```

桌面端从 `tools/client-version.json` 读取 `productVersion`，暂存
[LicoUp-CLI](https://github.com/LicoLand/LicoUp-CLI) 对应的官方稳定版 `v<version>`。
两者的构建号各自独立。Rust 工作区位于 CLI 仓库。仅在本地开发时，可以跳过暂存，
将 `LICOUP_CLI_BIN` 指向版本匹配的 `licoup` 构建。
[发布打包](docs/releases/PROMOTION-GATES.zh-CN.md) 必须使用校验通过的官方归档，不允许替换 CLI。

本仓库维护面向 macOS、Windows 和 Ubuntu 的桌面客户端，不包含移动客户端。

适配器验证覆盖范围见[适配器清单](tools/agent-conversation-readiness.json)。

## 能力

| 能力 | 说明 |
| --- | --- |
| **智能体中心** | 发现已安装在你 Mac 上的智能体——Claude Code、Codex、Copilot、Kimi Code、OpenCode 等——从同一处把它们带入你的对话。 |
| **统一会话** | 一个规范后端承载单聊与群聊：智能体作为可见参与者加入、获取共享上下文，它们的历史始终属于你。 |
| **模型网关** | 通过本地网关路由模型流量；服务商密钥保存在钥匙串中，由一次生物识别统一保管。 |
| **Token 用量分析** | 按智能体、按模型的用量与配额洞察，来自本地记录的 token 与请求计数；不含 token 字段的记录只计入请求数，从不估算。 |
| **自定义工作流** | Acativa 是一套策略生成器，为你的工作方式生成专属工作流：一次性流水线、分支流程，或可自循环、围绕目标持续迭代的智能体循环。为每个角色绑定智能体、模型与思考强度，授权确切版本，再让会话驱动运行。 |
| **技能与 MCP** | 发现本机技能、资源与 MCP 服务器，并让它们为你的智能体工作。 |
| **隐私与安全** | 对端传输在离开发送端之前完成端到端加密；没有明确确认，受保护内容不会离开客户端，除非你选择了 Telegram 等外部通讯软件作为你的可信通道——详见下方[隐私关切](#隐私关切)。 |

## 隐私关切

**本地优先。** 默认情况下，敏感运行时数据保留在设备上。由服务商管理历史记录需要单独授权。

**端点保护对端传输（预览）。** 内容在离开设备前用选中对端的密钥加
密，接收端先认证、校验再使用。`devices` 模块通过 `licoarc-client` 执行端点
会话，并连接显式配置的 `BadTower.js`（`licoarc.mailbox.v1`）候选通讯站。
通讯站不可信——它不提供加密算法、密钥或安全策略，其回执只是投递提示。线上可
观测的协议语义由 Lico Arc 拥有；LicoUp 保留私钥、明文、历史、备份、用户信
任与审批。当前不声明托管官方网络或已发布 Lico Arc Protocol Line。

```mermaid
flowchart LR
    A["客户端 A<br/>本地数据"] --> B["用户确认<br/>一次对端传输"]
    B --> C["客户端 A 本机加密"]
    C --> D["不可信通讯站<br/>Lico Arc 密文 + 最少路由信息"]
    D --> E["客户端 B 解密"]
    E --> F["客户端 B<br/>本地数据"]
```

**仅在用户授权下行动。** LicoUp 只在你的授权下行动。对于对端传输，受保护内容离开客户端时，只作为你授权的端到端密文发给另一个客户端，除非你选择了 Telegram 等外部通讯软件作为你的可信通道。

---

[更新日志（英文）](CHANGELOG.md) · [安全](SECURITY.zh-CN.md) ·
[参与贡献](CONTRIBUTING.zh-CN.md) · [行为准则](CODE_OF_CONDUCT.md) ·
使用 [`AGPL-3.0-or-later`](LICENSE) 许可证
