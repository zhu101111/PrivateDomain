# 私人邻域 (PrivateDomain)

## 2.8.0 (34)

联网制卡分为检索、资料核对和确认后写卡。每批最多 5 轮检索、5 次资料核对，写卡另调用一次。检索过程展示接口事件、等待时间、来源摘要和核对问题。可以中途暂停，补充版本、纠正候选后继续。网关须保留 DeepSeek 的联网来源和工具调用字段。没有足够依据时不会生成新卡。


## 2.7.1 (33)

仅限同一台 iPhone。打开一次媒体魔盒，私人邻域 → 角色库 → 联网制卡，首次选择「我的 iPhone → 媒体魔盒 → 角色制卡」授权。URL Scheme 调起魔盒，选素材点「带回制卡页」。本机文件中转，单项 96 MB 以内。不会占用剪贴板，无需本地网络或配对。


## 2.7.0 (32)

Pixiv 打开作品详情提取原图，其他站点由内置浏览器选取可访问的媒体。DeepSeek 制卡需支持图片与联网工具的连接，可能产生 API 费用。


一款面向 iOS 16+ 的原生 SwiftUI AI 角色扮演酒馆客户端，参考 **Tavo** 与 **SillyTavern** 生态设计，零第三方依赖、纯本地存储、支持私有 API 直连与全格式角色卡/世界书/预设/正则/主题/聊天记录双向兼容。

## 核心特性

### 1. 全格式导入与导出
- **角色卡**：
  - `.png`：原生解析 `tEXt` / `iTXt` / `zTXt` 块（优先 `ccv3`，回退 `chara` Base64 JSON），支持从「文件」App 或「相册原图」直导，并支持带元数据回写导出 PNG。
  - `.json`：兼容 **CCv1 / CCv2 / CCv3 / Pygmalion** 规范，自动拆解内嵌 `character_book` 世界书与 `alternate_greetings` 多开场白。
  - `.charx`：内置零依赖 ZIP 解压/打包引擎，完整读取 `card.json` 及 `assets/` 中的头像与立绘资源，支持打包导出 `.charx`。
  - **URL 导入**：支持粘贴 Chub.ai 角色页链接或任意 `.png` / `.json` / `.charx` 直链。
- **酒馆生态扩展**：
  - **世界书（Lorebook / World Info）**：SillyTavern `.json`（数组/字典格式）导入导出，支持常驻条目、关键词/正则触发、选择性次关键词、递归扫描、位置/深度注入与 Token 预算控制。
  - **预设（Preset）**：支持导入导出 SillyTavern / Tavo 预设 `.json`（采样参数 + `prompt_order` 提示词块排序）。
  - **正则脚本（Regex）**：支持导入导出 `.json`（兼容 `/pattern/gim` 语法、用户输入/AI 输出/提示词作用域、实时测试台）。
  - **聊天记录**：双向导入导出 SillyTavern `.jsonl`（保留多候选 `swipes` 与思考过程 `reasoning`）。
  - **主题样式（`.thm`）**：多套内置精致主题 + 自定义背景图、配色、气泡圆角/透明度、字号、CSS 与 `.thm` 导入导出。
  - **完整数据备份**：一键导出含/不含 API 密钥与内嵌图片的完整备份包，支持跨设备恢复。

### 2. 对话与酒馆引擎
- **多协议直连**：OpenAI 兼容（OpenRouter / DeepSeek / 反代 / 本地 Ollama）、Anthropic Claude 原生、Google Gemini 原生；支持 SSE 实时流式输出、自动拉取模型列表、连通性测试与多模态图片发送。
- **酒馆深度交互**：单聊与多角色群聊（物理级跨场景可见性隔离、`<thought>` 角色内心独白隔离、独立导演模型 JSON 仲裁 + 后端代码层生死/昏迷/禁言/离场硬拦截、Prompt Caching 三段式布局）、单流 `parent_id` 消息树平行分支、完整事务回溯 Rewind（删除楼层同步回滚角色生死/场景、`chatVariables` 会话变量与 `source_msg_id` 溯源长记忆）、Swipe 候选切换/重生成、继续续写、双模型客观场景 HTML 渲染与职责分工、长记忆多模型总结、分角色上下文透视器。
- **宏引擎**：支持 `{{char}}`、`{{user}}`、`{{persona}}`、`{{time}}`、`{{date}}`、`{{random::a::b}}`、`{{roll::1d20}}`、`{{setvar::k::v}}`、`{{getvar::k}}`、`{{addvar::k::n}}`、`{{setglobalvar::k::v}}`、`{{getglobalvar::k}}` 等常用宏。

## 侧载安装
通过 GitHub Actions (`macos-15`) 编译生成 `build/PrivateDomain-unsigned.ipa`，使用 Sideloadly / AltStore / SideStore / TrollStore 侧载到 iPhone 即可使用。

## 2.6.0 (30)

海蓝配色、群聊视角滑动切换、点击会话标题查看上下文。角色库可切换大图和紧凑布局，卡片菜单可继续最近单聊。新会话默认 512K，旧会话保留设置。旧版未指定默认上限的配置升级为 512K，可在默认设置改回跟随预设。模型实际容量由服务商决定。

## 2.6.1 (31)

深色背景下默认柔化亮色气泡与输入框，可在聊天主题中关闭。原主题数据不变。降低更多页扫描按钮亮度。
