# LicoUp 运行手册

本文档说明 LicoUp 桌面客户端的依赖准备、沙盒运行与验证流程。

## 快速开始

1. 在 Apple 芯片 Mac 上，从仓库根目录准备 Flutter 依赖，并暂存与桌面端 `productVersion` 一致的稳定版 CLI：
   ```bash
   npm run client:get
   npm run client:stage:cli
   ```
   若对应归档不可用，仅在本地开发启动时可跳过 `client:stage:cli`，将 `LICOUP_CLI_BIN` 指向版本匹配的开发构建。
   [发布打包](releases/PROMOTION-GATES.zh-CN.md) 必须使用官方归档。
2. 在 macOS 隔离开发目录（`LICOUP_HOME=~/.lico-up-dev`）启动客户端：
   ```bash
   npm run client:run:macos
   ```
3. 执行完整验证：
   ```bash
   npm run verify
   ```
