<p align="center">
  <img src="./assets/readme/hero2.svg" width="100%" alt="HiZip —— macOS 压缩包工具：不解压，直接浏览压缩包内容">
</p>

<p align="center">
  <a href="./README.md">English</a> · <strong>简体中文</strong>
</p>

## 简介

HiZip 是一款 macOS 压缩包工具，支持浏览、预览、编辑、解压和创建压缩包。

## 下载

[下载最新 DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [查看所有 Release](https://github.com/0ruuid/hi-zip/releases)

HiZip 目前提供 macOS 14 或更高版本的 DMG。未签名版本首次打开时，请在 Finder 中右键点击应用并选择“打开”；如果仍被 Gatekeeper 拦截，可在“系统设置 → 隐私与安全性”中确认打开。也可以执行：

```bash
xattr -d com.apple.quarantine /Applications/HiZip.app
```

## 功能

- **免解压浏览**：打开压缩包即可像访达一样浏览内容，无需先解压
- **快速预览**：选中文件即可预览，也可以按空格键快速查看
- **直接编辑归档**：在支持的压缩包中添加、移动、重命名和删除项目，或新建并命名文件夹。外部编辑器保存的修改也可写回归档。
- **按需解压**：解压全部内容或只选择需要的文件，也可以直接拖出
- **创建压缩包**：拖入文件即可创建压缩包，支持整理内容和设置密码
- **便捷操作**：支持在访达中右键压缩与解压，并提供多语言和常用设置

## 展示

![HiZip 浅色浏览界面：展开压缩包内的文件夹，并在右侧预览文本文件](./assets/readme/app/browser-light-zh-CN.png)

<details>
<summary>更多截图：深色模式与创建压缩包</summary>

### 浏览压缩包 · 深色模式

![HiZip 深色浏览界面，显示归档文件列表与预览区](./assets/readme/app/browser-dark-zh-CN.png)

### 创建压缩包

![HiZip 创建压缩包界面，显示待压缩文件和归档格式选项](./assets/readme/app/create-dark-zh-CN.png)

</details>

## 支持格式

| 操作        | 格式                                                                    |
| ----------- | ----------------------------------------------------------------------- |
| 浏览 / 解压 | zip、7z、rar / RAR 5（含密码保护）、tar、gz、bz2、xz、tgz、tbz2、tar.xz |
| 编辑        | 未加密的 zip、7z、tar、tar.gz、tar.bz2、tar.xz |
| 创建        | zip（可选 AES-256 加密）、7z、tar、tar.gz、tar.bz2、tar.xz              |

## 系统要求

macOS 14 或更高版本

## 开发

需要 Xcode 16.4 或更高版本。直接构建 App：

```bash
xcodebuild -project HiZip.xcodeproj -scheme HiZip -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

构建本地 DMG（版本号必须使用 `X.Y.Z` 格式）：

```bash
./Scripts/build-dmg.sh 0.10.0
```

发布流程由 `.github/workflows/release.yml` 驱动。推送形如 `v0.10.0` 的 tag 后，Actions 会校验项目版本和双语更新日志，构建 DMG 并创建 GitHub Release。

## 安装提示

HiZip 目前未使用 Apple Developer ID 签名或公证。首次打开时如被 macOS 拦截，请在 Finder 中右键点击 HiZip，选择“打开”，再按系统提示确认即可。

## 架构

- `HiZip/Core/ArchiveEngine.swift`：基于 libarchive 的归档读写核心；RAR / RAR 5 由内置 XADMaster helper 处理。
- `HiZip/Core/ArchiveService.swift`：统一归档、临时解压和预览文件服务边界。
- `HiZip/Core/ArchivePath.swift`：安全路径规范化、选择去重和拖出路径计算。
- `HiZip/Models/AppState.swift` 与 `HiZip/Views/`：主线程 UI 状态和界面编排。
- `HiZipTests/`：格式识别、路径处理和归档读写测试。

## 许可证

HiZip 使用 Apache License 2.0 开源。libarchive、XADMaster 和 UniversalDetector 的许可说明见 [`THIRD-PARTY-NOTICES.md`](./THIRD-PARTY-NOTICES.md)。

## 反馈

[提交 Issue](../../issues)
