# 私人邻域 (PrivateDomain)

一款面向 iOS 16+ 的原生 SwiftUI AI 角色扮演酒馆客户端，参考 **Tavo** 与 **SillyTavern** 生态设计。采用纯本地存储、零第三方依赖架构，支持多协议私有 API 直连与全格式角色卡、世界书、预设、正则、主题及聊天记录双向兼容。

## 核心特性

### 角色语音与剧情插图

在「更多 → 模型与服务」选择聊天、语音或生图。三类设置互不影响。语音和生图各自选默认接口，左滑删除、右滑设为默认。最新角色回复旁有「朗读」「配图」快捷按钮，旧消息也可长按操作。首次使用可以直接从聊天里添加接口。保存配置时只做本地检查，试听和测试生图会实际请求服务商，可能产生费用。

- **朗读回复**。长按角色回复，确认文字、接口和音色后点「生成语音」。可为不同接口下的每个角色单独记住音色，群聊默认选择发言角色。重播使用当前预览里的音频。支持 AVAudioPlayer 能解码的文件，推荐 MP3 或 WAV。
- **给这条剧情配图**。长按消息或点输入框旁的「＋ → 生成剧情插图」。优先取本条场景事实，否则取可见正文。「＋」有输入草稿时优先用草稿。先修改画面提示词再生成，应用不会自动上传聊天记录。
- **插图仅供阅读**。点「插入剧情」后图片跟随该条消息的当前候选，点图看大图，也可移除。它不会成为模型输入或触发回复。可另存到所选角色的「剧情素材」。只有明确添加到输入框并发送，才会作为聊天图片处理。插图与附件按 JPEG 保存，最长边 4096 像素，每张不超过 8 MB。

#### 自定义接口

