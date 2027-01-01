# 私人邻域（PrivateDomain）项目索引

## 2.24.0（Build 75）分片增量存储、世界观分组共用、原生互动选项与版本卡修复

- **分片增量持久化与 O(1) 索引**：新增 `Sources/Services/ShardedWorkspace.swift`，拆分 `Data/manifest.json` 与 `Data/shards/`（`characters.json`、`lorebooks.json`、`regexScripts.json` 及按会话分片），`TavernStore.scheduleSave` 借助 CoW 数组缓冲标识仅写入改动分片；`WorkspaceLookupIndex` 提供 O(1) 角色/世界书/正则反查与世界观缓存，兼容回退旧版 `Data/workspace.json`；`WorkspaceRecovery` 恢复备份直接落盘分片。
- **备份与版本归并修复**：`StorageService.backupWorkspace` 在关闭独立图库备份时仍保留 `versions[].galleryPhotoId` 引用的图库记录，杜绝恢复后悬空引用；`TavernStore+Versions.swift` 新增 `mergeCharacter(_:into:label:)` 与 `MergeCharacterAsVersionSheet`，可将独立角色卡归入目标角色版本槽位并保留世界书、正则（重绑到槽位 UUID）、头像关联和旧会话版本锁，不改变目标全局生效版。
- **仅展示世界观标签与反向共用绑定**：`CharacterCard` 与 `Lorebook` 新增 `worldLabel: String?`（`decodeIfPresent` 向后兼容），永不发给剧情/导演模型，也不写入 SillyTavern/Tavo 导出卡；角色库与世界书支持按世界观筛选分组、四态角标（`全局`/`共用 · N人`/`专属 · XX`/`未关联`）及 `WorldLabelSheet` 一键引用同世界书；`LorebookDetailView` 新增 `LorebookCharacterBinderSheet` 反向多选角色（支持按世界观全选、默认仅绑当前版或切换「同步到该角色所有版本卡」，零正文复制）；新建群聊按选角显示跨世界观提示。
- **原生互动选项**：新增 `Sources/Services/ChoiceExtractor.swift` 与 `Sources/Views/Chats/ChoiceStripView.swift`，自动识别 `<choices>`/`<options>`、HUD `选项1：...` 行及简洁末尾编号/字母列表，气泡内剔除标签并在末条回复下方渲染轻量胶囊（点击发送 / 笔形填入草稿 / 换一批 / 折叠）；`ChatSession` 新增 `interactiveChoiceMode`（默认关闭），可在右侧抽屉按会话开启 `[互动选项协议]` 尾缀引导。
- **版本卡自动识别增强**：`GalleryImportView` 在识别到含卡 PNG 时默认开启挂载并自动预选同名/前缀匹配角色（不自动覆盖全局生效版）；`BeautyGalleryView` 右上角菜单新增「重扫所有 PNG 含卡信息」与「补录角色卡原图 PNG」。
- 新增 `Tests/Build75Tests.swift`（7 条回归测试），覆盖分片增量跳过与旧版回退、关图库备份保留版本图库记录、合并角色为版本槽、`worldLabel` 兼容与导出/提示词隔离、反向多选与标签缓存清理、选项解析与剥离、会话互动选项开关。

## 2.23.1（Build 74）流畅度优化

- 去掉聊天滚动区、群聊角色条、角色库标签条和左抽屉的全屏 `.liquidScrollFade` 离屏遮罩，并移除抽屉开关时的整屏动态 `.blur()`，保留缩放景深动画。
- `liquidGlass` 增加 `useMaterial` 开关且 `shadowRadius <= 0` 不挂阴影；聊天滚动气泡、气泡操作条、群聊角色条、美图筛选胶囊、角色卡美照角标和 `VelvetCard` 默认改为轻量渐变玻璃底，顶栏和输入框保留静态毛玻璃。
- 修复 `MessageThumbnailView` 主线程读取原图解码问题（跟随工作区目录异步降采样至 `336px` 并复用缓存）；`GalleryImage` 缩略图（`<= 640px`）离开视野不再清空并先同步查缓存；`PhotoPager` 增加会话内 `previewCache`（6 张 / 36 MB），放大细节解码阈值提至 `1.25x`、上限 `3200px`（补 `Tests/PhotoPagerTests.swift` 回归测试）。
- 启用轮播壁纸时不再解码绘制底层主题大图，轮播与背景图上限统一为 `2048px`；流式吐字节奏由 `25ms` 改为 `33.3ms`（30Hz 对齐刷新率）；蓝气泡分段移除嵌套 `LazyVStack`；`ChatRoomView` 与 `TavernStore` 缓存深度正则判断与状态栏角色集合；`AutoContinueMerger.requiresRichHTMLRendering` 加快速短路；`BeautyGalleryView` 筛选计数单次遍历；`RichMessageWebView` `iframe` `MutationObserver` 限制 `attributeFilter`。

