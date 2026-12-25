# Lico 架构

| 关联文档 | 语言 / 路径 | 权威职责 |
|:---|:---|:---|
| **规范版本** | [English (Normative)](README.md) | 架构事实英文规范 |
| **适配器 Readiness** | [agent-conversation-readiness.json](../../tools/agent-conversation-readiness.json) | 生成的智能体对话 readiness 矩阵 |
| **领域词汇** | [CONTEXT.md](../../CONTEXT.md) | 统一领域词汇与定义 |
| **文档索引** | [docs/README.md](../README.md) | 完整文档索引目录 |
| **全局模型注册表** | [MODEL-REGISTRY.zh-CN.md](MODEL-REGISTRY.zh-CN.md) | 标准模型身份、动态目录与实际用量控制参数 |

## 安全与公开源码边界

[安全与数据边界](SECURITY-AND-DATA-BOUNDARY.zh-CN.md) 负责详细机制；本入口保留以下跨文档不变量：

- 不可信的通讯站只承担传输。Devices 使用候选子协议 `cordinary.mailbox.v1`；对端身份、新鲜性、重放拒绝与经认证的最终回执仍由端点判定。
- 本地路径、日志、历史、用量记录、凭据和原始运行时数据留在设备上。只有已批准的受保护对端内容与协议所需的最小路由字段可跨越通讯站边界。
- 当前平台密钥保管在可用时使用操作系统安全存储，否则明确使用仅内存保管。调用方参数和普通状态文件都不能证明用户已经批准；受保护效果需要平台持有的授权会话。
- 对已批准的端到端传输，发送方在任何网络 I/O 前完成加密；通讯站永远拿不到明文或端点密钥。
- 可选协作在默认启动和导航不会加载。必须通过独立操作导入可信签名公钥，不能从软件包下载推导信任；执行固定使用回环地址上的已签名外部 runner。
- bridge 可以暂存准确预览，但不会执行交换，也不能批准预览。原生命令随后针对规范摘要请求一次新的平台用户在场确认，并原子地、仅一次认领匹配的短期预览。
- 客户端不接受通讯站或服务端提供的可执行加密补丁，也没有运行时加密补丁加载器。

Agent 对话继续由 Rust 宿主管理。新会话和原生续接会话在进程内保持可唤醒进度；活动轮次在适配器支持时使用原生 steer，否则只在同一精确会话的安全边界继续下一轮。观察者断开既不代表取消，也不代表终结。Subagent MCP 只使用规范 Conversation 与 Membership 身份寻址，原生续接位置始终保持私有。

---

## 水平分层与垂直领域切片

Lico 的整体系统由 **水平平台分层（Horizontal Tiers）** 与 **垂直业务切片（Vertical Domain Slices）** 共同构成：

### 1. 水平平台四层体系
1. **第 1 层：Flutter 用户外观层（Flutter Presentation / Shell Layer）** — 纯用户外观与交互呈现，不承担核心业务处理逻辑（现有残留逻辑后续逐步下移剥离）。
2. **第 2 层：Bridging Contract 桥接协议层（Bridging Contract / RPC Protocol Layer）**：负责 Flutter 与 Rust 间结构化 RPC 交互（桌面端通过 `lico [--data-home <dir>] --owner-pid <pid> conversation serve --stdio` 使用 JSON-RPC 2.0）。功能组件不直接构造 CLI 参数数组。
3. **第 3 层：Rust 功能核心与基础设施层（Rust Functional Core & Infrastructure Layer）** — 内部清晰划分为：
   - **Rust 业务领域（Domain Core）**：包含 `Canonical Conversation`（调度门与轮次宿主）、`Acativa`（策略 Graph 与路由决策）以及 `Agent Adapters`（注册表所列智能体协议与运行时调度）。
   - **Rust 基础设施与对外交互层（Infrastructure & External Boundary）**：作为应用内外部世界的清晰交界线，包含 **数据库存储（SQLite WAL）**、**动态配置文件**、**密钥管理门面（叠加在原生层之上）**、**网络通信与传输** 以及 **PTY/TTY 伪终端与子进程管理** 五大底层对外模块。
4. **第 4 层：Native 原生系统适配层（Native OS / System Adaptation Layer）** — 底层操作系统与平台专用脚本/API 适配（macOS Keychain/PTY/launchd；Windows WinCred/ConPTY/PowerShell；Linux Secret Service/XDG）。

