# BarLens

macOS 原生菜单栏工具：系统状态监控 + 截图 / 贴图。AppKit + SwiftUI 实现，SwiftPM 管理，无第三方依赖；应用为 `LSUIElement`（不占 Dock 图标），bundle id `app.barlens`。

## 功能

### 菜单栏监控

- 模块：截图与贴图、CPU、内存、SSD、网络。每个模块可配置为 `合并`（进主页概览）、`仅面板`（只在面板中出现，不占菜单栏）、`独立`（单独占一个菜单栏状态项）。
- 状态项样式：`微排`（compact，窄排版）、`微彩`（colorTint，按模块着色）。
- 左键状态项打开面板；右键打开功能菜单（截图、贴图、系统概览、菜单栏设置、退出）。
- 设置窗口提供 4 个预设、每个模块的三档位置、微排 / 微彩开关，以及「打开概览」「退出」。所有改动即时生效并持久化。
- 全部模块设为 `仅面板` 时菜单栏不显示状态项；下次启动自动打开设置窗口，设置里的「打开概览」仍可打开系统概览面板。若此时关闭了设置窗口，重新打开应用（或再次启动 app）可找回设置。

### 系统监控（真实采样）

- 采样节奏：后台 5 秒、低电量 10 秒、面板在前台时 1 秒；磁盘容量 60 秒缓存；CPU 进程排行仅面板在前台时采样。
- 系统概览：实时数据条、CPU / 内存 / SSD / 网络 2×2 卡片、活跃进程 TOP 3。
- CPU 详情：用户 / 系统占比、每核占用、负载曲线、Load Average、型号与核数、Uptime、进程排行。
- 内存详情：已用 / 总量 / 可用、内存压力等级、压力曲线、App / Wired / 压缩 / 缓存堆叠、统计卡片、Swap、物理内存足迹排行。
- SSD 详情：启动卷容量与可用空间、卷信息；页面注明读写速率 / SMART / 温度未纳入。
- 网络详情：接口名称与 IPv4、实时上下行速率、速率曲线、接口累计流量；页面注明 Wi-Fi 信号强度、网关延迟与连接列表未纳入。
- **未纳入本版本、不会伪造数据的指标**：CPU 温度与风扇、内存换入换出明细、SSD 读写速率 / SMART / 温度、网络 ping / Wi-Fi 信号 / 连接列表。

### 截图

- 全局快捷键 `⌥⇧S` 区域截图：全屏覆盖层选区，选区外变暗，选中后显示尺寸标签与操作条（复制 / 贴图 / 保存 / 取消）；`Esc` 取消。
- 全局快捷键 `⌥⇧F` 当前屏截图：直接复制整屏 PNG 到剪贴板，不弹出操作条。
- 窗口截图：右键状态项 → `窗口截图`，列出屏幕上有标题的普通窗口，点击选择后复制窗口 PNG。
- Retina 屏按原生像素分辨率输出（例如 2560×1440 逻辑屏输出 5120×2880 像素）。
- `保存` 弹出系统保存面板，格式 PNG，默认文件名 `BarLens-yyyyMMdd-HHmmss`。
- 本版本不包含截图标注编辑（箭头、文字、马赛克等）。

### 贴图

- 全局快捷键 `⌘⇧V`（或右键菜单 `从剪贴板贴图`）将剪贴板图像钉在屏幕上。
- 贴图窗口支持拖动、滚轮缩放、右上角关闭按钮；右键状态项可 `隐藏 / 显示贴图`、`关闭全部贴图`。
- 最多同时保留 5 张贴图；面板显示当前贴图总大小与 24 MiB 参考额度。关闭应用后贴图不保留。

## 系统权限

首次截图需要「屏幕录制」权限：

1. 触发任意截图快捷键（如 `⌥⇧S`）。
2. 若尚未授权，BarLens 会打开系统设置 → 隐私与安全性 → 屏幕录制。
3. 勾选 BarLens 并重启应用。

直接运行 `dist/BarLens.app/Contents/MacOS/BarLens` 时会继承调用终端已有的屏幕录制权限，便于开发调试。

## 构建与运行

依赖：macOS 14+、Swift 工具链（CommandLineTools 即可，无需完整 Xcode）。

```bash
cd BarLens
./build.sh          # 固定顺序：swift test → swift build -c release → 组装并 ad-hoc 签名 dist/BarLens.app
open dist/BarLens.app
```

手动执行等价步骤：

```bash
swift test
swift build -c release
```