## 2.23.0（Build 73）多版本角色与对话锁定

- 角色详情从「添加版本卡」选择美图库里的含卡 PNG，或从相册、文件、剪贴板导入。每个角色保留一份主卡和多个独立快照，单次只生效一版。点击版本卡可比较开场、世界书和正则，确认时决定是否同步头像。版本菜单可重命名或卸下，卸下保留原图。编辑主卡与导出当前版分开操作。
- 新对话默认选用全局版。新建群聊勾选角色后、邀请入群前或快捷新建单聊时可直接指定版本。右抽屉「角色与版本」可单独切换本对话。主卡锁用角色 UUID 表示，老会话没有版本记录时沿用主卡。版本失效时回退并提示，历史消息不重写。
- 美图库保留原字节，省空间模式跳过含卡 PNG。剧情图、壁纸和生效版相互独立。工作区沿用 schema 2。关闭图库备份时版本卡原图仍随角色备份，恢复时会同步重映射冲突文件名。
- 头像按工作区目录和文件名隔离缓存。Tests/InterfacePreviewTests.swift 通过实际像素检查同名异图与壁纸切换。
- 主要入口为 Sources/Models/CharacterCardVersion.swift、Sources/ViewModels/TavernStore+Versions.swift、Sources/Views/Gallery/VersionShelf.swift 和 SessionVersions.swift。Tests/CharacterVersionTests.swift 验证版本隔离和媒体恢复。build/ 下 IPA、测试预览与验收记录可重新生成。

## 2.22.1（Build 71）大图翻页

全屏查看改用原生横向分页，保留当前页及左右相邻页，优先使用图库缩略图，后台补齐清晰预览。放大才读高分辨率细节，翻页复位时保留原预览。实现见 Sources/Views/Gallery/PhotoPager.swift，连续往返、缩放、删图及迟到的异步结果测试见 Tests/PhotoPagerTests.swift。

## 2.22.0（Build 70）角色美图

- 角色库点张数直接全屏，角色详情首屏可横滑、添加和看全部。左抽屉、角色库和更多页可进入美图库，切换「浏览分类」和「角色绑定」进行多选整理。删除角色保留美照和原角色名。
- 聊天右抽屉可看会话角色美照，选择已勾选壁纸的范围、遮罩和间隔（默认 120 秒）。聊天「＋ → 角色剧情图」只取本会话角色的剧情图与旧视频。插入剧情只供阅读，添加到输入框后才成为待发附件。
- 数据原件为 Data/workspace.json 和媒体资源目录内扁平原图。工作区仍为 schema 2。手动导入默认两项用途都关闭。省空间会转为最高 4096 像素 JPEG。备份默认不带独立美图库，勾选后分块打包原图。独立原图可在系统文件 App 拷出。恢复备份时会保留本机独有的美图，缺失角色转为原名快照。
- 源码入口见 Sources/Models/BeautyGallery.swift、Sources/ViewModels/TavernStore+Gallery.swift、Sources/Services/GalleryMediaService.swift、Sources/Services/GalleryBackup.swift、Sources/Views/Gallery/。Tests/BeautyGalleryTests.swift 覆盖迁移、引用、用途、去重与大图恢复。Tests/InterfacePreviewTests.swift 生成 gallery 系列模拟器截图，可重新生成。

