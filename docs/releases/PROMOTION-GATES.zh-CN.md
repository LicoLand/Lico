# 客户端分支晋升与 macOS 直发制品

[文档索引](../README.md) · [English authority](PROMOTION-GATES.md)

英文文档是规范事实来源。GitHub 默认分支继续保持为 `release`；默认分支与已验证
源码的晋升方向是两个独立概念。

## 晋升模型

`nightly` 是持续开发的集成主干。源码晋升只有一步：`nightly` → `release`。
将受保护的 `release` 分支直接快进（fast-forward）到已验证的 `nightly` 提交；
不做 squash、不做 rebase、不生成 merge commit。`release` 拒绝删除和非快进更新，
并要求该提交通过 `verify` 检查。若无法快进，应停止晋升，不得改写任一分支的历史。

推送到 `nightly` 或 `main`，或向这两个分支发起 Pull Request 时，会运行 `verify-core`。
晋升前，将同一提交推送到 `macos-release-candidate` 或 `release-candidate/` 下的分支，
并在该提交上通过完整的 `verify` 检查。

每次晋升前须核验本次推送的确切引用变更，通过后方可从干净的本地检出推送。
发布切分期间不得改动 Rulesets、必需
检查名称或默认分支。一份快照切分后，不得把更晚的 `nightly` 再并入同一轮
正在进行的公开发布。

## 桌面端与 CLI 同版本发布

桌面端打包前，须先在 `LicoLand/LicoUp-CLI` 发布官方稳定版 `v<version>`，其中
`<version>` 取自 `tools/client-version.json` 的 `productVersion`。桌面端与 CLI
使用相同的产品版本号，构建号各自独立。桌面端的 Stable 和 Nightly 构建均使用该
CLI 标签，不使用 `latest`，也无需在源码中维护 CLI 摘要文件。

运行 `npm run client:stage:cli` 为当前主机暂存 CLI。暂存和发布打包时，须确认该版本的
`licoup-cli-update-1` 清单未过期，且离线根和在线通道的两份 Ed25519 签名均有效。
目标平台归档的 SHA-256 必须同时与签名清单和随附的 `.sha256` 文件一致，归档内
`contract.json` 中的目标平台和 CLI 版本也必须与请求一致。若缺少对应版本或目标平台的
归档，或任一校验失败，应停止操作。发布打包不允许覆盖 CLI 来源或版本。

## macOS 本地安装

在 Apple 芯片 Mac 上本地安装时，将 LicoUp-CLI 检出到本仓库旁边，再运行：

```sh
npm run client:install:macos -- --launch
```

安装器构建 macOS 应用包、对每一层执行 ad-hoc 签名、替换
`/Applications/LicoUp.app`，并用一次性数据目录对装好的 custody 助手做冒烟
检查。默认情况下，安装器以 release 模式构建相邻检出中的 `licoup`。没有相邻检出时，
请将 `LICOUP_CLI_BIN` 指向安装器暂存目录之外已构建的 `licoup`。只运行
`client:stage:cli` 不会为安装器选定输入。
安装保留个人历史、设置、密钥及其他用户数据。

## macOS 直发制品

Stable 更新通道从干净的 `release` 检出构建，提交必须与已接受的 `origin/release`
修订一致。Nightly 从干净的 `nightly` 检出构建，对应已接受的 `origin/nightly` 修订。
确认 `verify` 已在该提交上通过；发布 Nightly 时，在候选分支上运行此检查。
两份更新清单都标明通道和迁移边界。只有当 Stable
版本严格高于已安装的 Nightly 版本且不是预发布版本时，客户端才可切换至 Stable。

在 macOS 上从仓库根目录运行本地预检和测试，前三条命令全部通过后才构建应用包：

```sh
node tools/scripts/macos-release/gate-source.mjs &&
node tools/scripts/macos-release/gate-release-policy.mjs &&
node --test tools/scripts/macos-release/release.test.mjs &&
node tools/scripts/macos-release/build.mjs
```

1. 核对主应用与密钥托管 helper 的包标识和生产授权项，分别嵌入匹配的描述文件。
   签名前将 `PrivacyInfo.xcprivacy`、隐私政策、许可证、项目及第三方开源声明放入应用包。
   由内向外签名所有嵌套代码，
   最后签名 `LicoUp.app`；使用 **Developer ID Application**，启用 Hardened Runtime
   并附安全时间戳。验证全部签名后，将应用打包为 ZIP 提交公证。获接受后审阅日志，
   在应用上装订并验证票据，确认应用通过 Gatekeeper 检查。
2. 从全新的 `build/macos-release/` 输出目录开始，运行 `node tools/scripts/macos-release/package-artifacts.mjs`。
   脚本将已装订的应用打包为 `LicoUp-macos-arm64-update.zip`，并将同一应用连同许可证、开源声明和隐私政策
   放入 `LicoUp-macos-arm64.dmg`。若已装订的应用不在构建路径，请用 `--app <path>` 指定。
   对 DMG 签名并提交公证；获接受后审阅日志，装订并验证票据，再通过 Gatekeeper 检查。
3. 运行 `node tools/scripts/macos-release/package-artifacts.mjs --checksums-only`，刷新两个 `.sha256`
   文件而不重新打包。将 `version` 设为
   `tools/client-version.json` 中的 `productVersion`；Stable 的 `tag` 为 `v${version}`，
   Nightly 的 `tag` 为 `nightly`。从仓库根目录签署绑定更新 ZIP 的清单：

   ```sh
   node tools/scripts/macos-release/write-update-manifest.mjs --tag "$tag" --repository LicoLand/LicoUp --version "$version"
   ```

   通过 `LICO_UPDATE_OFFLINE_ROOT_KEY` 和 `LICO_UPDATE_ONLINE_SIGNING_KEY` 提供离线根和在线通道的
   Ed25519 密钥。签名脚本会对照 `tools/client-update-public-keys.json` 核验两者。

仅在上述步骤全部完成后，才在冻结的 Stable 提交上创建不可变的 `v{version}` 标签，
发布名为 `LicoUp {version}` 的 GitHub Release。发布 Nightly 时，将滚动标签 `refs/tags/nightly`
指向本次构建所用且已通过验证的 `origin/nightly` 提交。先核对远程标签确实指向该提交，
**再替换** `nightly` GitHub 预发布版本的五项资产。两种通道都仅附上 `build/macos-release/` 下的以下文件：

- `LicoUp-macos-arm64.dmg` 和 `LicoUp-macos-arm64.dmg.sha256`
- `LicoUp-macos-arm64-update.zip` 和 `LicoUp-macos-arm64-update.zip.sha256`
- `LicoUp-update-manifest.json`

如 Stable 标签或资产有冲突，应停止发布，不得替换已发布的版本。匿名下载全部五项资产，
并与本地发布记录逐一核对摘要。从下载的 DMG 安装并确认应用启动后持续运行。收据记录冻结
修订、制品摘要、Apple 验证结果及安装与启动检查，不包含凭据、账户或设备标识、
本机路径、原始命令输出或运行时数据。

## 独立软件包资产

`tools/client-release-package-set.json` 声明第一方软件包集合：每项都给出
软件包来源及其作为独立资产发布时使用的载荷角色。
软件包载荷在各自独立授权的步骤中准备与发布；它们不属于上述客户端发布
草稿，客户端构建也不会签名或发布它们。
