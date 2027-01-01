import XCTest
import UIKit
import AVFoundation
@testable import PrivateDomain

final class MediaServiceTests: XCTestCase {
    func testEmptyLegacyWorkspaceAndUnknownServicesKeepExistingData() throws {
        let legacy = Data(#"{"characters":[{"name":"旅人"}],"apiConnections":[{"name":"旧聊天"}]}"#.utf8)
        let workspace = try JSONDecoder().decode(TavernWorkspaceData.self, from: legacy)
        XCTAssertTrue(workspace.mediaServices.endpoints.isEmpty)
        XCTAssertEqual(workspace.apiConnections.first?.name, "旧聊天")
        let partial = Data(#"{"endpoints":[{"kind":"speech","name":"a"},{"kind":"future","name":"b"}]}"#.utf8)
        let restored = try JSONDecoder().decode(MediaServices.self, from: partial)
        XCTAssertEqual(restored.items(.speech).first?.name, "a")
        XCTAssertEqual(restored.endpoints.count, 1)
    }

    func testDefaultAndPerCharacterVoicesAreIndependentFromChatAndImage() throws {
        var workspace = TavernWorkspaceData()
        let chat = UUID()
        workspace.activeConnectionId = chat
        let a = UUID(), b = UUID()
        var one = MediaTemplate.compatible.make(.speech)
        let two = MediaTemplate.local.make(.speech)
        let art = MediaTemplate.local.make(.image)
        one.setVoice("river", for: a)
        one.setVoice("dusk", for: b)
        workspace.mediaServices.save(one)
        workspace.mediaServices.save(two, asDefault: true)
        workspace.mediaServices.save(art)
        let saved = try JSONEncoder().encode(workspace)
        var copy = try JSONDecoder().decode(TavernWorkspaceData.self, from: saved)
        XCTAssertEqual(copy.mediaServices.selected(.speech), two)
        XCTAssertEqual(copy.mediaServices.selected(.speech, preferred: one.id)?.voice(for: b), "dusk")
        XCTAssertEqual(copy.mediaServices.selected(.speech, preferred: art.id), two)
        copy.mediaServices.delete(two)
        XCTAssertEqual(copy.mediaServices.selected(.speech)?.voice(for: a), "river")
        one.setVoice("", for: a)
        copy.mediaServices.save(one)
        XCTAssertEqual(copy.mediaServices.selected(.speech)?.voice(for: a), "alloy")
        XCTAssertEqual(copy.mediaServices.selected(.image), art)
        XCTAssertEqual(copy.activeConnectionId, chat)
    }

    func testAllTemplatesBuildWithoutInventingAnEndpointSuffix() throws {
        for kind in MediaKind.allCases {
            for template in MediaTemplate.allCases {
                var service = template.make(kind)
                if template == .custom { service.url = "https://example.org/custom/path?rev=2" }
                let request = try MediaClient.request(service, input: "海面")
                XCTAssertEqual(request.url?.absoluteString, service.url)
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                let body = try XCTUnwrap(request.httpBody)
                XCTAssertTrue(String(decoding: body, as: UTF8.self).contains("海面"))
                XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("{{"))
            }
        }
    }

    func testCustomJSONEscapesTextOnceAndHeaderKeyStaysOutOfBody() throws {
        var endpoint = MediaTemplate.custom.make(.speech)
        endpoint.url = "https://example.org/voices/{{voice}}/read"
        endpoint.voice = "A/B"
        endpoint.key = "fixture-token"
        endpoint.headers = #"{"X-API-Key":"{{key}}","Client":"iOS"}"#
        endpoint.parameters = #"{"input":[{"line":"{{text}}","voice":"{{voice}}","rate":1.25,"flag":false}]}"#
        let line = "他说 \"好\"。\n换行\\路径 {{voice}} {{key}}"
        let request = try MediaClient.request(endpoint, input: line)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), endpoint.key)
        XCTAssertEqual(request.url?.absoluteString, "https://example.org/voices/A%2FB/read")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: [[String: Any]]])
        let value = try XCTUnwrap(json["input"]?.first)
        XCTAssertEqual(value["line"] as? String, line)
        XCTAssertEqual(value["rate"] as? Double, 1.25)
        XCTAssertEqual(value["flag"] as? Bool, false)
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains(endpoint.key))
    }

    func testGETAndFormEncodeReservedCharactersAndKeepQuery() throws {
        var service = MediaTemplate.custom.make(.image)
        service.url = "http://127.0.0.1:9000/render?v=1"
        let line = "蓝+绿 & a=b ? #"
        service.method = .get
        let get = try MediaClient.request(service, input: line)
        XCTAssertNil(get.httpBody)
        let url = try XCTUnwrap(get.url)
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(query.first?.value, "1")
        XCTAssertEqual(query.last?.value, line)
        service.method = .form
        let post = try MediaClient.request(service, input: line)
        XCTAssertEqual(post.httpMethod, "POST")
        XCTAssertEqual(post.url?.absoluteString, service.url)
        XCTAssertTrue(String(decoding: try XCTUnwrap(post.httpBody), as: UTF8.self).contains("%2B"))
        XCTAssertEqual(post.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
    }

    func testInvalidSetupIsRejectedBeforeSending() {
        var endpoint = MediaTemplate.custom.make(.speech)
        for url in ["", "file:///tmp/audio", "https://a:b@example.org", "https://example.org#fragment"] {
            endpoint.url = url
            XCTAssertThrowsError(try MediaClient.request(endpoint, input: "你好"))
        }
        endpoint.url = "https://example.org/speak"
        XCTAssertThrowsError(try MediaClient.request(endpoint, input: "   "))
        endpoint.headers = #"{"X-Voice":"a\nb"}"#
        XCTAssertThrowsError(try MediaClient.request(endpoint, input: "你好"))
        endpoint.headers = "{}"
        endpoint.parameters = "broken"
        XCTAssertThrowsError(try MediaClient.request(endpoint, input: "你好"))
        endpoint.parameters = "{}"
        XCTAssertThrowsError(try MediaClient.request(endpoint, input: "你好"))
    }

    func testBinaryBase64DataURLAndNestedFiles() throws {
        let bytes = Data([1, 2, 3])
        var endpoint = MediaTemplate.compatible.make(.image)
        XCTAssertEqual(try MediaClient.unpack(bytes, endpoint: endpoint), .bytes(bytes))
        for json in [#"{"data":[{"b64_json":"AQID"}]}"#, #"{"images":["data:image/png;base64,AQID"]}"#] {
            XCTAssertEqual(try MediaClient.unpack(Data(json.utf8), endpoint: endpoint), .bytes(bytes))
        }
        endpoint = MediaTemplate.siliconFlow.make(.image)
        let link = try XCTUnwrap(URL(string: "https://example.org/out?id=3"))
        let json = Data(#"{"images":[{"url":"https://example.org/out?id=3"}]}"#.utf8)
        XCTAssertEqual(try MediaClient.unpack(json, endpoint: endpoint), .link(link))
        endpoint = MediaTemplate.custom.make(.speech)
        endpoint.responsePath = "$.items[0].content.voice"
        let audio = Data(#"{"items":[{"content":{"voice":"data:audio/wav;base64,AQID"}}]}"#.utf8)
        XCTAssertEqual(try MediaClient.unpack(audio, endpoint: endpoint), .bytes(bytes))
        XCTAssertThrowsError(try MediaClient.unpack(Data(), endpoint: endpoint))
        XCTAssertThrowsError(try MediaClient.unpack(json, endpoint: endpoint))
        XCTAssertThrowsError(try MediaClient.imageData(bytes))
    }

    func testAsyncServicePollsWithoutRepeatingGeneration() async throws {
        var endpoint = MediaTemplate.custom.make(.image)
        endpoint.url = "https://example.org/jobs"
        endpoint.key = "demo"
        endpoint.taskIDPath = "task.id"
        endpoint.pollURL = "https://example.org/jobs/{{id}}"
        endpoint.responsePath = "output[0]"
        var requests: [URLRequest] = []
        let responses = [#"{"task":{"id":23}}"#, #"{"status":"processing"}"#,
                         #"{"status":"succeeded","output":["AQID"]}"#]
        let output = try await MediaClient.result(endpoint, input: "夜色", fetch: { request in
            requests.append(request)
            return Data(responses[requests.count - 1].utf8)
        }, wait: {})
        XCTAssertEqual(output, .bytes(Data([1, 2, 3])))
        XCTAssertEqual(requests.compactMap(\.httpMethod), ["POST", "GET", "GET"])
        XCTAssertEqual(requests.last?.url?.path, "/jobs/23")
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer demo")
        XCTAssertNil(requests.last?.httpBody)
        XCTAssertThrowsError(try MediaClient.pollResult(Data(#"{"status":"failed"}"#.utf8), endpoint: endpoint))
        endpoint.pollURL = "https://other.example.org/jobs/{{id}}"
        XCTAssertThrowsError(try MediaClient.request(endpoint, input: "夜色"))
    }

    func testCanceledPollDoesNotResubmitOrFetchAgain() async throws {
        var endpoint = MediaTemplate.custom.make(.image)
        endpoint.url = "https://example.org/jobs"
        endpoint.pollURL = "https://example.org/jobs/{{id}}"
        var calls = 0
        do {
            _ = try await MediaClient.result(endpoint, input: "月夜", fetch: { _ in
                calls += 1
                return Data(#"{"id":"abc"}"#.utf8)
            }, wait: { throw CancellationError() })
            XCTFail("Expected cancellation")
        } catch is CancellationError { XCTAssertEqual(calls, 1) }
    }

    func testSpeechDownloadDoesNotForwardKeysAndDecodesAsWAV() async throws {
        // A tenth of a second of 8 kHz mono PCM silence.
        var wav = Data("RIFF".utf8)
        wav.append(contentsOf: [0x64, 0x06, 0, 0])
        wav.append(Data("WAVEfmt ".utf8))
        wav.append(contentsOf: [16, 0, 0, 0, 1, 0, 1, 0, 0x40, 0x1f, 0, 0, 0x80, 0x3e, 0, 0, 2, 0, 16, 0])
        wav.append(Data("data".utf8))
        wav.append(contentsOf: [0x40, 0x06, 0, 0])
        wav.append(Data(repeating: 0, count: 1600))
        var service = MediaTemplate.siliconFlow.make(.speech)
        service.key = "private-fixture"
        service.headers = #"{"X-API-Key":"{{key}}","Authorization":"Bearer {{key}}"}"#
        var calls = 0
        let data = try await MediaClient.generate(service, input: "海边") { request in
            calls += 1
            if calls == 1 {
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "private-fixture")
                return Data(#"{"audio_url":"https://cdn.example.org/clip.wav"}"#.utf8)
            }
            XCTAssertEqual(request.url?.host, "cdn.example.org")
            XCTAssertNil(request.value(forHTTPHeaderField: "X-API-Key"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.httpBody)
            return wav
        }
        XCTAssertEqual(calls, 2)
        let player = try AVAudioPlayer(data: data)
        XCTAssertEqual(player.duration, 0.1, accuracy: 0.01)
    }

    func testCloudImageServiceToPreviewAndNoInsecureDownload() async throws {
        let service = MediaTemplate.siliconFlow.make(.image)
        let sample = try XCTUnwrap(UIImage(named: "MistHarbor")?.jpegData(compressionQuality: 0.75))
        let result = try await MediaClient.generate(service, input: "港口") { request in
            if request.url?.host == "cdn.example.org" { return sample }
            return Data(#"{"images":[{"url":"https://cdn.example.org/scene.jpg"}]}"#.utf8)
        }
        XCTAssertNotNil(UIImage(data: result))
        var count = 0
        do {
            _ = try await MediaClient.generate(service, input: "港口") { _ in
                count += 1
                return Data(#"{"images":[{"url":"http://cdn.example.org/scene.jpg"}]}"#.utf8)
            }
            XCTFail("Expected insecure URL rejection")
        } catch is MediaFailure { XCTAssertEqual(count, 1) }
    }

    func testSceneUsesVisualFactsAndSpeechExcludesHiddenContent() {
        var msg = ChatMessage(role: .assistant, senderName: "星澜", content: "正文", reasoning: "内部推理",
                              renderedHTML: "<svg>原始地图</svg>", stateDigest: "屋檐下有一盏灯")
        let draft = MediaDraft.scene(msg, displayed: "正文")
        XCTAssertTrue(draft.text.contains("屋檐下有一盏灯"))
        XCTAssertFalse(draft.text.contains("正文"))
        XCTAssertFalse(draft.text.contains("内部推理"))
        msg.stateDigest = ""
        let content = "<think>秘密</think><div>雨停了</div><script>hidden()</script><svg>路径</svg>"
        XCTAssertEqual(MediaDraft.visibleText(content), "雨停了")
        XCTAssertTrue(MediaDraft.scene(msg, displayed: content).text.contains("雨停了"))
    }

    func testReaderArtFollowsCandidateButNeverBecomesPromptImage() throws {
        let card = CharacterCard(name: "旅人")
        var message = ChatMessage(role: .assistant, senderName: card.name, speakerCharacterId: card.id,
                                  content: "海风吹过。", visibleTo: [card.id.uuidString])
        message.sceneArt["0"] = ["original.jpg"]
        let target = SceneTarget(message)
        message.appendSwipe("雨落在窗台。")
        XCTAssertTrue(message.sceneFiles.isEmpty)
        XCTAssertFalse(target.matches(message))
        message.sceneArt["1"] = ["alternate.jpg"]
        message.currentSwipeIndex = 0
        XCTAssertEqual(message.sceneFiles, ["original.jpg"])
        for group in [true, false] {
            let room = ChatSession(title: "码头", characterIds: [card.id], isGroupChat: group, messages: [message])
            let projection = ContextProjector.project(session: room, targetCharacter: card, groupCharacters: [card],
                persona: UserPersona(name: "我"), preset: ChatPreset(name: "常规"), lorebooks: [],
                regexScripts: [], globalVariables: [:])
            XCTAssertTrue(projection.messages.allSatisfy { $0.imageFileNames.isEmpty && !$0.content.contains("original.jpg") })
        }
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(restored.sceneArt, message.sceneArt)
    }

    @MainActor func testSceneAndGallerySurviveRedactedBackupAndRestore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = StorageService(customRoot: root)
        let store = TavernStore(storage: storage)
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 25_000_000) }
        let card = CharacterCard(name: "星澜")
        let msg = ChatMessage(role: .assistant, senderName: card.name, content: "海面升起薄雾。")
        let session = ChatSession(title: "灯塔", characterIds: [card.id], messages: [msg])
        store.workspace = TavernWorkspaceData(characters: [card], sessions: [session])
        var service = MediaTemplate.siliconFlow.make(.image)
        service.key = "fixture-only-key"
        service.headers = #"{"X-API-Key":"fixture-header"}"#
        store.workspace.mediaServices.save(service)
        let image = try XCTUnwrap(UIImage(named: "MistHarbor")?.pngData())
        let data = try MediaClient.imageData(image)
        XCTAssertNotNil(UIImage(data: data))
        let target = SceneTarget(msg)
        try store.addScene(data, sessionID: session.id, target: target)
        try await store.saveIllustration(data, for: card.id, prompt: "薄雾")
        do {
            try await store.saveIllustration(data, for: UUID())
            XCTFail("A missing character must be rejected")
        } catch { XCTAssertTrue(error is MediaFailure) }
        XCTAssertTrue(store.workspace.characters[0].assets.isEmpty)
        XCTAssertEqual(store.workspace.gallery.items.first?.note, "薄雾")
        XCTAssertEqual(store.workspace.gallery.items.first?.useAsSceneArt, true)
        XCTAssertEqual(store.workspace.gallery.items.first?.useAsWallpaper, false)
        let workspace = store.workspace
        let files = storage.collectReferencedMedia(in: workspace)
        XCTAssertEqual(files.count, 2)
        XCTAssertTrue(workspace.sessions[0].messages[0].imageFileNames.isEmpty)
        let redacted = try storage.exportBackupData(workspace: workspace, includeAPIKeys: false, includeGalleryInBackup: true)
        let text = String(decoding: redacted, as: UTF8.self)
        XCTAssertFalse(text.contains(service.key))
        XCTAssertFalse(text.contains("fixture-header"))
        guard case .backup(let bundle) = try TavernFormatParser.parseFile(data: redacted, fileName: "backup.json") else {
            return XCTFail("Expected a backup")
        }
        XCTAssertTrue(bundle.workspace.mediaServices.endpoints.isEmpty)
        XCTAssertEqual(Set(bundle.embeddedMediaBase64.keys), files)
        let copy = StorageService(customRoot: root.appendingPathComponent("restore"))
        copy.restoreMedia(from: bundle)
        for file in files { XCTAssertEqual(copy.loadMediaData(fileName: file), data) }
        let full = try storage.exportBackupData(workspace: workspace, includeAPIKeys: true)
        guard case .backup(let protected) = try TavernFormatParser.parseFile(data: full, fileName: "full.json") else {
            return XCTFail("Expected a full backup")
        }
        XCTAssertEqual(protected.workspace.mediaServices.selected(.image), service)
        store.removeScene(try XCTUnwrap(workspace.sessions[0].messages[0].sceneFiles.first), sessionID: session.id, target: target)
        XCTAssertEqual(storage.collectReferencedMedia(in: store.workspace).count, 1)
        store.workspace.sessions[0].messages[0].content = "另一条剧情"
        XCTAssertThrowsError(try store.addScene(data, sessionID: session.id, target: target))
    }
}
