# BlogDataset

用于可视化管理 `dream-oyh.github.io` 博客 JSON 数据库（游戏、单曲、专辑、中/英文书单）的 macOS 菜单栏常驻 SwiftUI 应用。

## 功能

- **菜单栏常驻 (`LSUIElement = true`)**：右上角图标弹出快捷面板，不占 Dock 空间。
- **结构化编辑**：支持游戏、专辑、单曲、中文书单、英文书单的增删改查、排序与搜索。
- **JSON 原子保存**：使用确定性 2 空格缩进格式（与 `JSON.stringify(x, null, 2)` 一致），`git diff` 干净。
- **Markdown 插槽联动**：自动读写 `game.md`、`music.md`、`read.md` 中对应容器内的 `<template #slot>` 评语，仅在内容改动时更新文件。
- **预览**：一键运行 `pnpm dev --port 8080` 并自动打开 `http://localhost:8080/`，退出应用时自动清理子进程。
- **部署**：弹窗预览 `git status --short` 后执行 `bash deploy_data.sh`，提交信息为 `update dataset YYYY-MM-DD HH:MM:SS`。
- **开机自启**：基于 `SMAppService.mainApp`，可在菜单栏或设置中一键开关（建议构建 Release `.app` 并放到 `/Applications`）。

## 运行方式

1. 首次使用 Xcode 前，先打开 Xcode 同意许可协议（或终端执行 `sudo xcodebuild -license accept`）。
2. 双击打开 `BlogDataset.xcodeproj`。
3. 点击左上角 Run（`⌘R`），右上角菜单栏会出现书本图标。
4. 首次读写 `~/Documents/dream-oyh.github.io` 时，在 macOS 弹窗中点击「允许」。

## 构建并安装到 /Applications

```bash
xcodebuild -project BlogDataset.xcodeproj -scheme BlogDataset -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/BlogDataset.app /Applications/
open /Applications/BlogDataset.app
```
