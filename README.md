# 点哪生哪 SOP 胶片 (SopFilm)

macOS 原生「点哪生哪」SOP 胶片录制与智能特写构图桌面工具（Swift 6 / macOS 14.0+）。

## 核心特性

- **低延迟只读点击钩子（CaptureEngine）**：`ScreenCaptureKit` 18fps 环形前置帧缓冲（自动排除自身窗口、隐藏系统鼠标），`mouseDown` 瞬间锁定 `t - ~100ms` 的 `Frame_Pre`，`mouseUp` 后 350ms 异步抓 `Frame_Post`；`.listenOnly` 只读 `CGEventTap` 零卡顿监听双击/拖拽/右键与窗口激活噪声折叠。
- **三级控件拾取 & 端侧脱敏**：`CGWindowList` Z-Order 窗口命中 → 独立串行队列 `AXUIElement`（`0.08s` 超时 + Chromium/Electron 无障碍树唤醒 + 4 层交互角色升级 + 兄弟控件采集）→ 确定性 Sobel 边缘拟合 / `56pt` 焦点框兜底；Apple `Vision` 100% 本地 OCR 自动识别 `sk-`、`ghp_`、`AKIA`、`Bearer`、JWT、邮箱、手机号、身份证、银行卡、内网 `IP:Port` 与 `AXSecureTextField` 密码框，默认开启毛玻璃脱敏且不误伤被点主按钮。
- **确定性智能局部特写构图（FramingCore）**：`16:10`（`720×450pt` @2x `1440×900px`）与 `4:3`（`720×540pt` @2x `1440×1080px`）画幅锁定，`Zoom_max = 1.6x` 硬上限、防贴边 `32pt` 钳制、兄弟控件 `±20pt` 防腰斩吸附、雷达小地图（PiP Minimap）四角智能避让。
- **5 层 `@2x` 胶片画报渲染与导出（FilmRenderer）**：4 套高审美主题（`暗房银盐` / `富士暖白` / `极光工作室` / `极简文档白`）、长图拼版 PNG 导出、一键复制高清长图到剪贴板、以及零外链单文件自包含交互式 HTML 导出。
- **5 秒出片工作台（SopFilmApp）**：菜单栏常驻 + 全局快捷键 `⌥⇧R` 一键启停录制、不抢焦点且不入画的录制胶片条 HUD、内置 4 步高保真「示例胶片」（无需权限 0.2 秒预览）、可选无 Prompt 异步 AI 图标文案润色。

## 工程结构

- `Sources/FramingCore/`：零 UI/AppKit 依赖的纯确定性契约与构图/脱敏/手势/Sobel 算法
- `Sources/CaptureEngine/`：macOS 原生采集层（`ScreenCaptureKit` / `CGEventTap` / `AXUIElement` / `Vision`）与 Demo 样本生成器
- `Sources/FilmRenderer/`：`CoreGraphics` 5 层 `@2x` 渲染引擎、长图拼版与单文件交互 HTML 导出
- `Sources/SopFilmApp/`：SwiftUI + AppKit 菜单栏入口、全局快捷键、悬浮 HUD 与 5 秒出片工作台
- `Tests/SopFilmTests/`：自动化单元测试与渲染集成测试
- `scripts/build-app.sh`：Release 构建并打包签名生成 `dist/SopFilm.app`

## 构建、测试与打包

```bash
# 运行全部单元测试与渲染集成测试
swift test

# Release 编译
swift build -c release

# 打包并签名生成 dist/SopFilm.app
./scripts/build-app.sh

# 启动桌面应用
open dist/SopFilm.app
```

## 首次使用权限与签名说明

1. **体验模式（免权限）**：打开 `SopFilm.app` 后，直接点击工具栏「载入示例胶片」，即可在 0.2 秒内体验 4 套主题、智能构图、小地图避让、毛玻璃脱敏开关与一键复制/导出。
2. **Gatekeeper 首次打开提示**：默认打包使用 ad-hoc 签名；若系统拦截未公证应用，可在 Finder 中右键 `SopFilm.app` →「打开」，或在终端执行 `xattr -dr com.apple.quarantine dist/SopFilm.app` 后启动。如需跨版本保留 TCC 授权，可在打包时传入本机证书：`SIGN_IDENTITY="Apple Development: ..." ./scripts/build-app.sh`。
3. **实时录制 TCC 权限**：首次按 `⌥⇧R` 开始录屏时，请在「系统设置 → 隐私与安全性」中分别授权：
   - **屏幕录制（Screen Recording）**：用于 `ScreenCaptureKit` 捕获高清操作画面；
   - **辅助功能（Accessibility）**：用于只读监听鼠标点击并读取目标控件边界与语义文案。
   工作台顶部会在权限缺失时提供一键跳转系统设置按钮；使用 ad-hoc 签名重新编译后若系统 TCC 缓存失效，关闭再重新勾选一次对应开关即可。
4. **隐私与安全**：原始截屏仅驻留内存并在新会话开始时回收，不永久落盘；可选 AI 润色的 API Key 存入 macOS 钥匙串（Keychain），且接口地址仅允许 `https://` 或本机回环地址。
