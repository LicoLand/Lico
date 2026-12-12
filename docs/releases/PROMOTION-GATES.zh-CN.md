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

## 更新 CLI 锁定版本

运行 `npm run client:pin:cli` 验证并锁定最新的稳定版 CLI。加上
`-- --version X.Y.Z --stage` 可选择指定版本，并为当前主机暂存已验证的伴生二进制。
命令要求稳定版清单具有双重签名，且归档摘要相符。若已锁定的目标不再发布，命令会拒绝更新，
除非传入 `--allow-target-drop`。提交前请审查锁定文件的改动。

## macOS 本地安装

先暂存锁定的 LicoUp-CLI 伴生二进制，再安装桌面客户端：

```sh
npm run client:stage:cli
npm run client:install:macos -- --launch
```

安装器构建 macOS 应用包、对每一层执行 ad-hoc 签名、替换
`/Applications/LicoUp.app`，并用一次性数据目录对装好的 custody 助手做冒烟
检查。`LICOUP_CLI_BIN` 可指定确切的 CLI 二进制；未指定时会重新以 release
模式构建同目录的 LicoUp-CLI 检出，确保安装的应用不会打包过期伴生二进制。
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

1. 核对应用包标识、生产授权项、描述文件及内嵌隐私清单。由内向外签名所有嵌套代码，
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
软件包来源及其独立资产发布时使用的载荷角色。发布契约测试会枚举已提交的
软件包目录与声明来源，使集合在客户端/组件仓库拆分两侧都保持构造上的完备。
软件包载荷在各自独立授权的步骤中准备与发布；它们不属于上述客户端发布
草稿，客户端构建也不会签名或发布它们。
