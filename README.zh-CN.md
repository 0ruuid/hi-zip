<p align="center">
  <img src="./assets/readme/hero2.svg" width="100%" alt="HiZip — 原生 macOS 压缩包工作台">
</p>

# HiZip

在不全量解压的情况下预览压缩包内容、取出单个文件，并编辑支持的压缩包。

[下载最新 DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [更新日志](./CHANGELOG.md) · [English](./README.md)

1. 下载[最新 DMG](https://github.com/0ruuid/hi-zip/releases/latest)。
2. 打开 DMG，将 HiZip 拖到「应用程序」。
3. 启动 HiZip，然后打开压缩包；也可以在访达中选中文件后使用 HiZip 服务。

系统要求：macOS 14 或更高版本。

签名和公证状态因发布版本而异。如果 macOS 首次打开时显示警告，请参考 [Apple 的 Gatekeeper 说明](https://support.apple.com/zh-cn/102445)。

![HiZip 浅色模式中的压缩包浏览界面，显示文件树、预览栏和选中项目的解压操作](./assets/readme/app/browser-light-zh-CN.png)

<details>
<summary>更多界面</summary>

![HiZip 深色模式中的压缩包浏览界面](./assets/readme/app/browser-dark-zh-CN.png)

![HiZip 创建压缩包界面和格式选择](./assets/readme/app/create-dark-zh-CN.png)

</details>

## 在一个窗口中处理压缩包

HiZip 将压缩包呈现为文件树，并在旁边显示选中项目的 Quick Look 预览。你可以只处理需要的项目，不必先解压整个压缩包。

- 浏览压缩包、预览文件，并解压选中的项目或整个压缩包。
- 编辑支持的未加密压缩包：添加、移动、重命名、删除项目和新建文件夹。支持拖入或拖出文件，也可以将外部应用保存的修改写回支持的压缩包。
- 从文件或文件夹创建压缩包。创建 ZIP 时可选 AES-256 加密。

## 访达操作

在访达中选中文件或压缩包后，HiZip 提供：

- **服务 → 用 HiZip 压缩**：在所选项目旁自动命名并创建压缩包。
- 对选中的压缩包使用 **服务 → 用 HiZip 解压**：将内容解压到该压缩包旁。
- **服务 → HiZip 归档轮盘**：从快捷操作菜单中选择压缩、浏览或解压。

使用方向键、回车或 Esc 操作轮盘，也可以在「**HiZip → 设置 → 归档轮盘**」中录入快捷键或配置双击修饰键。键盘触发需要辅助功能权限；通过访达「服务」调用不需要。实体修饰键双击尚未跨 macOS 版本验证；若无响应，请使用录入的快捷键或访达服务。

## 支持格式

| 格式族 | 浏览和解压 | 创建 | 编辑 |
| --- | --- | --- | --- |
| ZIP | ✓ | ✓ | 仅未加密 |
| 7z | ✓ | ✓ | 仅未加密 |
| RAR / RAR 5 | ✓ | — | — |
| GZ（纯压缩流） | ✓ | — | — |
| BZ2（纯压缩流） | ✓ | — | — |
| XZ（纯压缩流） | ✓ | — | — |
| TAR | ✓ | ✓ | 仅未加密 |
| TAR.GZ / TGZ | ✓ | ✓ | 仅未加密 |
| TAR.BZ2 / TBZ2 | ✓ | ✓ | 仅未加密 |
| TAR.XZ / TXZ（`.tar.xz`、`.txz`） | ✓ | ✓ | 仅未加密 |

纯 GZ、BZ2 和 XZ 流只包含压缩数据；TAR.GZ/TGZ、TAR.BZ2/TBZ2 和 TAR.XZ/TXZ 则是使用压缩过滤器的 TAR 归档。编辑仅适用于未加密的压缩包。带密码和加密压缩包是只读的：在支持的情况下可以浏览、预览和解压，但不能编辑。RAR / RAR 5 仅支持浏览、预览和解压。只有创建 ZIP 时才可选 AES-256 加密。

## 运行与开发

在 Xcode 中打开 `HiZip.xcodeproj`，选择 `HiZip` scheme，然后运行应用。HiZip 支持 macOS 14 或更高版本。当前 CI 和发布流程使用 Xcode 16.4。

从仓库根目录运行测试：

```bash
xcodebuild test \
  -project HiZip.xcodeproj \
  -scheme HiZip \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO
```

构建本地 DMG 前安装 `create-dmg`，并传入发布版本号。打包脚本开始前会清空 `build/`：

```bash
./Scripts/build-dmg.sh <version>
```

HiZip 使用 SwiftUI 和 AppKit 构建工作台，使用 libarchive 处理核心归档读写，并通过内置 XADMaster 工具支持 RAR 和 RAR 5。

## 反馈与许可证

遇到问题或有功能建议，请[提交 Issue](https://github.com/0ruuid/hi-zip/issues)。

HiZip 使用 [Apache License 2.0](./LICENSE) 发布。内置依赖的许可信息见[第三方许可说明](./THIRD-PARTY-NOTICES.md)。
