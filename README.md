# dsh-windows-launcher

A Windows desktop launcher for [DeepSeek Harness](https://www.npmjs.com/package/@deepseek-ai/dsh) (`dsh web`) with a startup progress window.

面向 Windows 的 DeepSeek Harness 桌面启动器，在启动期间静音循环播放角色动画，并显示真实阶段、计时和进度：

| 部分 | 是什么 | 运行在哪 |
| --- | --- | --- |
| **启动进度窗**（`launcher/`） | 桌面快捷方式 → 播放本地动画并无黑窗启动 `dsh web`，就绪后在 Edge 新窗口打开并置前 | 启动器进程（dsh 起来**之前**） |

![晨海启航启动窗，正在等待服务就绪](images/validation-video-preview.png)

「晨海启航」里，小鲸鱼坐在码头边眨眼，发梢随风轻动，海鸥从远处飞过。背景动画每 8 秒循环一次，头部轮廓保持固定。窗口按系统 DPI 和可用屏幕空间缩放。

底部的阶段文字、百分比和进度条由启动器绘制。百分比对应启动步骤，等待服务就绪时停在 45%，视频重播不会重置进度。启动超过 10 秒时，百分比旁会显示已用时间。

窗口运行在独立 STA 线程，主脚本等待服务时仍能继续播放；服务就绪并打开浏览器后立即关闭，不必等当前一轮动画结束。视频加载期间显示配套海报；视频缺失、损坏或无法解码时保留静态画面和真实状态，不阻止服务启动。

关闭 Windows 界面动画后，背景视频仍会播放，阶段文字与进度条直接切换。运行时使用系统自带的 WPF 和媒体播放组件。[视频素材说明](tools/video/README.md)。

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

预览默认显示 12 秒。延长到 20 秒可观察两次循环：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File launcher\start-dsh.ps1 -Preview -PreviewSeconds 20
```

旧参数 `-StaticMascot` 为兼容性保留，不改变当前视频显示行为。

视频窗口的编译、真实循环、媒体回退、重复打开关闭、预览隔离和启动流程检查：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode VideoLoop
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Fallback
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Lifecycle
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode PreviewIsolation
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-DshValidation.ps1 -Mode Flows
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-VideoProgress.ps1 -Mode Capture -Scale 1.5
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-InstallModes.ps1
```

## 视觉设计与性能

| 元素 | 设置 |
| --- | --- |
| 窗口 | 760×464 DIP，Win11 系统圆角，Win10 直角回退 |
| 动画 | 1520×928，30 fps，8 秒，静音 H.264 |
| 阶段 / 用时 / 百分比 | Microsoft YaHei UI 15 DIP / Segoe UI 13 DIP / Segoe UI 16 DIP 半粗体 |
| 进度 | 3 DIP 冰蓝色进度条，左右各留 42 DIP |
| 过渡 | 阶段文字淡入并上移 2 DIP，进度条缓动 200 毫秒 |

用 `Capture` 可导出 WPF 窗口的首帧海报和状态文字，支持 `-Scale 1`、`1.25`、`1.5`、`2`。用 `VideoLoop` 可验证视频连续重播两次后进度保持不变，下一次状态更新仍能显示。

以下是旧版键盘场景的历史数据。2026-10-24 本机抽样（Windows PowerShell 5.1、200% DPI、8 逻辑处理器，25 秒播放，稳态采样约 20.9 秒）：

| 指标 | 实测 |
| --- | --- |
| 进程启动至窗口可见 | 约 1.44 秒 |
| Show 至窗口可见 / 视频首帧估计 | 约 436ms / 897ms |
| 稳态进程 CPU（按全部逻辑处理器归一化） | 4.37% |
| 峰值工作集 | 316.35 MiB |
| 视频 / 海报 | 10,230,644 / 765,082 字节 |

旧版尚未达到稳态 CPU ≤1.5% 和窗口可见 ≤300ms 目标。首帧根据媒体位置前进估计。[旧版验证记录](tests/validation-20261024.json)保留了完整抽样与转圈连续性结果。复测入口为 `tests/Measure-LauncherPresentation.ps1 -Case video`，冷启动基准使用隔离副本，防止改动正在使用的配置和 `.run`。

旧静态窗口的主题、原生异形边界及 loading dots 记录保留在 [`images/validation-report.md`](images/validation-report.md)，不代表当前视频窗口。
