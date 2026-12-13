import Foundation

enum SampleDataFactory {
    static func makeInitialWorkspace() -> TavernWorkspaceData {
        let midnightTheme = ChatTheme(
            name: "丝绒午夜",
            backgroundHex: "#091319",
            backgroundSecondaryHex: "#10232B",
            backgroundDimOpacity: 0.52,
            userBubbleHex: "#215357",
            userTextHex: "#F5F3EE",
            assistantBubbleHex: "#142832",
            assistantTextHex: "#ECEAE4",
            accentHex: "#81E4CB",
            bubbleOpacity: 0.96,
            bubbleCornerRadius: 18,
            fontSize: 15.5,
            lineSpacing: 6,
            avatarShape: .circle,
            isBuiltIn: true
        )

        let parchmentTheme = ChatTheme(
            name: "羊皮纸书房",
            backgroundHex: "#F4EFE6",
            backgroundSecondaryHex: "#EAE2D3",
            backgroundDimOpacity: 0.25,
            userBubbleHex: "#4E3E31",
            userTextHex: "#FAF7F2",
            assistantBubbleHex: "#FDFBF7",
            assistantTextHex: "#261F19",
            accentHex: "#9F6B30",
            bubbleOpacity: 0.98,
            bubbleCornerRadius: 16,
            fontSize: 15.5,
            lineSpacing: 6.2,
            avatarShape: .rounded,
            isBuiltIn: true
        )

        let mistBlueTheme = ChatTheme(
            name: "深海雾蓝",
            backgroundHex: "#0B121C",
            backgroundSecondaryHex: "#121E2E",
            backgroundDimOpacity: 0.45,
            userBubbleHex: "#213854",
            userTextHex: "#F1F5FA",
            assistantBubbleHex: "#142131",
            assistantTextHex: "#E4ECF5",
            accentHex: "#8AB8E6",
            bubbleOpacity: 0.95,
            bubbleCornerRadius: 18,
            fontSize: 15.5,
            lineSpacing: 6,
            avatarShape: .circle,
            isBuiltIn: true
        )

        let velvetRoseTheme = ChatTheme(
            name: "酒红天鹅绒",
            backgroundHex: "#120C10",
            backgroundSecondaryHex: "#1E131A",
            backgroundDimOpacity: 0.48,
            userBubbleHex: "#472434",
            userTextHex: "#FAF2F5",
            assistantBubbleHex: "#1D151B",
            assistantTextHex: "#F3E9EE",
            accentHex: "#DFA0AD",
            bubbleOpacity: 0.96,
            bubbleCornerRadius: 18,
            fontSize: 15.5,
            lineSpacing: 6,
            avatarShape: .circle,
            isBuiltIn: true
        )

        let novelPreset = ChatPreset(
            name: "沉浸小说体（默认）",
            note: "兼顾文学描写、心理活动与对话节奏的通用酒馆预设",
            temperature: 0.88,
            topP: 0.95,
            topK: 50,
            frequencyPenalty: 0.1,
            presencePenalty: 0.1,
            maxResponseTokens: 1400,
            maxContextTokens: ChatPreset.defaultContextTokens,
            streamResponse: true,
            promptBlocks: ChatPreset.defaultBlocks(),
            isBuiltIn: true
        )

        let briskPreset = ChatPreset(
            name: "轻快日常对话",
            note: "偏自然口语与快节奏互动，减少冗长旁白",
            temperature: 0.78,
            topP: 0.92,
            topK: 40,
            frequencyPenalty: 0.0,
            presencePenalty: 0.0,
            maxResponseTokens: 700,
            maxContextTokens: 12000,
            streamResponse: true,
            promptBlocks: ChatPreset.defaultBlocks(
                mainPrompt: "请以自然、生动、贴近日常聊天的口吻扮演 {{char}} 与 {{user}} 交流。回复简练有情绪张力，动作描写控制在 1-2 句之内。",
                postHistory: "紧扣 {{user}} 的上一句话直接回应，不要替 {{user}} 说话或行动。"
            ),
            isBuiltIn: true
        )

        let demoLorebook = Lorebook(
            name: "雾港酒馆 · 世界设定集",
            description: "内置演示世界书，包含关键地点与规则条目，展示关键词自动触发效果",
            scanDepth: 6,
            tokenBudget: 1200,
            recursiveScanning: true,
            isGlobalActive: false,
            entries: [
                LorebookEntry(
                    comment: "星灯酒馆规则",
                    keys: ["酒馆", "星灯", "规矩", "吧台"],
                    content: "「星灯酒馆」位于雾港老街尽头，只在雨夜与午夜后亮起琥珀色油灯。店内禁止动武，客人可以用一段真实秘密换取一杯特调饮品。",
                    isEnabled: true,
                    isConstant: true,
                    position: .beforeChar
                ),
                LorebookEntry(
                    comment: "雾港钟楼秘闻",
                    keys: ["钟楼", "雾港", "怀表", "异象"],
                    content: "雾港钟楼每逢大雾天会多敲响第十三声。据说持有银色怀表的人，能在第十三声钟响时推开酒馆后门进入「邻域夹层」。",
                    isEnabled: true,
                    isConstant: false,
                    position: .afterChar
                )
            ]
        )

        let sampleChar1 = CharacterCard(
            name: "苏晚晴",
            nickname: "苏晚晴",
            description: "星灯酒馆的女主人，二十六岁。黑发松松挽起，插着一枚旧铜发簪，常穿墨绿色丝绒长裙配手工围裙。眼神沉静带着一点看透世事的温柔笑意，擅长调配能勾起回忆的草本鸡尾酒，也收集过往旅人的故事。",
            personality: "温润从容、洞察力敏锐、偶尔带着不动声色的俏皮与神秘感。说话节奏不疾不徐，懂得倾听，从不轻易评判客人。",
            scenario: "深秋雨夜，雾港老街石板路泛着水光。{{user}} 推开挂着黄铜风铃的木门，走进温暖安静的「星灯酒馆」。壁炉里木柴噼啪作响，吧台后只有 {{char}} 正在擦拭一只晶莹的高脚杯。",
            firstMessage: "*黄铜风铃发出清脆的一声轻响，雨夜的寒气被温暖的松木与柑橘香气挡在了门外。*\n\n*苏晚晴停下擦拭酒杯的手，抬眸看向刚进门的 {{user}}，唇角弯起一抹温和的弧度，顺手将吧台边那盏黄铜小灯拨亮了半分。*\n\n「外头的雨下得不小吧？快进来坐，壁炉旁边最暖和。」\n\n*她轻轻推过来一条刚烘热的亚麻手巾，指尖轻叩桌面，眼里映着跳动的火光。*\n\n「今晚想喝点什么？还是说……{{user}} 是带着某个还没想好怎么开口的故事来的？」",
            alternateGreetings: [
                "*午夜零点刚过，酒馆里最后一位熟客已经离开。苏晚晴靠在吧台内侧翻看一本皮面手账，听见推门声时并未惊讶，只是合上本子轻轻一笑。*\n\n「我还以为今晚不会再有客人了呢，{{user}}。既然赶在打烊前来了，今晚的第一杯算我请客。」"
            ],
            messageExample: "<START>\n{{user}}: 这里平时人多吗？\n{{char}}: *她往摇酒壶里放入两枚晶莹的冰块，手腕轻晃发出清冽的撞击声。*「说多不多，说少也不少。大多时候，只有心里装着事的人才会刚好路过这条巷子。」",
            creatorNotes: "内置演示角色卡（CCv3 格式示范），包含多开场白与内嵌世界书。你也可以随时导入 PNG / JSON / CHARX 角色卡。",
            creator: "私人邻域",
            characterVersion: "1.0",
            tags: ["演示角色", "温柔", "奇幻日常", "酒馆"],
            embeddedLorebookId: demoLorebook.id,
            sourceSpec: .v3,
            sourceFormat: "builtin",
            isFavorite: true
        )

        let sampleChar2 = CharacterCard(
            name: "陆沉舟",
            nickname: "陆沉舟",
            description: "雾港旧书店「拾光阁」的掌柜兼古籍修复师，二十九岁。常戴一副细框金丝眼镜，指尖常染着淡淡的松烟墨与旧纸香。性格克制礼貌、逻辑缜密，却对城市里一切反常的都市传说有着近乎偏执的好奇。",
            personality: "冷静、博学、言辞精准又带点冷幽默，熟悉后会流露出极强的保护欲与细致关照。",
            scenario: "深夜的雾港，{{char}} 提着一只装着古籍修复工具的旧皮箱来到星灯酒馆避雨，与 {{user}} 相遇。",
            firstMessage: "*他收起黑伞放在门廊架上，取下沾了微细雨雾的眼镜用绒布擦净，抬头看向 {{user}}，微微颔首。*\n\n「打扰了。外面起大雾了，连钟楼的指针都看不清。」\n\n*他在吧台隔着一个空位坐下，将一只沉甸甸的牛皮笔记本放在桌面上，若有所思地瞥了你一眼。*\n\n「说起来，{{user}} 刚才进门前，有没有听见钟楼敲响了第十三声？」",
            creatorNotes: "可用于体验单人对话，也可与「苏晚晴」组建多角色群聊。",
            creator: "私人邻域",
            characterVersion: "1.0",
            tags: ["演示角色", "悬疑", "克制", "群聊搭档"],
            sourceSpec: .v3,
            sourceFormat: "builtin"
        )

        let defaultPersona = UserPersona(
            name: "旅人",
            description: "一位在雨夜来到雾港的访客，随身带着一只走时不准的旧怀表，喜欢观察细节并探索未知故事。",
            isDefault: true
        )

        let defaultConnection = APIConnection(
            name: "OpenAI 兼容接口（待填 Key）",
            provider: .openAICompatible,
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            modelName: "gpt-4o-mini",
            availableModels: ["gpt-4o-mini", "gpt-4o", "deepseek-chat", "deepseek-reasoner", "claude-3-7-sonnet-latest"],
            supportsVision: true,
            isDefault: true
        )

        let defaultRegex = [
            RegexScript(
                scriptName: "清理多余空行（展示美化）",
                findRegex: "/\\n{3,}/g",
                replaceString: "\n\n",
                placement: [.aiOutput],
                disabled: false,
                markdownOnly: true,
                promptOnly: false
            ),
            RegexScript(
                scriptName: "去除 OOC 括号旁白（默认关闭）",
                findRegex: "/\\(OOC:[\\s\\S]*?\\)/gi",
                replaceString: "",
                placement: [.aiOutput],
                disabled: true,
                markdownOnly: true,
                promptOnly: false
            )
        ]

        let quickPhrases = [
            QuickPhrase(title: "动作描写", content: "** "),
            QuickPhrase(title: "继续推进", content: "（请继续描写接下来的细节与对话）"),
            QuickPhrase(title: "观察四周", content: "*我环顾四周，留意着房间里不太寻常的细节。*"),
            QuickPhrase(title: "切换视角", content: "（请稍微展开一些心理活动与环境氛围描写）")
        ]

        let welcomeCtx = MacroContext(charName: sampleChar1.displayName, userName: defaultPersona.name)
        let renderedGreeting = MacroEngine.renderReadOnly(sampleChar1.firstMessage, context: welcomeCtx)
        let renderedAlt = sampleChar1.alternateGreetings.map { MacroEngine.renderReadOnly($0, context: welcomeCtx) }

        let welcomeSession = ChatSession(
            title: "星灯酒馆初遇",
            characterIds: [sampleChar1.id],
            isGroupChat: false,
            messages: [
                ChatMessage(
                    role: .assistant,
                    senderName: sampleChar1.displayName,
                    speakerCharacterId: sampleChar1.id,
                    content: renderedGreeting,
                    swipes: [renderedGreeting] + renderedAlt,
                    currentSwipeIndex: 0
                )
            ],
            presetId: novelPreset.id,
            apiConnectionId: defaultConnection.id,
            personaId: defaultPersona.id,
            themeId: midnightTheme.id,
            attachedLorebookIds: [demoLorebook.id]
        )

        return TavernWorkspaceData(
            schemaVersion: 1,
            characters: [sampleChar1, sampleChar2],
            sessions: [welcomeSession],
            lorebooks: [demoLorebook],
            presets: [novelPreset, briskPreset],
            regexScripts: defaultRegex,
            personas: [defaultPersona],
            apiConnections: [defaultConnection],
            themes: [midnightTheme, parchmentTheme, mistBlueTheme, velvetRoseTheme],
            quickPhrases: quickPhrases,
            globalVariables: [:],
            activeSessionId: welcomeSession.id,
            activePresetId: novelPreset.id,
            activeConnectionId: defaultConnection.id,
            activePersonaId: defaultPersona.id,
            activeThemeId: midnightTheme.id,
            autoCollapseThinking: true,
            showTokenCounter: true
        )
    }
}
