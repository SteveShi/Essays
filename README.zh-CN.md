# 闪念 (Essays)

[English](README.md) | **简体中文**

**闪念 (Essays)** 是一款面向自托管 [Memos](https://usememos.com) 笔记服务与离线本地记录的原生多端 SwiftUI 客户端。基于 Swift 6 严格并发构建，支持 **macOS 15+**、**iPadOS 17+** 与 **iOS 17+**，专注于克制的阅读体验、可靠的离线工作流以及原生 Apple 平台质感。

![Essays 浅色模式时间线视图](Website/assets/timeline.png)

## 软件截图

<p align="center">
  <img src="Website/assets/inspector-dark.png" width="49%" alt="深色模式与右侧检查器概览及标签云" />
  <img src="Website/assets/attachments.png" width="49%" alt="附件画廊" />
</p>
<p align="center">
  <img src="Website/assets/login.png" width="49%" alt="远程与本地模式登录界面" />
  <img src="Website/assets/settings.png" width="49%" alt="设置窗口" />
</p>

## 核心特性

### 双模式：离线本地优先与远程 Memos
- **本地模式**：无需服务器即可使用的独立 SwiftData 离线工作区，支持自定义昵称、头像与本地数据目录；进入本地模式后自动隐藏云端专属控件，界面更专注。
- **远程模式**：通过统一的 `/api/...` 无版本号接口（`MemosAPIV1`）兼容 Memos **v0.23+ 至 26.11.3+**，支持父子评论架构、**空间（`SPACE`）** 可见性筛选、远程附件删除以及服务端 AI 标签推荐（`POST /api/ai:suggestTags`）。
- **多账户与精准连通状态**：支持访问令牌或用户名密码登录，可在登录页、设置页与侧栏菜单中切换或直接删除账户，并准确区分 `在线`、`认证失效`、`服务异常`、`服务器离线` 与 `离线` 状态。
- **离线同步队列**：断网时可正常新建、编辑与删除便签；远程模式下可在侧栏同步队列视图实时查看待同步任务。

### 原生界面与性能
- **自适应 Apple 导航**：macOS 与 iPadOS 采用三栏式 `NavigationSplitView`（侧栏、时间线、详情），配备工具栏搜索、可折叠侧栏月历（支持年月日快选气泡），以及可切换的右侧**检查器**（2×2 交互式概览统计与标签云）；iPhone 端采用原生四标签 `TabView`（时间线、资料库、附件、设置）。
- **Liquid Glass 分层视觉**：区分高对比度的语义内容卡片与半透明导航控制层（OS 26 原生 `.glassEffect`，并兼容 `.regularMaterial` 与「降低透明度」回退），支持动态字体、VoiceOver 与减弱动态效果。
- **高性能虚拟化时间线**：采用确定性行标识的单层扁平 `LazyVStack` 与无限渐进分页，单遍批量汇总评论与关联（消除 N+1 查询），并结合 `NSCache` + `ImageIO` 后台下采样缩略图缓存与 SHA256 LRU 磁盘缓存。

### 捕捉、媒体、端侧智能与生态
- **快速记录**：macOS 端提供菜单栏图标与可自定义全局快捷键悬浮面板（默认 `⌥⌘N`），支持行内快速记录、Markdown 快捷工具栏与代码块语法高亮。
- **媒体画廊与位置**：侧栏专属附件画廊支持原生 **Quick Look** 快速预览与交互式 **MapKit** 位置气泡。
- **端侧 Apple 智能** *（macOS 26+ / iOS 26+，视设备与地区支持）*：基于 `FoundationModels`（每次请求独立会话）提供**智能摘要**、**润色改写**、**内容扩充**、**生成标签**、**相关想法**与**多语言翻译**，支持一键写回（替换便签、添加标签、存为评论）。在不支持第三方调用的设备或地区会自动隐藏主界面入口。
- **数据导出与迁移**：支持 JSON 归档导入导出（可选覆盖模式，100 MB 上限）以及**批量 Markdown 导出**，生成带 YAML Frontmatter、`attachments/` 相对路径附件、评论与 `INDEX.md` 索引的独立目录。
- **小组件与快捷指令**：`EssaysWidget`（小 / 中 / 大尺寸）快照实时同步，Siri / 快捷指令「创建便签」同时支持本地与远程模式。
- **自动更新与本地化**：macOS 端集成 Sparkle 2.x 自动更新，并在帮助菜单提供原生「Essays 新功能」面板。完整支持**简体中文**与**英文**。

## 端侧 Apple 智能

在支持设备与地区的 **macOS 26+** / **iOS 26+** 上，Essays 集成 Apple 原生 `FoundationModels`（每次请求独立会话），所有文本处理均在设备端本地完成；在不支持第三方调用的设备或地区会自动隐藏主界面入口。

<p align="center">
  <img src="Website/assets/ai-assistant.png" width="300" alt="端侧 Apple 智能写作助手面板" />
</p>

## 安全与隐私

- **纯钥匙串令牌存储**：访问令牌仅保存在系统 Keychain（`AfterFirstUnlockThisDeviceOnly`），不再向 `UserDefaults` 明文写入。
- **同源鉴权保护**：API 与图片下载仅在协议、主机与端口完全同源时携带鉴权头，跨源重定向自动剥离敏感请求头。
- **外链清洗与传输加固**：拦截 `file://` 等非 HTTP(S) 附件外链，ATS 收紧至 `NSAllowsLocalNetworking` 并要求 TLS 1.2+，同时强制执行单图 25 MB 与归档 100 MB 体积上限。
- **隐私优先**：远程模式直连您的自托管 Memos 实例，Apple 智能全部在设备端本地完成。

## 环境要求

- **macOS** 15.0 及以上 / **iOS 与 iPadOS** 17.0 及以上
- **Apple 智能功能**：macOS 26.0+ 或 iOS 26.0+，且需设备与地区支持
- **可选服务端**：Memos v0.23+（推荐 26.11.3+）

## 安装方式

### 直接下载
前往 [Releases](https://github.com/SteveShi/Essays/releases) 页面下载最新的 `.dmg` 或 `.app` 文件。

### Homebrew
```bash
brew tap SteveShi/tap
brew install --cask essays
```

### 从源码编译
1. 克隆本仓库。
2. 安装 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。
3. 在项目根目录运行 `xcodegen generate`。
4. 使用 Xcode 打开 `Essays.xcodeproj`，选择 `Essays`（macOS）或 `EssaysiOS` scheme 编译运行。

## 首次配置

首次启动后可任选其一：
- **本地模式**：选择本地数据文件夹即可离线开始记录。
- **远程模式**：填写 Memos **服务器地址**（例如 `https://your-memos-server.com`），使用**访问令牌**或**用户名和密码**登录。

## 开源协议

本项目采用 [Mozilla Public License 2.0](LICENSE) 协议。