### 2. 垂直业务切片（Vertical Slices）
如 **Conversation（智能体对话）** 本身是一个端到端的垂直架构，纵向贯穿了 Flutter 界面交互、桥接协议、Rust 领域调度、底层数据库/网络/PTY 基础设施以及操作系统底层环境。

稳定端点线路语义由 Cordinary Protocol 而不是本客户端仓库负责。

---

## 四层架构组件全景图

```mermaid
flowchart TB
    subgraph LAYER1["1. Flutter 用户外观层 (Presentation / Shell Layer)"]
        UI["Flutter 视图 · 页面导航 · 手势交互 · 安全摘要展示<br/>(纯外观呈现，无核心业务处理逻辑)"]
    end

    subgraph LAYER2["2. Bridging Contract 桥接协议层 (RPC Contract Layer)"]
        BRIDGE["JSON-RPC 2.0 经 stdio 通信（桌面端）"]
    end

    subgraph LAYER3["3. Rust 功能核心与基础设施层 (Rust Functional Core & Infra)"]
        subgraph DOMAIN_BOX["Rust 业务领域 (Domain Core)"]
            CONVERSATIONS["Canonical Conversation 领域<br/>唯一持久聊天权威 · Membership · 调度门 · 轮次宿主"]
            STRATEGIES["Acativa 策略领域<br/>不可变 Graph · 路由选择 · 持久化运行"]
            AGENTS["智能体适配与运行时 (Agent Adapters)<br/>ACP · app-server · RPC · CLI · 注册表所列 Agent 驱动"]
        end

        subgraph INFRA_BOX["Rust 基础设施与对外交互层 (Infrastructure & Boundary Gateway)"]
            DB_STORAGE["数据库存储 (SQLite / WAL 引擎 · 事务 · 索引)"]
            DYNAMIC_CONFIG["动态配置文件系统 (热重载 · 清单管理 · 优先级合并)"]
            SECRET_CUSTODY["密钥管理门面 (会话建钥 · 加解密抽象 · 叠加在原生层上)"]
            NET_TRANSPORT["网络通信与传输 (HTTP/SSE 流 · SSH 隧道 · P2P 信封)"]
            PTY_TRANSPORT["PTY / TTY 伪终端通道 (伪终端会话 · 窗口尺寸 · 进程监督)"]
        end

        CONVERSATIONS --> DB_STORAGE
        STRATEGIES --> DB_STORAGE
        AGENTS --> NET_TRANSPORT
        AGENTS --> PTY_TRANSPORT
        CONVERSATIONS --> SECRET_CUSTODY
        AGENTS --> DYNAMIC_CONFIG
    end

    subgraph LAYER4["4. Native 原生系统适配层 (Native OS / System Adaptation Layer)"]
        MACOS["macOS / Darwin<br/>Swift/ObjC · Keychain · LocalAuth · Launchd · POSIX PTY · Firmlink · OrbStack"]
        WINDOWS["Windows / Win32<br/>PowerShell · MSVC · WinCred · ConPTY/NamedPipe · Registry · %APPDATA%"]
        LINUX["Linux / Ubuntu<br/>GNU 工具链 · D-Bus Secret Service · XDG 规范 · Linux PTY · Signals"]
        COMMON_OS["跨平台系统工具<br/>OpenSSH 批量隧道 · 进程监督阶梯 (SIGTERM/KILL) · 环境变量脱敏与沙盒"]
    end

    LAYER1 --> LAYER2
    LAYER2 --> LAYER3
    SECRET_CUSTODY --> LAYER4
    NET_TRANSPORT --> LAYER4
    PTY_TRANSPORT --> LAYER4
    DB_STORAGE --> LAYER4
    DYNAMIC_CONFIG --> LAYER4
```

---

## 层次与模块职责边界