可选[硅基流动语音](https://docs.siliconflow.cn/docs/api/audio-speech-post)和[生图](https://docs.siliconflow.cn/docs/api/images-generations-post)、OpenAI 兼容 HTTP、[GPT-SoVITS](https://github.com/RVC-Boss/GPT-SoVITS/blob/main/api_v2.py)、[SD WebUI](https://github.com/AUTOMATIC1111/stable-diffusion-webui/wiki/API)或从空白模板开始。模型与音色以当前服务商提供的名称为准。局域网接口需替换示例 IP，GPT-SoVITS 的音色填服务器能读取的参考音频路径。

1. 填完整 HTTP(S) 地址。请求头用 JSON 对象，例如 `{"X-API-Key":"{{key}}"}`。建议使用 HTTPS，未填密钥会跳过引用密钥变量的请求头。
2. POST 或 PUT 使用 JSON 请求体，GET 使用查询参数，POST 表单使用 URL 编码。参数写作 JSON 对象，如 `{"line":"{{text}}","speaker":"{{voice}}"}` 或 `{"input":{"prompt":"{{prompt}}","size":"{{size}}"}}`。可用 `{{model}}` 指定模型，音色和模型也可用于 URL 路径。
3. 直接返回文件时留空返回字段。JSON 返回可用 `data[0].url`、`images[0]` 或 `result.audio` 指定完整链接、Base64 或 data URL。下载链接需可直接访问，不会转发 API 密钥。使用最终地址，接口不跟随重定向。
4. 异步服务可填任务 ID 字段、同源 GET 查询地址（如 `https://example.org/jobs/{{id}}`）和状态字段。返回字段对应查询完成后的文件。每两秒查询一次，最多 90 次。取消只停止客户端等待，不保证终止服务端任务。未支持需要另外签名、WebSocket、流式分片或多步工作流的专用协议。

密钥随接口设置保存在本机。导出不含密钥的备份时，排除语音和生图配置及角色音色，避免模板或地址中夹带敏感值。已保存的剧情插图和角色素材仍可恢复。

### 1. 对话与酒馆引擎
- **多协议直连**：支持 OpenAI 兼容接口（OpenRouter / DeepSeek / 反代 / 本地 Ollama）、Anthropic Claude 原生与 Google Gemini 原生协议；支持 SSE 实时流式输出、自动拉取模型列表、连通性测试与多模态图片发送。
- **多样化对话模式**：
  - 支持单聊与多角色群聊，普通气泡模式下角色名与候选切换位于正文上方。
  - 支持「即时聊天」按段显示对白模式，也可在普通会话的主题搭配中自由组合样式。
  - 正文 HTML 和独立场景卡片随内容自动调整高度。滚动返回、点开详情或切换候选时按当前卡片重新布局。
  - 内置「丝绒午夜」等主题与插画资源，支持自定义背景图、关闭会话背景、配色、气泡圆角/透明度、字号与 CSS 样式。
- **群聊编排与状态隔离**：支持物理级跨场景可见性隔离、`<thought>` 角色内心戏独立展开与隔离、独立导演模型 JSON 仲裁与后端代码层生死/昏迷/禁言/离场硬拦截、Prompt Caching 三段式布局，以及双模型客观场景 HTML 渲染。
- **分支、续写与回溯**：
  - 支持 Swipe 候选切换与重新生成、消息继续续写、AI 代写玩家回合（直接发送玩家剧情并触发角色回复）。
  - 支持单流 `parent_id` 消息树平行分支与完整事务回溯（Rewind 删除楼层时同步回滚角色状态、`chatVariables` 会话变量及 `source_msg_id` 溯源长记忆）。
  - 支持断流保留已有正文并从末尾续写。
- **认知修改与长记忆**：支持在角色回应前编辑角色当前认知与会话共享状态并支持回退；长记忆支持单独配置首次提取轮次与后续间隔，按分支增量合并。
- **思考动效**：支持每轮随机、固定动效或圆润团子动效，支持实时预览、大小与速度调节，并遵循系统「减弱动态效果」设置。思考动效绘制代码来自 [ThinkingAnimations](https://github.com/chiziigam/thinking-animations/tree/9582dea9556c3437f18aa5686e8cdcf4309149d2)（MIT 许可见 [`Sources/ThinkingAnimations/ThinkingAnimations-MIT.txt`](Sources/ThinkingAnimations/ThinkingAnimations-MIT.txt)）。

### 2. 全格式导入与导出
- **角色卡**：
  - `.png`：原生解析 `tEXt` / `iTXt` / `zTXt` 元数据块（优先 `ccv3`，回退 `chara` Base64 JSON），支持从「文件」App 或「相册原图」直导，并支持带元数据回写导出。
  - `.json`：兼容 **CCv1 / CCv2 / CCv3 / Pygmalion** 规范，自动拆解内嵌 `character_book` 世界书与 `alternate_greetings` 多开场白。
  - `.charx`：内置零依赖 ZIP 解压/打包引擎，完整读写 `card.json` 与 `assets/` 中的头像及立绘资源。
  - **URL 导入**：支持粘贴 Chub.ai 角色页链接或任意 `.png` / `.json` / `.charx` 直链。
- **酒馆生态扩展**：
  - **世界书（Lorebook / World Info）**：支持 SillyTavern `.json`（数组/字典格式）导入导出，支持常驻条目、关键词/正则触发、选择性次关键词、递归扫描、位置/深度注入与 Token 预算控制。
  - **预设（Preset）**：支持导入导出 SillyTavern / Tavo 预设 `.json`（采样参数与 `prompt_order` 提示词块排序）。
  - **正则脚本（Regex）**：支持导入导出 `.json`（兼容 `/pattern/gim` 语法、用户输入/AI 输出/提示词作用域与实时测试台）。
  - **聊天记录**：双向导入导出 SillyTavern `.jsonl`（保留多候选 `swipes` 与思考过程 `reasoning`）。
  - **主题样式（`.thm`）**：支持 `.thm` 主题包导入导出。
  - **完整数据备份**：支持一键导出含或不含 API 密钥及内嵌图片的完整备份包，方便跨设备迁移恢复。
- **宏引擎**：支持 `{{char}}`、`{{user}}`、`{{persona}}`、`{{time}}`、`{{date}}`、`{{random::a::b}}`、`{{roll::1d20}}`、`{{setvar::k::v}}`、`{{getvar::k}}`、`{{addvar::k::n}}`、`{{setglobalvar::k::v}}`、`{{getglobalvar::k}}` 等常用宏。

### 3. 内置工具
- **设备时间**在联网制卡和联网搜索中始终开启。单聊和群聊默认关闭，可在聊天右侧栏的「读取系统时间」按会话单独开启。开启时每轮向模型提供设备的公历日期、星期、时分秒与 UTC 偏移。时间提示不另存为聊天记录，剧情另有时间设定时沿用剧情时间。预设中手动写入的时间宏仍按原规则展开。
- **模型与服务**：在「更多 → 模型与服务」中可选 DeepSeek Flash / Pro 或自定义 Chat Completions 接口，基础地址自动补全路径，完整请求地址按原路径发送。
- **联网制卡**可从「角色库 → 联网制卡」或「更多 → 联网制卡」进入。输入作品和角色名，或描述原创角色。可以反复追问并修改设定。点回答下的「填入角色卡」本地整理姓名、设定、开场白等字段，检查后点「保存角色」添加新卡。无法识别格式时会将原文放入设定，方便手动修改。
- **联网搜索**位于「更多 → 联网搜索」。点击顶部标题可选模型和已保存的 HTTPS 连接。开启联网工具需服务支持 DeepSeek 联网查询，关闭时能否联网取决于模型服务。请核对来源，接口可能收费。
- **对话预设**在输入框点「预设」添加、编辑或选择，也可复制聊天预设中已启用的静态文本。修改只影响之后的联网请求。不会展开酒馆宏、读取角色会话或改变聊天默认预设。
- **历史对话**点左上角侧栏查看、搜索、重命名或删除。右上角新建对话会保留旧记录。两种入口分别恢复上次对话，切换连接会另开一段。完整记录、草稿、来源和预设保存在本机，随工作区备份。请求会发送当前预设、问题以及本段对话最近的已完成问答，制卡最多 12 轮，普通搜索最多 3 轮，过长内容会截短。旧版未写入本机的记录无法恢复。

## 项目结构

| 路径 | 说明 |
| :--- | :--- |
| `project.yml` | XcodeGen 工程定义（iOS 16.0 / Swift 5.0 / App 与 UnitTest 双 Target） |
| `Sources/` | 应用源码、数据模型、酒馆引擎服务、SwiftUI 视图与资源文件 |
| `Tests/` | 格式解析、酒馆引擎、群聊隔离、回溯逻辑与界面预览单元测试 |
| `.github/workflows/build-ipa.yml` | GitHub Actions（`macos-15`）自动化单测、构建与无签名 IPA 打包工作流 |

## 构建与侧载安装

1. 仓库通过 GitHub Actions（`macos-15`）自动执行 `xcodegen generate`、运行 iOS 模拟器单元测试并构建打包无签名 `PrivateDomain-unsigned.ipa`（位于 Actions Artifact 或本地 `build/PrivateDomain-unsigned.ipa`）。
2. 使用 **Sideloadly**、**AltStore**、**SideStore** 或 **TrollStore** 将 `.ipa` 侧载安装至 iOS 16+ 设备即可使用。
