# 点哪生哪 · SOP 胶片（Chrome / Edge 浏览器插件版）

面向 **Windows 与 macOS 的 Chrome / Edge（Manifest V3）**，专为网页 SaaS 与后台系统的“点哪生哪”操作教程制作打造，与桌面版共享同一套智能特写构图算法、本地隐私脱敏引擎与暗房胶片视觉质感。

## 核心能力

- **点哪生哪 · 零侵入录制**：点击即抓帧，自动沿 DOM 语义树定位 `button` / `a` / `input` / `[role=button]` 精准控件框与相邻兄弟控件；右下角悬浮胶囊 HUD 实时提示「已抓 N 帧 +1」并在截图前自动隐藏自身，绝不入画。
- **确定性智能特写构图**：支持 `16:10` / `4:3` 电影画幅、`Zoom_max = 1.6x` 清晰度硬上限、32pt 防贴边安全距、±20pt 兄弟控件防腰斩吸附，以及超宽后台页面自动开启四角避让「雷达小地图」。
- **100% 本地隐私自动脱敏**：纯本地正则与 DOM 扫描，自动识别并磨砂遮罩密码框（`input[type=password]`）、`sk-` / `ghp_` / `AKIA` API 密钥、Bearer / JWT 令牌、手机号、邮箱、18 位身份证号、银行卡号与内网 `IP:Port`；支持在工作台按块一键开关。
- **4 套胶片主题 & 双模交付**：内置「暗房银盐」「富士暖白」「极光工作室」「极简文档白」四套 `@2x` 胶片画板，支持：
  1. **一键复制 `@2x` 高清长图到剪贴板**（直接粘贴到飞书、Notion、企业微信、Slack）
  2. **下载高清 PNG 长图**
  3. **导出零外链单文件交互式 HTML**（离线双击即看，支持翻页/滚览、全局定位小窗、键盘切换与点击放大，内嵌 JSON 已做 `\u003c` 防 XSS 转义）
- **零门槛内置示例**：首次打开工作台即内置 **4 步高保真 SaaS 示例胶片**，不录制也可立刻体验主题切换、智能构图、脱敏开关与一键导出。

---

## 30 秒加载使用（Windows & macOS Chrome / Edge）

### 方式一：构建标准发布目录并加载（推荐）

在仓库根目录执行构建脚本：

```bash
./scripts/build-extension.sh
```

脚本会校验资源完整性并产出：
- 解压版目录：`dist/sop-film-chrome-extension/`（供浏览器直接加载）
- 分发压缩包：`dist/sop-film-chrome-extension.zip`（可直接发给同事解压加载或上架商店）

### 方式二：在浏览器中加载已解压的扩展程序

1. **打开扩展管理页**：
   - **Chrome**（Windows / macOS）：地址栏输入 `chrome://extensions/` 并回车
   - **Edge**（Windows / macOS）：地址栏输入 `edge://extensions/` 并回车
2. **开启「开发者模式」**：
   - Chrome：打开右上角「开发者模式」开关
   - Edge：打开左侧（或右上角）「开发人员模式」开关
3. **点击「加载已解压的扩展程序」（Load unpacked）**：
   - 选择构建好的 `dist/sop-film-chrome-extension` 目录（若未运行构建脚本，也可直接选择本目录 `packages/browser-extension`）
4. **固定图标并开始使用**：
   - 在浏览器右上角拼图图标处将「点哪生哪 · SOP 胶片」固定到工具栏
   - 打开任意网页 / SaaS 后台，点击插件图标 → **「开始录制当前网页」**，正常操作点击后点右下角 **「出片」**，立即进入工作台一键复制长图或导出交互式 HTML！

> **隐私说明**：所有截帧、DOM 语义解析、隐私脱敏检测与 Canvas 渲染 100% 在本地浏览器内完成，不请求任何外部服务器，也不上传任何页面数据。

---

## 本地开发与自动化测试

无需安装第三方 npm 依赖，使用 Node.js 内置测试运行器（Node >= 20）即可运行全套单元测试：

```bash
node --test packages/browser-extension/tests/*.test.mjs
```

如需重新生成 16×16 / 48×48 / 128×128 PNG 图标：

```bash
node packages/browser-extension/scripts/generate-icons.mjs
```
