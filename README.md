# 私人邻域 (PrivateDomain)

点已发消息下的「编辑」并保存，原对话保留为平行分支。点新版消息下的「继续生成」，角色才会根据修改后的内容接话，不会重发用户消息。生成中请先停止。

角色回复结束或打断后：左侧重新生成候选，中间继续生成同一条消息，右侧 AI 替我发一轮（直接发送玩家剧情，再由角色回复；不发送草稿和待选附件）。代写期间停止可取消发送。每段角色内心戏可独立展开。

更多 → 模型与服务：可选 DeepSeek Flash / Pro 或自定义 Chat Completions 接口。基础地址自动补路径；完整请求地址按原路径发送，非标准路径手填模型 ID。

更多 → 联网搜索：选择已保存的 HTTPS 连接（DeepSeek 官方默认启用联网工具，自定义接口默认由模型提供搜索能力，普通回复不证明已联网），输入问题即可查看回答与来源。仅发送本次问题，不读取角色或聊天内容。接口可能计费。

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
