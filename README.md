# dsh-windows-launcher

A Windows desktop launcher for [DeepSeek Harness](https://www.npmjs.com/package/@deepseek-ai/dsh) (`dsh web`) with a startup progress window.

面向 Windows 的 DeepSeek Harness 桌面启动器，在启动期间静音循环播放角色动画，并显示真实阶段、计时和进度：

| 部分 | 是什么 | 运行在哪 |
| --- | --- | --- |
| **启动进度窗**（`launcher/`） | 桌面快捷方式 → 播放本地动画并无黑窗启动 `dsh web`，就绪后在 Edge 新窗口打开并置前 | 启动器进程（dsh 起来**之前**） |

![启动进度窗截图](images/validation-video-preview.png)

启动进度窗使用修复抠图后的 20 秒角色动画（1280×720、30fps、约 10MB）：鲸鱼女仆操作悬浮键盘，画面展示 DSH 启动准备场景。动画静音循环播放，视频中的阶段属于演出画面；底部由 WPF 单独显示服务的真实启动阶段、用时和进度。原视频内的品牌名称及右侧循环状态文字已移除，由 WPF 绘制蓝紫渐变的 Segoe Script 艺术字与持续旋转的状态环，保留鲸鱼图形；状态环独立于视频时钟，不在视频重播时归零。底部真实进度条采用蓝（`#4D6BFE`）→紫（`#8B73F6`）→浅紫（`#C29BFF`）渐变。视频不额外浮动，窗口按系统 DPI 和可用屏幕空间缩放。

窗口运行在独立 STA 线程，主脚本等待服务时仍能继续播放；服务就绪并打开浏览器后立即关闭，不必等当前一轮动画结束。视频加载期间显示配套海报；视频缺失、损坏或无法解码时保留静态画面和真实状态，不阻止服务启动。

即使 Windows 关闭了界面动画，所选视频和状态环仍会播放；系统设置只关闭启动窗自身的淡入、文字过渡和进度流光，不会将视频替换成静态海报。

制作资源时，`tools/video/prepare-launcher-scene.py --input <修复源片> --output <中间片.mp4>` 清理烘焙文字（使用已有本地 OpenCV/NumPy 工具链），再用 Windows 自带编码器压缩：`powershell -File tools/video/Compress-Video.ps1 -Source <中间片.mp4> -Destination launcher/dsh-startup-loop.mp4 -Width 1280 -Height 720 -Bitrate 4000000`。海报取压缩后视频的第一帧；艺术字、转圈和底部进度均由 WPF 绘制，无须额外字体包或播放器依赖。

冷启动默认最多等待 180 秒获取就绪地址，以容纳插件初始化较慢的情况；若期限内未收到地址，提示会说明服务可能仍在后台初始化。显式传入 `-WaitMs` 可覆盖等待时间。

真实启动和 `-Preview` 使用同一个视频窗口。预览不会启动 `dsh` 或浏览器，也不会创建工作目录或 `.run` 状态文件。

进度窗必须在 dsh 启动前就出现，所以它做不成 dsh 插件（插件要等服务起来才会加载）。

配合起来的效果：**点图标 → 进度窗 → 浏览器打开；服务还在运行时再次点击会复用实例，服务关闭后再次点击才会冷启动。**

## 环境要求

- Windows 10 / 11，Windows PowerShell 5.1（系统自带）
- Node.js，并已全局安装 dsh：`npm i -g @deepseek-ai/dsh`
- 推荐 Microsoft Edge（没有 Edge 时退回默认浏览器，但不保证窗口置前）

## 安装

```powershell
git clone https://github.com/xy-12177/dsh-windows-launcher.git
cd dsh-windows-launcher
powershell -ExecutionPolicy Bypass -File install.ps1
```

安装时，`install.ps1` 会把 `launcher\` 中的启动脚本、`DshVideoProgress.cs`、`dsh-startup-loop.mp4`、`dsh-startup-poster.png` 和图标等素材一并复制到 `%LOCALAPPDATA%\DeepSeekHarness`。

## 直接使用源码（本机当前方式）

本机桌面快捷方式直接调用 `D:\deepseek harness\dsh-windows-launcher\launcher\start-dsh.vbs`。启动、停止脚本和素材只维护 `launcher/` 这一份，不需要在父目录复制一套。

从仓库根目录运行以下命令可创建或更新快捷方式，并跳过插件注册：

```powershell
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -UseSource -SkipPlugin -WorkDir 'D:\deepseek harness' -Port 4080
```

`-UseSource` 不复制启动脚本，并保留已有快捷方式的名称和图标。新快捷方式的图标单独放在 `%LOCALAPPDATA%\DeepSeekHarness`，避免 DSH 工作区的完整性标签使图标变空白。重复安装时，未明确传入的端口、工作目录和浏览器模式沿用 `launcher/dsh-launcher.json`；普通复制安装仍使用原来的默认设置。

本机启动配置为端口 `4080`、工作目录 `D:\deepseek harness`、`appWindow=false`。配置与运行日志均留在 `launcher/`：`dsh-launcher.json`、`.run/server.log`、`.run/server.err` 和自动生成的 `.run/state.json` 都被 Git 忽略。

整理前的服务日志保留在 `launcher/.run/history/`，不与之后启动生成的新日志混用。

也可以直接启动或停止：

```powershell
& "$env:SystemRoot\System32\wscript.exe" 'D:\deepseek harness\dsh-windows-launcher\launcher\start-dsh.vbs'
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File 'D:\deepseek harness\dsh-windows-launcher\launcher\stop-dsh.ps1'
```

`stop-dsh.ps1` 默认读取同目录配置的端口；显式指定 `-Port` 可覆盖。当前自动关闭插件仍链接独立的 `D:\deepseek harness\dsh-auto-shutdown`，因此该目录必须保留，整理启动器不改变插件配置。

## 预览

可以安全预览启动窗口，而不启动 `dsh` 或浏览器，也不会创建工作目录或 `.run` 状态文件：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File launcher\start-dsh.ps1 -Preview
```

预览默认显示 12 秒。延长到 45 秒可观察至少两次循环：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File launcher\start-dsh.ps1 -Preview -PreviewSeconds 45
```

旧参数 `-StaticMascot` 为兼容性保留，不改变当前视频显示行为。

视频窗口的编译、真实循环、媒体回退、重复打开关闭、预览隔离和启动流程检查：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode VideoLoop
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Fallback
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Lifecycle
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode PreviewIsolation
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Flows
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-ContinuousSpinner.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-InstallModes.ps1
```

## 视觉设计与性能

| 元素 | 设置 |
| --- | --- |
| 窗口 | 760×479 DIP，Win11 系统圆角，Win10 直角回退 |
| 背景 / 正文 / 辅助 | `#0A0F1E`–`#121C33` / `#F4F7FF` / `#8FA2C4` |
| 艺术字 | Segoe Script Bold，32 DIP 基准，蓝紫渐变，按空间等比缩放 |
| 真实状态 / 计时与百分比 | Microsoft YaHei UI 13 DIP / Segoe UI Variable 12 DIP |
| 进度 | 3 DIP，`#4D6BFE` → `#8B73F6` → `#C29BFF` |
| 视频 / 状态环 | 20 秒、30fps / 每 1.2 秒一圈；状态环独立于视频时钟 |
| 其他动效 | 阶段文字 160ms、上移 2 DIP；进度 200ms ease-out；流光 1.8 秒。界面动效关闭时停用这些过渡 |

持续动效限制为 30fps；首帧后播放诊断改为每 500ms 采样，计时文字每秒更新一次。原生文字与圆环已在 100%/125%/150%/200% DPI 下抓图检查。

2026-10-24 本机抽样（Windows PowerShell 5.1、200% DPI、8 逻辑处理器，25 秒播放，稳态采样约 20.9 秒）：

| 指标 | 实测 |
| --- | --- |
| 进程启动至窗口可见 | 约 1.44 秒 |
| Show 至窗口可见 / 视频首帧估计 | 约 436ms / 897ms |
| 稳态进程 CPU（按全部逻辑处理器归一化） | 4.37% |
| 峰值工作集 | 316.35 MiB |
| 视频 / 海报 | 10,230,644 / 765,082 字节 |

该版本**尚未达到**早先提出的稳态 CPU ≤1.5% 和窗口可见 ≤300ms 目标；这些数字不能用旧静态版或独立视频实验替代。首帧是根据媒体位置前进估计，不是光学测量。[本版验证记录](tests/validation-20261024.json)保留了完整抽样与转圈连续性结果。复测入口为 `tests/Measure-LauncherPresentation.ps1 -Case video`；冷启动基准必须使用隔离副本，防止改动正在使用的配置和 `.run`。

旧静态窗口的主题、原生异形边界及 loading dots 记录保留在 [`images/validation-report.md`](images/validation-report.md)，不代表当前视频窗口。