| 层次 | 架构模块 | 职责边界 |
|:---|:---|:---|
| **第 1 层：Flutter 用户外观层** | Flutter 用户界面 (Shell / UI) | 负责页面渲染、导航、用户交互、外观呈现与安全摘要展示。不包含核心业务处理逻辑（现有少量残留逻辑后续逐步下移）。 |
| **第 2 层：Bridging Contract 桥接协议层** | 桌面 RPC 契约 | 负责 Flutter 与 Rust 间双向通信契约。桌面端使用 JSON-RPC 2.0 传递类型化的方法调用，命令编码由原生客户端通信层负责。 |
| **第 3 层：Rust 业务领域 (Domain Core)** | 统一 Conversation 领域 | 单聊/群聊、Human/Agent Membership、结构化 Event 与按 Membership 派发的唯一持久化权威；原生运行时位置保持私有。 |
| | Acativa 策略领域 | 独立于 Conversation 历史的不可变包版本、JSON Graph 校验、绑定、准确授权、持久化运行归约与有界效果调度。 |
| | 智能体适配器与运行时 | 转换注册表所列的本机智能体接口（ACP、app-server、CLI、RPC）及虚拟机发现协议连接。 |
| **第 3 层：Rust 基础设施 (Infrastructure)** | 数据库存储 (SQLite WAL) | 唯一数据持久化引擎，提供 ACID 事务、强类型迁移、复合索引检索。 |
| | 动态配置文件系统 | 运行时配置解析、热重载/动态感知、确定性优先级合并（CLI > 环境变量 > 用户清单 > 系统默认）。 |
| | 密钥管理门面 | 统一安全凭据与加解密门面，直接叠加在第 4 层原生密钥库（Keychain/WinCred/Secret Service）之上。 |
| | 网络通信与传输 | HTTP/SSE 流式客户端、系统原生 Batch SSH 隧道、P2P 加密信封传输与连接生命周期。 |
| | PTY / TTY 伪终端通道 | 跨平台伪终端抽象、窗口尺寸同步、ANSI 序列流式捕获与进程退出监督阶梯（Grace $\to$ SIGTERM $\to$ SIGKILL）。 |
| **第 4 层：Native 原生系统适配层** | macOS 适配 | Swift/ObjC 桥接、Keychain 安全存储、`LocalAuthentication` 生物认证、Launchd 自启动、APFS/Firmlink 路径规范化、OrbStack CLI 探测。 |
| | Windows 适配 | PowerShell/Cmd 脚本安全包装、WinCred 凭据管理、ConPTY 伪控制台与命名管道、注册表自启动、宽字符环境。 |
| | Linux / Ubuntu 适配 | GNU 工具链、D-Bus Secret Service（与 Ephemeral 内存回退）、XDG Base Directory/Autostart、POSIX PTY 与信号监督。 |
| | 通用系统工具与沙盒 | OpenSSH 批处理模式隧道、`process_supervisor.rs` 进程阶梯监督（Grace $\to$ SIGTERM $\to$ SIGKILL）、安全环境变量脱敏。 |

---

## Native 原生系统适配边界

共享 Rust 功能核心和 Flutter 外观层保持跨平台中立。第 4 层「Native 原生系统适配层」负责不同操作系统与平台底层的专用脚本、API 与工具链对接：

| 平台 / 工具域 | 原生系统适配具体职责 |
|:---|:---|
| **macOS (Darwin / Swift / Unix)** | 1. **安全与在场**：`Security.framework` (Keychain Services) 与 `LocalAuthentication.framework` (Touch ID / Apple Watch 授权)；<br>2. **守护与自启动**：`~/Library/LaunchAgents/` 下的 launchd plist 管理与 `launchctl bootstrap / bootout` 调度；<br>3. **终端与沙盒**：POSIX PTY (`openpty`, `termios`, `ioctl(TIOCSCTTY)`, `winsize`)、APFS Firmlink 系统卷与数据卷映射；<br>4. **虚拟机探测**：OrbStack 本地 Unix Domain Socket 探测与 `orb` CLI 发现。 |
| **Windows (Win32 / PowerShell / MSVC)** | 1. **凭据与存储**：Windows Credential Manager (WinCred `CredReadW`/`CredWriteW`) 安全密钥保管；<br>2. **终端与控制台**：Windows Pseudo Console API (ConPTY: `CreatePseudoConsole`) 与 Windows Named Pipes 命名管道；<br>3. **启动与注册表**：Windows 注册表自启动键 (`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`) 与任务计划程序；<br>4. **脚本包装**：PowerShell / Cmd 脚本包装 (`Get-Command`, `.cmd`/`.ps1`)、参数安全转义与宽字符路径解析。 |
| **Linux / Ubuntu (GNU / POSIX / D-Bus)** | 1. **密钥服务**：D-Bus Freedesktop Secret Service 规范（libsecret / GNOME Keyring / KWallet）及无环境时的内存临时存储（Ephemeral Store）；<br>2. **系统规范**：XDG Base Directory 规范（`$XDG_DATA_HOME`, `$XDG_CONFIG_HOME`）与 XDG Autostart (`~/.config/autostart/*.desktop`)；<br>3. **终端与进程**：Linux PTY (`forkpty`, `ptsname`, `grantpt`)、标准信号捕获与 `/proc` 进程树观测。 |
| **跨平台通用系统工具** | 1. **网络隧道**：OpenSSH 批处理模式（`ssh -o BatchMode=yes -o StrictHostKeyChecking=yes`）无交互式安全隧道；<br>2. **进程监督**：`process_supervisor.rs` 监督阶梯（Grace Period $\to$ SIGTERM $\to$ SIGKILL）与环境变量安全脱敏白名单。 |

