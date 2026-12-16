# Chrome Web Store 上架文案与提审物料清单

本文档整理了 SopFilm（点哪生哪 · SOP 胶片）提交 Chrome Web Store 所需的商店文案、权限声明与物料清单，提审时可直接复制使用。

---

## 一、商店基础信息与文案（中 / 英文）

- **推荐分类（Category）**：`Productivity`（效率工具）
- **隐私政策链接（Privacy Policy URL）**：`https://github.com/czbcxy/SopFilm/blob/main/PRIVACY.md`

### 1. 中文版（简体中文商店页）

- **标题（Title）**：
  `SopFilm - 点哪生哪 SOP 胶片教程生成器`

- **一句话简介（Summary，≤132 字符）**：
  `点一遍操作，自动生成带智能特写、定位小地图与本地脱敏的胶片长图和交互式 HTML 教程，5 秒出片。`

- **详情页正文（Detailed Description）**：

```text
只管正常点一遍网页操作，5 秒自动出片——告别截全屏、裁剪、画框、打码与拼长图的繁琐流程。

SopFilm（点哪生哪 · SOP 胶片）是一款专为 SaaS 后台、产品文档、客户指引与 Bug 复现打造的浏览器教程录制工具。你只需像平时一样正常点击操作，SopFilm 会自动把每一步点击渲染为带有智能局部特写、全局定位雷达小地图与端侧隐私脱敏的电影胶片分镜长图或交互式 HTML 教程。

核心特性：
- 智能局部特写构图：自动围绕被点击控件放大聚焦，智能防贴边与防兄弟控件裁切，高分屏下依然清晰锐利。
- 全局定位雷达小地图（PiP Minimap）：在大视口操作时自动于角落叠印全局缩略图与当前特写视口框，读者既看清按钮细节，又不会在页面里迷路。
- 100% 本地端侧自动脱敏：在浏览器本地自动识别手机号、邮箱、Token/密钥、身份证号、银行卡号、内网 IP:Port 与密码框并施加毛玻璃遮罩，且不误伤当前被点击的主按钮，可在工作台按块一键开关。
- 4 套高审美胶片皮肤：内置暗房银盐、富士暖白、极光工作室、极简文档白，支持 16:10 与 4:3 画幅。
- 双格式一键交付：一键复制 @2x 高清长图直贴飞书、Notion、企业微信或 Slack；也可导出零外部依赖的单文件交互式 HTML 教程（支持键盘方向键与步骤跳转）。

隐私承诺：
所有截帧、DOM 语义解析、敏感信息脱敏与画布渲染 100% 在你的本地浏览器内完成，不请求任何外部服务器，也不上传任何页面数据。
```

- **关键词参考**：`SOP 教程`、`操作指南`、`自动截图`、`长图拼接`、`隐私脱敏打码`、`产品文档`、`Bug 复现`

---

### 2. 英文版（English Store Listing）

- **Title**：
  `SopFilm - Click-to-Guide SOP & Visual Tutorial Maker`

- **Summary（129 chars，≤132 limit）**：
  `Turn clicks into polished SOP guides with smart zoom, PiP minimap, and local privacy blur. Export @2x strips or interactive HTML.`

- **Detailed Description**：

```text
Just click through your workflow once. Get a publication-ready visual SOP in 5 seconds—no manual cropping, arrows, blurring, or stitching.

SopFilm turns everyday browser clicks into clean, filmstrip-style step-by-step guides for SaaS onboarding, help centers, team handoffs, and QA bug reports.

Key Features:
- Smart Close-Up Framing: Automatically zooms in around the exact button or control you clicked while keeping surrounding context intact.
- PiP Minimap Overlay: Displays a clean picture-in-picture overview map with the active viewport indicator so readers always know where to look on wide screens.
- 100% Local Privacy Blur: Automatically detects and blurs sensitive fields (emails, phone numbers, tokens, IPs, card numbers, and password inputs) locally in your browser without obscuring the target button.
- 4 Filmstrip Themes: Switch between Darkroom Silver, Fuji Warm White, Aurora Studio, and Minimal Doc White in 16:10 or 4:3 aspect ratios.
- Instant Export: Copy @2x high-DPI long strips directly to Notion, Slack, or docs, or export a zero-dependency single-file interactive HTML tutorial.

Privacy First:
All screen captures, DOM analysis, privacy detection, and Canvas rendering happen 100% locally inside your browser. No external servers, no tracking, and no data uploads.
```

- **Keywords**：`SOP generator`, `step-by-step guide`, `how-to tutorial`, `click capture`, `screenshot annotator`, `privacy blur`, `interactive HTML guide`

---

## 二、提审表单填写参考（Single Purpose & Permissions）

- **Single Purpose Description（单一用途说明）**：
  `Record user click actions on the active web page and render them locally into step-by-step filmstrip images and standalone interactive HTML SOP tutorials.`

- **Permissions Justification（权限说明）**：
  - `activeTab`：仅在用户点击扩展图标「开始录制」时获取当前活动标签页的截图与注入权限。
  - `scripting`：向当前正在录制的网页注入悬浮录制控制条（HUD）与点击坐标/控件语义采集脚本。
  - `storage` & `unlimitedStorage`：在本地 `chrome.storage.local` 暂存录制中的分镜截图（Data URL）与步骤元数据，防止多步骤长流程内存溢出。
  - `optional_host_permissions`（`http://*/*`, `https://*/*`）：仅在用户点击开始录制时按需请求当前站点的 `${origin}/*` 权限，用于在同站整页跳转后自动恢复录制 HUD；若用户拒绝授权，仍通过 `activeTab` 支持单页录制，后台不会在未授权站点运行或扫描任何数据。

- **Privacy Practices（隐私合规勾选）**：
  - 所有操作 100% 本地完成，不收集、不上传、不出售任何用户数据，不使用第三方分析或广告服务。

---

## 三、上架物料检查清单

1. **安装包**：在仓库根目录运行 `bash scripts/build-extension.sh` 生成 `dist/sop-film-chrome-extension.zip`。
2. **商店图标**：已就绪，位于 `packages/browser-extension/icons/icon128.png`（`128×128` PNG）。
3. **商店截图（1～5 张）**：尺寸 **`1280×800`**（无 Alpha 透明通道 PNG 或 JPEG），建议准备 4 张：
   - 网页点击录制中 + 悬浮胶片 HUD 实景
   - 工作台界面：4 套胶片皮肤与长图预览效果
   - 智能特写构图 + 雷达小地图 + 本地毛玻璃脱敏对比特写
   - 导出的零外链单文件交互式 HTML 教程效果
4. **宣传图块（Promotional Tiles）**：
   - 小宣传图：**`440×280`** PNG/JPEG（强烈建议提供）
   - 顶部横幅图：**`1400×560`**（可选）