2.21.2（Build 69）在完整请求地址模式下提示补全域名、`/v1` 和模型列表地址。只在用户选择补全时修改编辑中的地址。测试、聊天、联网制卡和模型列表能识别返回网页的接口。入口见 `Sources/Views/Settings/APIConnectionListView.swift`，地址规则见 `Sources/Models/APIConnection.swift`，网页检查复用 `Sources/Services/HTTPDocument.swift`。回归用例见 `Tests/LLMClientTests.swift`，模拟器预览由 `Tests/InterfacePreviewTests.swift` 生成。

2.21.1（Build 68）修复 OpenAI 兼容中转的响应识别。聊天解析兼容内容片段数组、`data`/`result` 包装、OpenAI Responses 的 `output_text` 与 SSE 事件，并在自动协议模式下对明确的 404/405/501 协议不匹配回退到 `/responses`。设置页可选择自动、Chat Completions 或 Responses。实现见 `Sources/Models/APIConnection.swift`、`Sources/Services/LLMClient.swift`、`Sources/StudioResearch.swift` 和 `Sources/Views/Settings/APIConnectionListView.swift`，回归用例见 `Tests/LLMClientTests.swift`。

2.21.0 增加按会话保存的文字草稿、消息收藏和分支内检索。翻查历史时只显示相邻的 30 条消息。工作区加载失败时暂停写入，完整备份须先预览确认。关键实现见 `Sources/Services/ChatHistory.swift`、`Sources/Models/ChatDraft.swift`、`Sources/Services/WorkspaceRecovery.swift` 和 `Sources/Views/Chats/SessionSearchSheet.swift`。新增回归测试在 `Tests/ChatHistoryTests.swift` 与 `Tests/WorkspaceRecoveryTests.swift`。模拟器样例在构建产物 `InterfacePreviews` 中，`build/ui-preview/` 的预览可随构建重新生成。

2.20.0 全面升级为「雾港流璃（Liquid Glass）」Apple 原生通透玻璃质感与动效。聊天顶栏、气泡、快捷栏与输入栏升级为通透磨砂玻璃胶囊，保留全屏雾港氛围与滚动边缘渐隐；思考与加载文案接入流光动效与弹簧展开，抽屉加入景深缩放与虚化转场，左抽屉与角色库标签升级为液态玻璃滑块。同步精简群聊底部控件与重复场景徽章、修复浅色模式下 HTML 卡片灰框、修复语音/生图生成按钮低对比度并统一表单暗色体系。

2.19.3 新增可选的 Gemini 原生生图协议。生图接口和聊天配图共用同一开关，保留旧模板和模型列表地址。提交、任务查询和图片下载分别提示错误。见 `Sources/Services/ImageEndpoint.swift`、`Sources/Services/ImageResponse.swift` 和 `Tests/GeminiImageTests.swift`。

2.19.2 生图设置识别域名、控制台和常见 OpenAI 兼容基础地址，可点「补全生图地址」填入完整路径。生成接口与图片下载链接返回网页时分别提示，不自动重试。见 `Sources/Services/ImageEndpoint.swift`、`Sources/Services/MediaClient.swift` 和 `Tests/ImageEndpointTests.swift`。

2.19.1 生图接口编辑页与剧情配图页始终显示「生图模型」。打开后按已填地址和密钥查询模型列表，支持搜索、手填、同源自定义列表地址和 SD WebUI checkpoint。旧版自定义模板未主动选模型时继续按原参数发送。列表解析见 `Sources/Services/ImageModelCatalog.swift`，交互见 `Sources/Views/Settings/ImageModelPicker.swift`。

2.19.0 在「更多 → 模型与服务」加入语音和生图。长按回复朗读，按接口和角色保存音色。场景插图按消息候选独立存放，仅供阅读，可另存到角色剧情素材。接口模板见 `Sources/Models/MediaEndpoint.swift`，请求和结果解析见 `Sources/Services/MediaClient.swift`，入口见 `ChatMediaSheet.swift`、`MediaEndpointEditor.swift`。回归测试在 `Tests/MediaServiceTests.swift`。

