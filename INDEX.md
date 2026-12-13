# 私人邻域（PrivateDomain）项目索引

## 2.7.0 (32)

私人邻域的角色库打开联网制卡，媒体魔盒打开工具箱的角色素材联动。两台设备允许本地网络，保持页面在前台，输入魔盒六位码。可分享 40 个临时素材，单个不超过 96 MB。离开前请另存。Pixiv 打开作品详情提取原图，其他站点由内置浏览器选取可访问的媒体。DeepSeek 制卡需支持图片与联网工具的连接，可能产生 API 费用。


- **项目名称**：私人邻域（`PrivateDomain`）
- **定位**：模仿 Tavo 打造的高兼容性 iOS 16+ 原生 SwiftUI AI 角色扮演酒馆客户端（纯本地数据存储、BYOK 私有 API、全生态文件格式导入导出）。
- **最后更新**：2026-12-13
- **当前版本**：`2.7.0` (Build `32`)
- **仓库地址**：`https://github.com/zhu101111/PrivateDomain`

## 目录与关键文件

| 路径 | 用途 | 性质 |
| :--- | :--- | :--- |
| `project.yml` | XcodeGen 工程定义（iOS 16.0 / Swift 5.0 / App + UnitTest 双 Target） | 原件 |
| `Sources/Info.plist` | 应用展示名（私人邻域）、文件类型声明（`.charx`/`.jsonl`/`.thm`）、相册权限 | 原件（防 XcodeGen 覆写） |
| `Sources/Models/` | 角色卡、世界书、预设、正则、会话/群聊/人设、API 连接、主题与备份模型 | 原件 |
| `Sources/Services/` | 零依赖 ZIP/CHARX 编解码、PNG `chara`/`ccv3` 块编解码、全格式解析导出、宏/正则/世界书/上下文投影器（物理隔离+内心独白隔离+Prompt Caching）/导演模型与硬拦截引擎、多协议 SSE/JSON LLM 客户端、本地存储 | 原件 |
| `Sources/ViewModels/TavernStore.swift` | `@MainActor` 全局状态中心（异步冷启动、全格式导入、单聊/群聊流式与导演自动编排、事务安全完整回溯 Rewind） | 原件 |
| `Sources/Views/` | 4 Tab 原生 SwiftUI 界面（对话 / 角色 / 工坊 / 设置） | 原件 |
| `Sources/Resources/Assets.xcassets/` | 1024×1024 纯 RGB 无 Alpha 应用图标与主题色 | 原件 |
| `Tests/` | 格式解析、酒馆引擎、多角色群聊物理隔离/场景精确人数与晚入场防泄漏/导演特征档案与硬拦截、第一人称强制锁定、前置导演 HTML 净化、实时状态栏正则与 MVU（`[InitVar]`/`<UpdateVariable>`/`<StatusPlaceHolderImpl/>`）桥接、WebView 高度防跳顶及完整回溯单元测试（78 个 XCTest 用例） | 原件 |
| `.github/workflows/build-ipa.yml` | `macos-15` 全自动单测、Release 构建、`Info.plist` 门禁校验与无签名 `.ipa` 打包 | 原件 |
| `build/PrivateDomain-unsigned.ipa` | 云编译产出的无签名侧载安装包 | 可重跑生成 |

## 2.6.0 (30)

海蓝配色、群聊视角滑动切换、点击会话标题查看上下文。角色库可切换大图和紧凑布局，卡片菜单可继续最近单聊。新会话默认 512K，旧会话保留设置。旧版未指定默认上限的配置升级为 512K，可在默认设置改回跟随预设。模型实际容量由服务商决定。

## 2.6.1 (31)

深色背景下默认柔化亮色气泡与输入框，可在聊天主题中关闭。原主题数据不变。降低更多页扫描按钮亮度。
