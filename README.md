# 点哪生哪 SOP 胶片 (SopFilm)

> **只管正常点一遍操作，自动把每次点击变成「局部特写 + 全局定位小地图 + 端侧脱敏 + 电影胶片风」的分镜长图与交互式 HTML 教程——5 秒出片，零 Prompt。**

[![Platform: macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-111827?logo=apple&logoColor=white)](#双端产品形态一库两用)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](#核心技术架构与模块结构)
[![Chrome & Edge MV3](https://img.shields.io/badge/Chrome%20%2F%20Edge-Manifest%20V3%20%28Win%20%26%20macOS%29-2563EB?logo=googlechrome&logoColor=white)](#b-chrome--edge-浏览器插件版windows--macos零系统权限)
[![Privacy: 100% Local](https://img.shields.io/badge/Privacy-100%25%20Local%20Processing-059669)](#安全与隐私承诺)

[解决什么痛点](#解决什么痛点对比传统做法) · [双端产品形态](#双端产品形态一库两用) · [3 步快速上手](#3-步快速上手小白友好) · [核心技术架构](#核心技术架构与模块结构) · [测试与开发](#测试与开发命令) · [安全与隐私](#安全与隐私承诺)

---

## 解决什么痛点？（对比传统做法）

写操作教程、交接文档、客户指引或 Bug 复现步骤时，最消耗精力的往往不是“做一遍”，而是反复截图、裁剪、画框、打码和拼图。

| 传统制作 SOP 的痛点 | SopFilm 的确定性解法 |
| --- | --- |
| **截全屏看不清按钮**：高分屏/超宽屏缩成一团，读者找不到该点哪里 | **确定性智能局部特写构图**：围绕目标控件自动放大（`Zoom_max = 1.6x` 硬上限保清晰），`32pt` 防贴边钳制 + `±20pt` 兄弟控件防腰斩吸附 |
| **只截局部看不出位置**：特写虽然清楚，但不知道入口在页面左上还是右下 | **全局定位雷达小地图（PiP Minimap）**：大视口自动叠印全局缩略图与当前特写视口框，四角智能避让主操作区 |
| **右键 / 下拉菜单抓不到**：一点开就收起，截图工具切出来时菜单早消失了 | **前置环形帧缓冲**：持续在内存保留 `18fps` 前置帧，点击瞬间锁定 `t - ~100ms` 的 `Frame_Pre`，瞬态菜单稳稳留住 |
| **满屏红框显得粗糙**：手拉箭头与粗红框遮挡文字，不同人画风参差不齐 | **电影胶片风 `@2x` 渲染**：隐藏系统原光标并重绘高对比矢量指针，内置 4 套高审美胶片皮肤，默认输出杂志级分镜质感 |
| **打码与拼长图耗时 20 分钟**：逐张找密钥/手机号涂马赛克，再手动排长图 | **端侧自动毛玻璃脱敏 + 5 秒出片**：本地自动识别敏感字段并一键毛玻璃遮罩（不误伤被点主按钮），一键复制高清长图直贴飞书 / Notion / 企微 / Slack |

---

## 双端产品形态（一库两用）

SopFilm 在同一仓库中同时提供 **macOS 原生桌面版** 与 **Chrome / Edge 浏览器插件版**，共享同一套智能局部特写构图算法、本地隐私脱敏规则与 4 套胶片视觉体系：

### 1. macOS 原生桌面版（`Sources/`）
- **定位**：跨任意桌面软件（浏览器、IDE、终端、设计软件、系统设置等）的全局「点哪生哪」桌面录制工具（Swift 6 / macOS 14.0+）。
- **核心能力**：
  - 菜单栏常驻 + 全局快捷键 **`⌥⇧R`** 一键启停，悬浮录制胶片条 HUD 不抢焦点、不入画。
  - `ScreenCaptureKit` 18fps 环形前置帧缓冲，自动排除自身窗口、隐藏系统鼠标并绘制清晰矢量指针；`.listenOnly` 只读 `CGEventTap` 零卡顿监听单击、双击、右键与拖拽并折叠激活噪声。
  - 三级控件拾取：`CGWindowList` Z-Order 窗口命中 → 独立串行 `AXUIElement`（`0.08s` 超时 + Chromium/Electron 无障碍树唤醒 + 4 层交互角色升级 + 兄弟控件采集）→ 确定性 Sobel 边缘拟合 / `56pt` 焦点框兜底。
  - Apple `Vision` 100% 本地 OCR + `AXSecureTextField` 密码框隐私脱敏。
  - 4 套胶片皮肤：**暗房银盐** / **富士暖白** / **极光工作室** / **极简文档白**；支持 **`16:10`**（`720×450pt` / `@2x 1440×900px`）与 **`4:3`**（`720×540pt` / `@2x 1440×1080px`）画幅。
  - 支持一键复制 `@2x` 高清长图 PNG 到剪贴板、导出 PNG 长图、导出零外链单文件交互式 HTML；内置 4 步高保真「示例胶片」免权限预览，以及可选的零 Prompt 异步 AI 文案润色（默认关闭）。

### 2. Chrome / Edge 浏览器插件版（`packages/browser-extension/`）
- **定位**：基于 **Manifest V3**，同时支持 **Windows 与 macOS** 的 Chrome / Edge，**零系统权限摩擦**，专注网页 SaaS 与后台管理系统操作教程录制。
- **核心能力**：
  - 点击即抓帧，沿 DOM 语义树自动定位 `button` / `a` / `input` / `[role=button]` 精准控件框与兄弟控件；右下角悬浮胶囊 HUD 在截图前自动隐藏，绝不入画。
  - 完整复用桌面版的智能局部特写构图算法、本地隐私脱敏规则与 4 套胶片皮肤。
  - 零第三方 npm 运行时依赖，内置 4 步高保真 SaaS 示例胶片，支持一键复制 `@2x` 长图、下载高清 PNG 与导出零外链交互式 HTML。
  - 详细使用说明与图标脚本请参阅 [packages/browser-extension/README.md](packages/browser-extension/README.md)。

### 双端能力对比

| 维度 | macOS 原生桌面版 | Chrome / Edge 浏览器插件版 |
| --- | --- | --- |
| 运行平台 | macOS 14.0+（Apple Silicon / Intel） | Windows & macOS（Chrome / Edge） |
| 适用场景 | 跨任意桌面 App、系统设置、原生软件 + 网页 | 网页 SaaS、管理后台、内部 Web 工具 |
| 系统权限 | 录制需「屏幕录制」+「辅助功能」（示例模式免权限） | **零系统权限**（仅标准浏览器扩展权限） |
| 控件识别 | `AXUIElement` 控件树 + Sobel 边缘拟合兜底 | DOM 语义树精准框选 + 兄弟控件采集 |
| 隐私脱敏 | Apple `Vision` 本地 OCR + `AXSecureTextField` | 纯本地 DOM 扫描 + 正则敏感规则 |
| 胶片主题 & 画幅 | 4 套胶片皮肤，`16:10` & `4:3` | 同一套 4 款胶片皮肤，`16:10` & `4:3` |
| 交付格式 | 一键复制 `@2x` 长图 / PNG 长图 / 单文件交互 HTML | 一键复制 `@2x` 长图 / PNG 长图 / 单文件交互 HTML |

---

## 3 步快速上手（小白友好）

### A. macOS 原生桌面版（需 macOS 14.0+ 与 Xcode / Swift 6 工具链）

**第 1 步：克隆仓库并从源码打包启动**

```bash
git clone https://github.com/czbcxy/SopFilm.git
cd SopFilm
./scripts/build-app.sh && open dist/SopFilm.app
```

> [!TIP]
> 默认打包使用 ad-hoc 签名。若首次打开遇到系统未公证拦截提示，可在 Finder 中右键 `dist/SopFilm.app` → **「打开」**，或在终端执行 `xattr -dr com.apple.quarantine dist/SopFilm.app` 后重试。

**第 2 步：免权限 0.2 秒体验**

打开 `SopFilm.app` 后，无需先配置任何系统权限，直接点击工具栏 **「载入示例胶片」**，即可立即体验 4 套胶片主题切换、智能局部特写构图、雷达小地图避让、毛玻璃脱敏单块开关，以及一键复制长图 / 导出交互式 HTML。

**第 3 步：授权后按 `⌥⇧R` 实战录制**

1. 在工作台顶部点击权限引导按钮，或手动前往 **系统设置 → 隐私与安全性**，分别勾选开启：
   - **屏幕录制（Screen Recording）**：用于 `ScreenCaptureKit` 捕获高清操作画面；
   - **辅助功能（Accessibility）**：用于只读感知点击并读取控件边界与语义文案。
2. 按全局快捷键 **`⌥⇧R`** 开始录制 → 正常点击完成操作 → 再按 **`⌥⇧R`** 结束并自动进入 5 秒出片工作台。

> [!IMPORTANT]
> **macOS 权限生效与重打包注意事项**
> 1. **首次开启「屏幕录制」权限后，必须按 `⌘Q` 完全退出并重新打开 `SopFilm.app`**，macOS 才会使该权限正式生效。
> 2. **使用默认 ad-hoc 签名重新运行 `./scripts/build-app.sh` 打包后**，由于应用签名哈希变化，旧的 TCC 授权会失效——请在「屏幕录制」和「辅助功能」列表中选中旧的 `SopFilm` 点击 **`-` 号删除**，再点击 **`+`** 重新添加新打包的 `dist/SopFilm.app`。
> 3. 若希望跨多次重新构建保持 TCC 授权不失效，可使用本机签名证书打包：
>    ```bash
>    SIGN_IDENTITY="Apple Development: <你的证书名>" ./scripts/build-app.sh
>    ```

---

### B. Chrome / Edge 浏览器插件版（Windows & macOS，零系统权限）

**第 1 步：构建扩展目录与分发包**

```bash
./scripts/build-extension.sh
```

脚本会校验清单与图标完整性，并在 `dist/` 下产出：
- 解压版加载目录：`dist/sop-film-chrome-extension/`
- 可直接分发的压缩包：`dist/sop-film-chrome-extension.zip`

> Windows 环境若不便执行 bash 脚本，也可直接跳过此步，在第 2 步中直接加载源码目录 `packages/browser-extension/`。

**第 2 步：在浏览器中加载扩展**

1. 打开扩展管理页：Chrome 访问 `chrome://extensions`，Edge 访问 `edge://extensions`。
2. 打开右上角（或左侧）**「开发者模式 / 开发人员模式」** 开关。
3. 点击 **「加载已解压的扩展程序（Load unpacked）」**，选择 `dist/sop-film-chrome-extension/`（或 `packages/browser-extension/`）。

**第 3 步：点击网页元素直接出片**

在工具栏固定「点哪生哪 · SOP 胶片」图标 → 打开任意网页 / SaaS 后台 → 点击图标选择 **「开始录制当前网页」** → 正常操作点击 → 点击右下角 **「出片」**，即可在工作台切换皮肤、开关脱敏并一键复制 `@2x` 长图或导出单文件交互式 HTML。

---

## 核心技术架构与模块结构

### 端到端数据流

```text
  [macOS 采集层 CaptureEngine]                  [浏览器采集层 browser-extension]
   ScreenCaptureKit 18fps 环形缓冲                chrome.tabs.captureVisibleTab
   + CGEventTap(.listenOnly) + AXUIElement       + DOM 语义树定位 + 本地正则脱敏
   + Vision OCR 脱敏 + Sobel 兜底
                 │                                              │
                 └──────────────┬───────────────────────────────┘
                                ▼
             [跨模块统一归一化坐标契约 · [0, 1] relative to Frame_Pre]
                                │
                                ▼
              [纯确定性构图与规则内核 FramingCore / framing-core.js]
               16:10 & 4:3 画幅 · Zoom_max=1.6x · 32pt 防贴边
               ±20pt 兄弟控件防腰斩 · 雷达小地图四角避让 · 规则文案生成
                                │
                                ▼
          [5 层 @2x 胶片渲染与交付层 FilmRenderer / film-renderer.js]
           4 套胶片主题 · 矢量指针 · 毛玻璃脱敏 · 长图 PNG · 零外链交互 HTML
                                │
                                ▼
               [5 秒出片工作台 SopFilmApp / workbench.html]
```

### 跨模块归一化坐标契约

为了彻底消除多显示器副屏负坐标、1x/2x 混合 Retina DPI 以及 macOS 原生与浏览器视口之间的坐标差异，SopFilm 在所有模块边界统一采用 **归一化 `[0, 1]` 坐标契约**（原点位于 `Frame_Pre` 左上角）：

1. **采集层归一化**：`CoordinateNormalizer` 将 macOS 全局 Quartz 逻辑点（或扩展端视口 CSS 坐标）映射为相对当前采集帧 `Frame_Pre` 的 `[0, 1]` 归一化值（覆盖 `clickPointNorm`、`targetRect.rect`、`windowBoundsNorm`、`sensitiveRegions` 等核心字段）。
2. **构图引擎逻辑空间求解**：`FramingCore` 将归一化坐标按 `frameSizePx / scaleFactor` 还原到逻辑点（pt）空间，完成 `Zoom_max = 1.6x` 上限、`32pt` 边距钳制、兄弟控件 `±20pt` 防腰斩吸附及小地图位置计算，并再次输出归一化裁剪框 `cropRectNorm`。
3. **渲染层无损像素还原**：`FilmRenderer` 与浏览器端 Canvas 渲染器直接将归一化矩形映射至实际像素尺寸（`@2x`），确保不同屏幕比例与缩放倍率下特写框、高亮、脱敏遮罩与矢量指针像素级对齐。

### 仓库模块与职责边界

| 目录 / 模块 | 职责说明 |
| --- | --- |
| `Sources/FramingCore/` | **零 UI / AppKit 依赖**的纯确定性契约与算法库：`Models`、`CoordinateNormalizer`、`FramingEngine`、`SensitiveDetector`、`GestureConsolidator`、`SobelFallbackDetector`、`CopyGenerator` |
| `Sources/CaptureEngine/` | macOS 原生采集层：`ScreenStreamCapture`、`FrameRingBuffer`、`GlobalEventMonitor`、`AccessibilityInspector`、`VisionPrivacyScanner`、`GlobalHotkeyManager`、`PermissionsManager`、`CaptureSessionCoordinator` 及 `DemoSampleGenerator` |
| `Sources/FilmRenderer/` | `CoreGraphics` 5 层 `@2x` 渲染引擎：`FilmTheme`（4 套胶片皮肤）、`FilmFrameRenderer`、`FilmLongStripExporter`（高清长图 PNG 与剪贴板导出）、`InteractiveHTMLExporter`（零外链单文件交互式 HTML） |
| `Sources/SopFilmApp/` | SwiftUI + AppKit 桌面主程序：菜单栏入口、不抢焦点/不入画的 `RecordingHUDController`、5 秒出片工作台（`WorkbenchView` / `WorkbenchViewModel`）及可选 `AIPolishService` |
| `packages/browser-extension/` | Windows & macOS Chrome / Edge Manifest V3 插件：共享同一套构图算法（`framing-core.js`）、`@2x` 胶片渲染器（`film-renderer.js`）、DOM 采集脚本与工作台，含 17 项 Node 单元测试 |
| `Tests/SopFilmTests/` | macOS 自动化测试套件（33 项测试）：覆盖坐标归一化、智能构图边界、敏感字段识别、手势折叠、渲染输出、交互式 HTML XSS 防护与工作台安全策略 |
| `scripts/` | 构建与打包脚本：`build-app.sh`（Release 编译并签名生成 `dist/SopFilm.app`）、`build-extension.sh`（校验并打包 MV3 扩展）、`generate-icon.sh`（生成 `Resources/AppIcon.icns`） |

---

## 测试与开发命令

```bash
# 1. 运行 macOS 核心算法、脱敏、渲染与安全测试（33 项）
swift test

# 2. 运行 Chrome / Edge 扩展构图、安全与打包测试（17 项，需 Node.js >= 20，零 npm 依赖）
node --test packages/browser-extension/tests/*.test.mjs

# 3. Release 编译并打包签名 macOS 桌面应用 -> dist/SopFilm.app
./scripts/build-app.sh

# 4. 校验并构建 Chrome / Edge 扩展 -> dist/sop-film-chrome-extension/ & .zip
./scripts/build-extension.sh
```

---

## 安全与隐私承诺

SopFilm 从架构设计第一天起即坚持 **本地优先、最小权限、默认不外传**：

- **100% 本地处理**：无论是 macOS 原生版还是 Chrome / Edge 扩展版，所有画面采集、控件识别、特写构图、脱敏打码与渲染导出均在本地设备完成，默认不请求任何外部服务器。
- **原始截屏仅驻留内存**：环形帧缓冲与会话截屏仅保留在内存中，开启新会话或退出应用即自动回收，不将原始全屏截图长期写入磁盘。
- **端侧敏感信息自动脱敏**：桌面版通过 Apple `Vision` 本地 OCR 与 `AXSecureTextField` 检测，扩展版通过纯本地 DOM 与正则扫描，默认对 `sk-` / `ghp_` / `AKIA` API 密钥、`Bearer` / JWT 令牌、邮箱、手机号、18 位身份证号、银行卡号、内网 `IP:Port` 与密码框施加毛玻璃遮罩，且避免误伤当前被点击的主按钮，并支持在工作台按块一键开关。
- **交互式 HTML 防 XSS 导出**：单文件交互式 HTML 零外部脚本/样式依赖，内嵌 JSON 数据对 `<`（`\u003c`）及潜在标签闭合序列做严格转义，防止被录制页面中的恶意文本触发脚本注入。
- **可选 AI 润色 Keychain 隔离（默认关闭）**：macOS 桌面版内置的可选异步 AI 文案润色功能**默认关闭**；仅当用户主动开启并配置时才发送脱敏后的步骤文本，API Key 严格存储在 **macOS 钥匙串（Keychain）** 中（绝不落盘至 `UserDefaults`），且接口地址强制校验仅允许 `https://` 或本机回环地址（`localhost` / `127.0.0.1` / `::1`）。