2.18.2 修复聊天 HTML 首次测量后仍停在预估高度的问题。正文和独立场景卡片共用高度更新逻辑，按消息候选与内容隔离。修复首个内嵌文档编号丢失。`Tests/HTMLCardTests.swift` 覆盖滑出屏幕再返回、点击详情和手动折叠。

2.18.1 联网制卡和联网搜索每轮自动附带手机本地日期、星期、时分秒与 UTC 偏移，始终开启。单聊和群聊在右侧栏用「读取系统时间」单独设置，默认关闭，旧会话升级后也默认关闭。共用 `Sources/Services/DeviceTimeContext.swift`，不写入对话记录，不改动角色静态提示词与剧情时间。

2.18.0 在角色库与更多页提供「联网制卡」。与「联网搜索」共用本机历史侧栏和提示词预设，各自恢复最近选中的对话。回答可在本机整理成新角色草稿，确认后保存。旧版工作区升级时新增空记录，不修改已有角色会话和酒馆预设。

2.17.0 优化聊天、角色库与侧栏。普通气泡模式下，角色名和候选切换放到正文上方。即时聊天继续按段显示对白。内置「丝绒午夜」使用雾港夜景，可在会话设置中关闭背景。苏晚晴与陆沉舟使用内置插画，用户选择的头像优先。原有角色卡、主题和备份格式保持不变。

2.16.0 新建或重开单聊、群聊时可选择④即时聊天，按段显示对白，整个会话锁定模式。普通会话仍可在主题搭配中组合①与③。

