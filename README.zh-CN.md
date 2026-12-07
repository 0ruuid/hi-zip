<p align="center">
  <img src="./assets/readme/hero2.svg" width="100%" alt="HiZip — macOS 压缩包工具">
</p>

# HiZip

在 macOS 上浏览、预览、编辑和解压压缩包，无需先解压全部内容。

[English](./README.md) · **简体中文** · [下载 DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [更新日志](./CHANGELOG.md)

![HiZip 浅色界面中的压缩包文件列表与文本预览](./assets/readme/app/browser-light-zh-CN.png)

<details>
<summary>更多截图</summary>

**浏览压缩包 · 深色模式**

![HiZip 深色浏览界面与右侧预览区](./assets/readme/app/browser-dark-zh-CN.png)

**创建压缩包**

![HiZip 创建压缩包界面中的待压缩文件与格式选项](./assets/readme/app/create-dark-zh-CN.png)

</details>

## 安装

1. 下载 [DMG](https://github.com/0ruuid/hi-zip/releases/latest)，打开后将 HiZip 拖到「应用程序」。
2. 从「应用程序」打开 HiZip。GitHub 上的 DMG 未经 Apple 公证；首次打开若收到系统警告，请参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

**系统要求：macOS 14 或更高版本。**

## 主要功能

- **免解压浏览和预览**：直接查看压缩包内容，按空格使用快速查看。
- **直接编辑支持的归档**：添加、移动、重命名、删除项目或新建文件夹，也可以将外部应用保存的修改写回归档。
- **按需解压**：只提取需要的文件，或直接拖出；`.app` 等 macOS 软件包作为整体处理。
- **创建压缩包**：从文件或文件夹创建，支持选择格式和为 ZIP 设置密码。

## 访达与归档轮盘

在访达选中文件后，选择「**服务 → HiZip 归档轮盘**」。用方向键选择，回车或点击确认，Esc 取消。

| 操作 | 结果 |
| --- | --- |
| 压缩 | 在所选项目旁自动命名并创建压缩包，不打开主窗口。 |
| 浏览 | 在 HiZip 中打开单个压缩包。 |
| 解压 | 选择解压目标文件夹。 |

在「**HiZip → 设置 → 归档轮盘**」可录入快捷键或选择双击修饰键。两种键盘触发都需要辅助功能权限，在 HiZip 运行且访达位于前台时生效。通过访达「服务」呼出轮盘不需要此权限。

## 支持格式

| 操作 | 格式 |
| --- | --- |
| 浏览 / 解压 | ZIP、7z、RAR / RAR 5（含密码保护）、TAR、GZ、BZ2、XZ、TGZ、TBZ2、TAR.XZ |
| 编辑 | 未加密的 ZIP、7z、TAR、TAR.GZ、TAR.BZ2、TAR.XZ |
| 创建 | ZIP（可选 AES-256 加密）、7z、TAR、TAR.GZ、TAR.BZ2、TAR.XZ |

## 开发

需要 Xcode 16.4 或更高版本。运行测试：

```bash
xcodebuild test -project HiZip.xcodeproj -scheme HiZip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

安装 `create-dmg` 后，运行 `./Scripts/build-dmg.sh 0.11.0` 可构建本地安装包。[发布工作流](./.github/workflows/release.yml) 从 `vX.Y.Z` 标签构建 DMG 和 SHA-256 校验文件。

HiZip 使用 SwiftUI 和 AppKit。归档读写基于 libarchive，RAR 和 RAR 5 由内置的 XADMaster 工具处理。

## 许可证与反馈

[Apache License 2.0](./LICENSE) · [第三方许可](./THIRD-PARTY-NOTICES.md) · [提交问题](https://github.com/0ruuid/hi-zip/issues)
