# 晴雨二号 · Qingyu2

用中文写 LaTeX，在本机生成原文和英文两份 PDF。左侧编辑，右侧预览。切换到英文排版时，中文源码保留在原文件里。

[**播放 51 秒演示**](https://friendlycamel.github.io/Qingyu2/)　·　[下载 MP4](https://raw.githubusercontent.com/friendlyCamel/Qingyu2/main/docs/demo.mp4)　·　[安装与使用](docs/guide.md)　·　[从源码构建](docs/build.md)

[![晴雨二号演示。编辑公式、插入图片与表格、生成英文 PDF，点击播放完整视频](docs/preview.gif)](https://friendlycamel.github.io/Qingyu2/)

## 1.3.0 新增 AI 协作

通过 **AI 协作** 接入本机 MCP 客户端。可只共享选中的文字，在编辑器中逐条审阅建议，继续打字会让旧建议失效。[连接与试写指南](docs/agents.md)

共享默认关闭。核对配对码后按需授权，最长 15 分钟。客户端可能把授权文字发送给外部模型。[完整更新记录](CHANGELOG.md)

## 安装

| 设备 | 下载 1.3.0 | 安装方式 |
| --- | --- | --- |
| Windows 10 / 11 x64 | [Windows 安装包](https://github.com/friendlyCamel/Qingyu2/releases/download/v1.3.0/Qingyu2-Windows-x64-Setup.exe) | 双击安装。包含排版引擎、常用宏包、字体和离线翻译模型。 |
| Apple 芯片 Mac | [macOS 压缩包](https://github.com/friendlyCamel/Qingyu2/releases/download/v1.3.0/Qingyu2-macOS-arm64.zip) | 安装 [MacTeX](https://tug.org/mactex/)，解压后将「晴雨貳号」移到「应用程序」。英文编译需 macOS 26.4 或更高版本和本机翻译语言包。 |

[全部版本与 SHA-256 校验值](https://github.com/friendlyCamel/Qingyu2/releases) · Windows 安装包没有发布者签名。Mac 版采用本地签名，未经 Apple 公证。请从本仓库下载并核对校验值。

## 试写一段

1. 打开内置的简谐振动示例。关闭「中译英」，先看原文排版。
2. 改一行正文，按 Windows 的 **Ctrl+R** 或 Mac 的 **⌘R**。成功后会直接更新 `main.pdf`，错误不会覆盖上次的 PDF。
3. 打开「中译英」生成 `main-en.pdf`。在源码中写一行 `% !EN 简谐振动 = Simple Harmonic Motion` 即可固定专业术语。
4. 勾选「自动编译」，停笔后会自动保存并排版。需要单独保留一版时，点「导出」。

可插入 PNG、JPEG、单页 PDF、公式、矩阵和表格，支持从 Excel 粘贴数据。翻译处理常见正文、标题和图注，保留公式、标签和图片路径。图片内的文字、特殊宏及外部文献库可能需要另行处理。两个平台采用不同的翻译引擎，提交文稿前请核对译文。

## 代码与许可

- [Windows](windows/) 使用 Python、Qt、Tectonic、PDFium 和 OPUS-MT。[第三方许可与来源](windows/NOTICE.txt)
- [macOS](macos/) 使用 Swift、AppKit、PDFKit、系统翻译和 XeLaTeX。
- 本项目原创内容采用 [MIT + NO CLAUDE，MITNC-1.0](LICENSE)。该协议对 Anthropic 及其关联方等列明对象设有限制，详情见第 2 条，包括独立使用者的例外。[协议来源](https://github.com/the-shop/mitnc)。第三方依赖、字体及模型各自遵循原许可。

请勿将个人文稿、编译结果或私有术语表提交到公开仓库。提交问题时请用能复现现象的最小示例。