2.15.0 在「更多 → 设置、备份与最近删除 → 思考动效」选择每轮随机、固定动效或圆润团子。支持实时预览、大小和速度调节。绘制代码来自 [ThinkingAnimations](https://github.com/chiziigam/thinking-animations/tree/9582dea9556c3437f18aa5686e8cdcf4309149d2)，MIT 许可见 Sources/ThinkingAnimations/ThinkingAnimations-MIT.txt。

2.14.12 「正在整理思绪…」左侧使用圆润版追星连跳团子，开启减弱动态效果时显示静态团子。

2.14.11 思考栏标题左侧显示眨眼的小团子，正文出现后隐藏。

2.14.9 等待回复时显示眨眼的小兔团子和思考泡泡，收到思考内容后浮现小爱心。

2.14.8 在正文出现前显示星点连线动画，遵循系统减弱动态效果设置。

2.14.7 角色输出时仅刷新当前气泡，后台解析正文与字数，长文按段落显示，保留定期保存与断流续写。

2.14.4 认知设定在本角色回应前再次确认。长记忆支持单独设置首次提取轮次和后续间隔，按分支增量合并，失败保留进度。

2.14.3 修复角色库紧凑和大图模式下横向封面挤占相邻列、文字与菜单越界的问题。

2.14.2 联网搜索改用对话布局，支持实时正文、查阅记录、来源和追问。新对话清空当前搜索记录。

2.14.1 群聊和上帝模式明确交代动作、对象和结果，保留各角色的视角边界。

2.14.0 新增认知修改。点聊天输入框旁的人头像图标，选择角色并编辑当前认知，可选改一项会话共享状态。「发送修改」请目标角色立即回应一次，「仅应用」保存后等待下一轮。展开记录可回退。普通输入按剧情发展，禁用直接写入变量的宏。

2.14.6 可直接点已发消息下的「继续生成」，历史消息会保留原后续并新开分支。剧情优先，自动长记忆等待三秒空闲。断流保留已有正文，可从角色回复末尾续写。

角色回复结束或打断后：左侧重新生成候选，中间继续生成同一条消息，右侧 AI 替我发一轮（直接发送玩家剧情，再由角色回复；不发送草稿和待选附件）。代写期间停止可取消发送。每段角色内心戏可独立展开。

更多 → 模型与服务：可选 DeepSeek Flash / Pro 或自定义 Chat Completions 接口。基础地址自动补路径；完整请求地址按原路径发送，非标准路径手填模型 ID。

更多 → 联网搜索或联网制卡，选择已保存的 HTTPS 连接，点击「预设」添加系统提示词。DeepSeek 官方默认启用联网工具，自定义接口默认由模型提供搜索能力。请求仅使用选中预设、本次问题和当前对话最近已完成的问答。制卡最多 12 轮，搜索最多 3 轮，内容按长度截取。普通回复不证明已联网，接口可能计费。

- **项目名称**：私人邻域（`PrivateDomain`）
- **定位**：模仿 Tavo 打造的高兼容性 iOS 16+ 原生 SwiftUI AI 角色扮演酒馆客户端（纯本地数据存储、BYOK 私有 API、全生态文件格式导入导出）。
- **最后更新**：2027-01-01
- **当前版本**：`2.23.1` (Build `74`)
- **仓库地址**：`https://github.com/zhu101111/PrivateDomain`

## 目录与关键文件

| 路径 | 用途 | 性质 |
| :--- | :--- | :--- |
| `project.yml` | XcodeGen 工程定义（iOS 16.0 / Swift 5.0 / App + UnitTest 双 Target） | 原件 |
| `Sources/Info.plist` | 应用展示名（私人邻域）、文件类型声明（`.charx`/`.jsonl`/`.thm`）、相册权限 | 原件（防 XcodeGen 覆写） |
| `Sources/Models/` | 角色卡、世界书、预设、正则、会话/群聊/人设、API 连接、主题与备份模型 | 原件 |
| `Sources/Services/` | 零依赖 ZIP/CHARX 编解码、PNG `chara`/`ccv3` 块编解码、全格式解析导出、宏/正则/世界书/上下文投影器（物理隔离+内心独白隔离+Prompt Caching）/导演模型与硬拦截引擎、多协议 SSE/JSON LLM 客户端、本地存储 | 原件 |
| `Sources/ViewModels/TavernStore.swift` | `@MainActor` 全局状态中心（异步冷启动、全格式导入、单聊/群聊流式与导演自动编排、事务安全完整回溯 Rewind） | 原件 |
| `Sources/Views/` | SwiftUI 聊天主界面、会话抽屉、角色库与更多设置 | 原件 |
| `Sources/StudioView.swift`、`Sources/StudioPanels.swift`、`Sources/Models/StudioNotebook.swift` | 联网制卡与搜索界面、预设、对话和历史管理，随工作区保存与备份 | 原件 |
| `Sources/StudioResearch.swift`、`Sources/StudioStream.swift`、`Sources/Services/StudioCardDraft.swift` | 构建请求、接收流式搜索结果、在本机生成可编辑的角色草稿 | 原件 |
| `Sources/Resources/Assets.xcassets/` | 应用图标、主题色和三张雾港插画（Wanqing、Chenzhou、MistHarbor） | 原件 |
| `Tests/` | 格式解析、酒馆引擎、多角色群聊物理隔离/场景精确人数与晚入场防泄漏/导演特征档案与硬拦截、第一人称强制锁定、前置导演 HTML 净化、实时状态栏正则与 MVU（`[InitVar]`/`<UpdateVariable>`/`<StatusPlaceHolderImpl/>`）桥接、WebView 高度防跳顶及完整回溯单元测试和界面截图测试 | 原件 |
| `.github/workflows/build-ipa.yml` | `macos-26` 全自动单测、Release 构建、`Info.plist` 门禁校验与无签名 `.ipa` 打包 | 原件 |
| `build/PrivateDomain-unsigned.ipa` | 云编译产出的无签名侧载安装包 | 可重跑生成 |

模拟器界面预览由 `Tests/InterfacePreviewTests.swift` 使用隔离的演示工作区生成。构建产物 `InterfacePreviews` 中的截图可重新生成。本机 `build/ui-preview/` 保存界面对比和本次插画提示词。

## 2.6.0 (30)

海蓝配色、群聊视角滑动切换、点击会话标题查看上下文。角色库可切换大图和紧凑布局，卡片菜单可继续最近单聊。新会话默认 512K，旧会话保留设置。旧版未指定默认上限的配置升级为 512K，可在默认设置改回跟随预设。模型实际容量由服务商决定。

## 2.6.1 (31)

深色背景下默认柔化亮色气泡与输入框，可在聊天主题中关闭。原主题数据不变。降低更多页扫描按钮亮度。