---

## 细分领域架构索引

为了保持四大架构分层的清晰性，各个细分功能领域拥有独立的架构与协议文档：

| 细分领域 | 所属层级 | 架构 / 协议文档 | 职责概述 |
|:---|:---|:---|:---|
| **前后端交互契约** | 第 2 层：桥接协议层 | [CLIENT-NATIVE-INTERACTION.md](CLIENT-NATIVE-INTERACTION.md) | 桌面端命令与基于 stdio 的 JSON-RPC 2.0 |
| **原生 CLI** | 第 2 层：本地应用边界 | [NATIVE-CLI.zh-CN.md](NATIVE-CLI.zh-CN.md) | 注册表生成的命令、持久原生方法与独立 MCP 进程生命周期 |
| **统一 Conversation 垂直领域** | 垂直切片 (第 1 ~ 4 层) | [CONVERSATION-DOMAIN.zh-CN.md](CONVERSATION-DOMAIN.zh-CN.md) | 前后端双向绑定、单聊基石与群聊协同封装、状态机驱动与端到端时序流 |
| **智能体适配器与运行时架构** | 第 3 层：功能核心层 | [AGENT-ADAPTERS-ARCHITECTURE.zh-CN.md](AGENT-ADAPTERS-ARCHITECTURE.zh-CN.md) | 由注册表推导的驱动分类、标准协议(ACP/RPC/PTY)与私有协议(Codex/OpenCode)归一化 |
| **Rust 基础设施与对外交互层** | 第 3 层：基础设施与边界 | [RUST-INFRASTRUCTURE-LAYER.zh-CN.md](RUST-INFRASTRUCTURE-LAYER.zh-CN.md) | 数据库存储 (SQLite WAL)、动态配置、密钥管理、网络传输、PTY/TTY |
| **Acativa 策略** | 第 3 层：功能核心层 | [ACATIVA.zh-CN.md](../functionality/ACATIVA.zh-CN.md) | 不可变 Graph 版本、路由决策与持久化运行归约 |
| **下属智能体 MCP** | 外部协议适配器 | [subagent-mcp.zh-CN.md](../protocols/subagent-mcp.zh-CN.md) | 独立构建的 MCP 进程通过原生 CLI 提供获准远程调用的 Subagents 子集 |
| **语义对话与历史编目** | 第 3 层：功能核心层 | [semantic-conversation.md](../protocols/semantic-conversation.md) | 注册表所列 Agent 协议转换、厂商历史目录发现与只读回放 |
| **安全与数据边界** | 第 3 层：功能核心层 | [SECURITY-AND-DATA-BOUNDARY.zh-CN.md](SECURITY-AND-DATA-BOUNDARY.zh-CN.md) | 虚拟机探测隔离、端点保护预览、平台密钥保管与数据零信任 |
| **扩展平台** | 第 3 层：功能核心层 | [EXTENSION-PLATFORM.md](EXTENSION-PLATFORM.md) | 扩展契约、Profile、载体、生命周期、内核决定与包自描述兼容列表 |
| **部署 Profile** | 第 3 层：功能核心层 | [DEPLOYMENT-PROFILES.md](DEPLOYMENT-PROFILES.md) | 安装 Profile、安装闭包、能力归属与第一方包规则 |
| **原生系统平台桥接** | 第 4 层：原生适配层 | `crates/lico/src/platform/`（Lico-CLI） | macOS、Windows、Linux 底层 OS API 与工具链实现 |

---

## 仓库结构