`build.sh` 将 `.build/release/BarLens`、`Info.plist` 复制到 `dist/BarLens.app` 并执行 `codesign --force --sign -`。产物目录 `dist/`、构建目录 `.build/` 已在 `.gitignore` 中排除。

退出：右键状态项 → `退出 BarLens`，或在设置窗口点 `退出`。

### 诊断输出

```bash
dist/BarLens.app/Contents/MacOS/BarLens --dump
```

启动监控采样约 3.5 秒后打印一次快照并退出，包含：样本数、CPU 总体与分核数、Load、CPU 型号、内存可用 / 总量 / 已用 / 压力 / Swap、启动卷容量、网络接口 / IP / 实时速率 / 累计流量、进程数及 TOP 3。

## 快捷键

| 操作 | 快捷键 |
|---|---|
| 区域截图 | `⌥⇧S` |
| 当前屏截图 | `⌥⇧F` |
| 从剪贴板贴图 | `⌘⇧V` |
| 打开菜单栏设置（右键菜单内显示） | `⌘,` |
| 退出（右键菜单内显示） | `⌘Q` |

`⌘,` 与 `⌘Q` 仅作为右键菜单项的快捷键显示，需菜单展开时使用；全局热键只注册上面三个截图 / 贴图动作。窗口截图无全局快捷键，从右键菜单进入。

## 配置

配置通过 `UserDefaults` 持久化：

- domain：`app.barlens`
- key：`barlens.config`，值为 UTF-8 JSON 编码的 `Data`

字段：

| 字段 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `shot` | Int | `0` | 截图模块位置：`0` 合并 / `1` 仅面板 / `2` 独立 |
| `cpu` | Int | `0` | CPU 模块位置 |
| `mem` | Int | `1` | 内存模块位置 |
| `ssd` | Int | `1` | SSD 模块位置 |
| `net` | Int | `1` | 网络模块位置 |
| `compact` | Bool | `true` | 微排 |
| `colorTint` | Bool | `true` | 微彩 |

内置预设：

- `默认`：截图 + CPU 合并，内存 / SSD / 网络仅面板。
- `四项合并`：截图 + CPU + 内存 + SSD 合并，网络仅面板。
- `混合`：截图、SSD 独立；CPU、内存合并；网络仅面板。
- `四项独立`：截图 / CPU / 内存 / SSD 各自独立；网络仅面板。

查看当前配置：

```bash
swift -e 'import Foundation; if let d = UserDefaults(suiteName: "app.barlens")?.data(forKey: "barlens.config") { print(String(data: d, encoding: .utf8) ?? "") }'
```

恢复首次启动默认配置：

```bash
defaults delete app.barlens
```

## 目录结构

```text
BarLens/
├── Package.swift
├── Info.plist
├── build.sh
├── Sources/
│   ├── BarLensCore/           # 纯模型与几何逻辑，可单测
│   │   ├── Config.swift       # 配置、预设、模块位置、菜单项推导
│   │   ├── Metrics.swift      # 指标快照模型、格式化与历史序列
│   │   └── CaptureGeometry.swift
│   └── BarLens/               # AppKit / SwiftUI 应用层
│       ├── main.swift         # 入口与 --dump 诊断
│       ├── App.swift          # AppDelegate、状态项生命周期、右键菜单、设置窗口
│       ├── AppState.swift     # 可观察状态与配置持久化
│       ├── Monitor.swift      # CPU / 内存 / 磁盘 / 网络 / 进程采样
│       ├── Panel.swift        # 面板窗口与定位
│       ├── Views.swift        # 各面板页面与设置页
│       ├── StatusBar.swift    # 菜单栏状态项自绘
│       ├── Capture.swift      # 截图、覆盖层、窗口选择、保存
│       ├── Pins.swift         # 贴图窗口管理
│       ├── HotKeys.swift      # 全局碳热键
│       └── Theme.swift        # 颜色与尺寸 token
└── Tests/BarLensCoreTests/
    └── CoreTests.swift        # Swift Testing 单元测试
```

## 测试与限制

- 单元测试：`swift test`（Swift Testing，覆盖配置预设 / 菜单项推导 / JSON 往返 / 字节格式化 / CPU 增量 / 面板定位与像素裁切几何）。
- 仅在 macOS 14+ 构建，bundle 使用 ad-hoc 签名；未做 Developer ID 公证。
- 未实现：截图标注编辑、OCR、贴图穿透点击 / 历史持久化、登录自启动、不可采硬件指标（见上文）。
- 面板与设置页使用 SwiftUI 无 `@State` 实现（CommandLineTools 缺少 SwiftUIMacros 插件），悬停状态通过自定义 `@HoverFlag` 管理。
