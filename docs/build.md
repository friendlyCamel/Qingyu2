# 从源码构建

[首页](../README.md) · [发行版与使用说明](guide.md) · [许可证](../LICENSE)

下面的命令获取 1.3.0 发行版源码。请保留根目录中的 `mcp/tools.json`，两端共用这份工具定义。构建和测试使用仓库提供的模板，无需访问个人文稿。

```sh
git clone --branch v1.3.0 https://github.com/friendlyCamel/Qingyu2.git
cd Qingyu2
```

## Apple 芯片 Mac

准备含 macOS 26.4 或更新 SDK 的 Xcode、Python 3 和完整 [MacTeX](https://tug.org/mactex/)。脚本用 XeLaTeX 生成示例插图、编译 Swift 应用、进行本地签名并生成 ZIP。可在已安装中文和英语（美国）翻译语言包的 Mac 上追加翻译测试。

```sh
cd macos
./build.sh --test
# 也可连同翻译功能一起测试
./build.sh --test --translation
```

产物位于 `macos/build/`。主程序为 `晴雨貳号.app`，分发包为 `Qingyu2-macOS-arm64.zip`。自测在独立临时目录生成示例，检查原文编译、错误恢复和可选的英文编译。应用可从 Finder 启动。

## Windows x64 安装包

发行版从 macOS 交叉构建。构建端需要 Python 3.11 或更高、Pillow、curl、完整 TeX Live 2025（含 tlpkg/tlpobj）、Zig 和 NSIS。把 `xelatex`、`kpsewhich`、`zig`、`makensis` 放入 PATH。请使用支持 Windows 资源编译的 Zig。构建流程从 `windows/downloads.lock.json` 读取固定的下载地址与 SHA-256，并验证每个下载。正常使用编辑器无需这些构建工具。

```sh
# 从仓库根目录执行
python3 -m venv .venv
source .venv/bin/activate
python -m pip install pillow
python windows/build.py
```

- 可以用 `QINGYU_CACHE` 指定下载缓存目录。离线重建时按锁文件中的名称提前放好内容。
- 构建脚本会生成本地 TeX 资源包、模板 PDF 和 Windows 图标，然后调用 Zig 和 NSIS。若 Zig 自带的资源编译器无法启动，可以用 `QINGYU_RC` 指向单独构建的 Zig resinator，并以 `QINGYU_ZIG_LIB` 指定对应版本的 Zig lib 目录。
- 安装包位于 `windows/Qingyu2-Windows-x64-Setup.exe`。脚本会拒绝使用已有的 `windows/payload`，避免混入上一轮内容。重新构建时请使用新的工作目录。
- 安装后，在 PowerShell 中可执行以下命令。自测只处理临时示例，完成后在 `check.log` 末尾写入 `PASS`。

```powershell
$program = "$env:LOCALAPPDATA\Programs\Qingyu2\晴雨二号.exe"
Start-Process -FilePath $program -ArgumentList '--self-test' -Wait
Get-Content "$env:LOCALAPPDATA\Qingyu2\check.log" -Encoding UTF8
```

## 协作测试

两端自测均会用临时文稿和独立的本机通信地址验证授权、审阅、撤销和过期建议。还可从项目根目录执行以下命令，独立核对 stdio 握手、工具清单、参数检查和默认拒读。

```sh
python3 mcp/test_client.py macos/build/晴雨貳号.app/Contents/MacOS/Qingyu2 --mcp
```

```powershell
$root = "$env:LOCALAPPDATA\Programs\Qingyu2"
python mcp/test_client.py "$root\python.exe" -I -B "$root\app\mcp_bridge.py"
```

## 分发与贡献

原创内容采用 [MITNC-1.0](../LICENSE)。保留协议通知，并遵守其中的排除条款。依赖项及模型见 [NOTICE.txt](../windows/NOTICE.txt)。提交前检查 `git diff --cached --name-only`，只提交必要的源文件和公开示例，不提交个人写作目录、翻译缓存或编译中间文件。
