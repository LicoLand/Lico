# LicoUp 运行手册

本手册说明桌面客户端的依赖、运行和验证流程。

## 快速开始

1. 在 Apple 芯片 Mac 上，从仓库根目录准备 Flutter 依赖，并暂存与桌面端 `productVersion` 一致的稳定版 CLI：
   ```bash
   npm run client:get
   npm run client:stage:cli
   ```
   若对应归档不可用，仅在本地开发启动时可跳过 `client:stage:cli`，将 `LICOUP_CLI_BIN` 指向版本匹配的开发构建。
   [发布打包](releases/PROMOTION-GATES.zh-CN.md) 必须使用官方归档。
2. macOS 开发版和已安装的应用默认使用已保存的数据位置或 `~/.lico-up`。`npm run client:run:macos -- --data-home <dir>` 优先于 `LICOUP_HOME`；显式指定的专用目录使用 `0700` 权限。自动化测试始终在全新的临时 `LICOUP_HOME`（`0700`）中运行，不接触日常数据。
   ```bash
   npm run client:run:macos
   ```
3. 使用 `npm run client:install:macos -- --launch` 一键构建、安装并启动。
4. 执行完整验证：
   ```bash
   npm run verify
   ```