| 路径 | 用途 |
|:---|:---|
| `apps/desktop/` | Flutter 桌面客户端（第 1 层与部分第 2 层） |
| `packages/` | 客户端自有包工具与契约（第 2 层） |
| `schemas/client_bridge/` | Desktop 自有 client bridge 契约 schema |
| `tests/` | 使用合成数据的契约和边界测试 |
| `tools/` | 可复用的构建与验证工具 |
| `docs/` | 架构、功能、协议与工作流文档 |

Rust workspace——`crates/lico/`（Rust 客户端核心、命令与平台桥接，
第 3 层与第 4 层）以及 gateway、workflow、conversation、agent-runtime、
platform-bridge、endpoint-core、protocol-binding、client-state、adapter 与
convergence crate——位于组件仓库
[Lico-CLI](https://github.com/LicoLand/Lico-CLI)。本仓库消费其交付的
二进制与包载荷，不携带也不构建 Rust 源码。

计划、临时脚本、本地技能、原始证据和运行时数据属于本地工作材料，不进入公开源码。

---

### 原生边界

会话服务使用具名原生端口。平台适配器负责选择生成的 RPC 方法并编码，
通用命令执行拒绝有状态会话命名空间。Flutter 渲染、原生执行和独立 MCP
模块通过各自所属契约独立演进。[客户端原生边界](CLIENT-NATIVE-INTERACTION.md)
与[原生 CLI](NATIVE-CLI.zh-CN.md)定义这些契约及传输所有权。

### 展示边界

> **功能层产生语义；Renderer 产生像素。**
>
> **Projection 描述当前是什么；Renderer 决定它长什么样。**
>
> **Intent 描述用户想做什么，而不是点击了哪个 Widget。**
>
> **任何不改变用户语义的 UI 重构，都不得要求修改 Functional Core。**

Flutter renderer 消费具名、不可变的语义
Binding；功能级 producer 只读取最小 Application owner，并抑制相等投影。
Application 状态使用同步 Dart stream，不依赖 Flutter notifier 或生命周期类型。

```mermaid
flowchart LR
    A["无 Flutter 依赖的 Application owner"] --> P["功能级 Projection producer"]
    P -->|"ProjectionUpdate + 可选 trace"| B["具名语义 Binding"]
    B --> R["Flutter renderer factory"]
    R -->|"语义 Intent"| I["功能级 intent adapter"]
    I --> A
    I -->|"一次性 Effect"| B
    C["ClientAppComposition"] --> A
    C --> P
    C --> B
    C --> R
```

可执行门禁所约束的依赖方向如下：

```mermaid
flowchart LR
    C["Composition Root"] --> A["Application runtime"]
    C --> P["Projection producer"]
    C --> B["Presentation Binding"]
    C --> F["Flutter Renderer"]
    P --> A
    P --> B
    F --> B
    A --> D["Domain + ports"]
    B --> K["Presentation Contract"]
    F --> K
```

图中刻意不存在 `Frontend → Application`；只有 Composition 拥有广泛 wiring 权限。

首轮目录图精确如下：

| 路径 | 已实现职责 |
|:---|:---|
| `packages/presentation_contract/lib/` | 仅依赖 SDK 的 projection、intent、effect 与 trace 原语 |
| `apps/desktop/lib/src/application/state/` | 与框架无关的可变 owner signal 及生命周期 |
| `apps/desktop/lib/src/application/features/layout/` | 布局偏好 mutation、持久化编排与选择状态 |
| `apps/desktop/lib/src/presentation/` | 十三个稳定具名 Binding，以及无 Flutter 依赖的 Functional、Layout、Appearance、Environment、Locale 语义 |
| `apps/desktop/lib/src/presentation/{layout,appearance,environment}/` | 不可变布局目录/投影、外观值、环境与 locale 值；禁止 repository、状态 owner 与生命周期 |
| `apps/desktop/lib/src/projections/<feature>/` | 从作用域 Application signal 到语义投影、带相等抑制的 adapter |
| `apps/desktop/lib/src/frontend/binding/` | Flutter 投影/effect 观察与有界因果帧遥测 |
| `apps/desktop/lib/src/frontend/{layout,appearance,environment}/` | Flutter 布局组件、renderer-local 布局状态、主题解析、viewport 与 locale 采集 |
| `apps/desktop/lib/src/frontend/` | 仅依赖 Binding 的 renderer；Flutter 局部状态与 adapter 仍由 renderer 持有 |
| `apps/desktop/lib/src/composition/features/<feature>/` | intent/effect adapter 与具体 producer 所有权 |
| `apps/desktop/lib/src/composition/` | Application owner、语义 Binding、遥测、布局 registry 与 renderer factory 的唯一汇合点 |

六个 Shell source 分别独立供给：Appearance、Locale、Layout、Environment、
Navigation 与 locale-neutral 的 Functional Status。主题构造只观察 Appearance，locale 解析只观察 Locale；
其余平面仅在 `MaterialApp` 下方重建。每个当前 destination 都通过且仅通过
一个具名 Binding 构造；共享 Conversation、Targets、Search 与 Chrome 能力
仍保持显式边界。

Renderer 门禁会解析 package、相对、export、part 与 conditional directive。
Frontend 只能依赖 Presentation、renderer-local 代码与结构上不可变的值契约；其它
不可变值模型只有真实出现在公共 Binding/Projection 签名中才允许使用。行为型 port、reader、
source、实现层和未分类内部根均 fail-closed。Viewport/Environment 采集不会进入
Application 状态；一次 resize 只发布一次 Environment 更新，并触发一次 Layout 解析。

### Flutter 渲染性能——维护要求

Lico 是桌面级智能体会话客户端，含流式内容、实时状态更新与复杂布局。
Flutter 渲染性能是一等架构关注点。

#### 强制实践

1. **先测量再优化**：始终在目标硬件上以 `--profile` 模式分析。用 Flutter DevTools
   Timeline 视图定位真实瓶颈（build、layout 或 paint 阶段）。

2. **最小化组件重建范围**：激进使用 `const` 构造器；把大组件拆成聚焦子组件，
   只让数据相关的子树重建。通过 `ProjectionBuilder` 绑定最窄语义切片；
   Appearance、Locale、Layout、Environment、Navigation 与 Status 的独立 source
   阻止无关 Shell 状态相互失效。

3. **保持 `build()` 廉价**：build 中无副作用、无 I/O、无重计算。每个 build 方法
   目标 < 100 行。复杂布局拆成独立 Widget。

4. **使用 `RepaintBoundary`**：隔离昂贵绘制区域（会话消息列表、流式内容区、
   图表/用量面板），避免重绘级联。

5. **长列表懒构建**：会话历史始终用 `ListView.builder` / `SliverList` + `itemBuilder`。
   图片按显示尺寸解码（`cacheWidth`/`cacheHeight`）。

6. **关键路径基准**：用 `flutter_driver` / `integration_test` + `Timeline.summary`
   的集成测试跟踪帧构建时间、光栅化卡顿与启动耗时。

#### 工具

| 工具 | 用途 | 用法 |
|:---|:---|:---|
| **Flutter DevTools 性能视图** | 帧时间线、重建计数、CPU 火焰图 | `flutter run --profile` 后打开 DevTools |
| **PerformanceOverlay widget** | 屏幕上实时显示 UI/GPU 线程帧时长 | 在 debug/profile 构建中启用 |
| **DevTools Widget 重建跟踪器** | 识别不必要重建的组件 | 启用 "Track Widget Rebuilds" |
| **DevTools 内存视图** | 堆分析、泄漏检测、快照对比 | 长会话期间持续监控 |
| **`flutter test --profile`** | CI 性能回归 | 以帧预算合规性把关 PR 合并 |
| **Impeller**（Flutter 3.x 起默认） | 硬件加速渲染引擎 | 默认启用；必要时用 `--enable-impeller` 分析 |

#### 性能预算

| 指标 | 目标 | 测量 |
|:---|:---|:---|
| 帧构建时间 | < 8ms（面向 120fps 显示器） | DevTools Timeline |
| 帧光栅化时间 | < 8ms | DevTools Timeline |
| 冷启动到首帧 | 目标硬件上 < 2s | integration_test Timeline |
| 会话消息流式 | 逐 token 渲染零卡顿 | 手动 profile + DevTools |
| 每帧组件重建数 | 典型交互 < 50 个组件 | DevTools 重建跟踪器 |

#### 何时排查

- DevTools 时间线中任何超过 16ms 的帧
- 会话流式渲染出现可见卡顿
- 导航动画跌破 60fps
- 单次会话期间内存增长 > 50MB

---
