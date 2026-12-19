import XCTest
import UIKit
@testable import PrivateDomain

final class GeminiImageTests: XCTestCase {
    private func example() -> MediaEndpoint {
        var endpoint = MediaTemplate.custom.make(.image)
        endpoint.url = "https://example.org/v1/images/generations"
        endpoint.key = "test-only"
        endpoint.chooseImageModel("gemini-3.1-flash-image-preview")
        endpoint.useGeminiImage = true
        return endpoint
    }

    func testNativeRequestUsesSameOriginAndSkipsLegacyBodyAndPolling() async throws {
        var endpoint = example()
        endpoint.responsePath = "result.link"
        endpoint.pollURL = "https://example.org/jobs/{{id}}"
        endpoint.parameters = #"{"prompt":"{{prompt}}","stream":true}"#
        let prompt = "请画一座「灯塔」\n海面 \"蓝色\" {{key}}"
        let jpeg = try XCTUnwrap(UIImage(named: "MistHarbor")?.jpegData(compressionQuality: 0.55))
        let encoded = jpeg.base64EncodedString()
        let payload = #"{"candidates":[{"content":{"parts":[{"text":"好的"},{"inlineData":{"mimeType":"image/jpeg","data":"\#(encoded)"}}]}}]}"#
        var calls = 0
        let image = try await MediaClient.generate(endpoint, input: prompt) { request in
            calls += 1
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://example.org/v1beta/models/gemini-3.1-flash-image-preview:generateContent")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-only")
            let data = try XCTUnwrap(request.httpBody)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let first = try XCTUnwrap((body["contents"] as? [[String: Any]])?.first)
            XCTAssertEqual(first["role"] as? String, "user")
            XCTAssertEqual((first["parts"] as? [[String: String]])?.first?["text"], prompt)
            XCTAssertEqual((body["generationConfig"] as? [String: [String]])?["responseModalities"], ["TEXT", "IMAGE"])
            for key in ["stream", "model", "prompt", "size"] { XCTAssertNil(body[key]) }
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("test-only"))
            return Data(payload.utf8)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertNotNil(UIImage(data: image))
        XCTAssertEqual(try MediaClient.imageModelsRequest(endpoint).url?.path, "/v1/models")
    }

    func testProtocolIsOptInAndReversibleAfterSaving() throws {
        var service = example()
        service.useGeminiImage = false
        let before = try MediaClient.request(service, input: "夜色")
        service.useGeminiImage = true
        var restored = try JSONDecoder().decode(MediaEndpoint.self, from: JSONEncoder().encode(service))
        XCTAssertEqual(service, restored)
        XCTAssertTrue(restored.isGeminiImage)
        restored.useGeminiImage = false
        let after = try MediaClient.request(restored, input: "夜色")
        XCTAssertEqual(before.url, after.url)
        XCTAssertEqual(after.url?.path, "/v1/images/generations")
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(after.httpBody)) as? [String: String]
        XCTAssertEqual(body, ["model": service.model, "prompt": "夜色"])
        let legacy = Data(#"{"kind":"image","name":"旧服务","model":"gemini-test","explicitImageModel":true}"#.utf8)
        XCTAssertFalse(try JSONDecoder().decode(MediaEndpoint.self, from: legacy).useGeminiImage)
    }

    func testModelAndAddressValidationKeepProxyAndBlockPathInjection() throws {
        var service = example()
        service.url = "https://example.org:9443/relay/v1/images/generations?rev=1"
        service.chooseImageModel("models/gemini-demo")
        XCTAssertEqual(service.geminiImageURL?.absoluteString, "https://example.org:9443/relay/v1beta/models/gemini-demo:generateContent?rev=1")
        service.url = "https://example.org"
        XCTAssertEqual(service.geminiImageURL?.path, "/v1beta/models/gemini-demo:generateContent")
        for model in ["", "gemini-a/b", "gemini-a?key=other", "gemini-../x", "other-image"] {
            service.chooseImageModel(model)
            XCTAssertThrowsError(try MediaClient.request(service, input: "夜色"))
        }
        service = example()
        service.url = "https://example.org/jobs"
        XCTAssertThrowsError(try MediaClient.request(service, input: "夜色"))
    }

    func testGeminiReadsInlineImageAfterTextSkippingThoughtsAndAudio() throws {
        let response = """
        {"candidates":[{"content":{"parts":[
          {"thought":true,"inlineData":{"data":"AAAA"}},
          {"inlineData":{"mimeType":"audio/wav","data":"AAAA"}},
          {"text":"海景"},
          {"inline_data":{"mime_type":"image/png","data":"AQID"}}
        ]}}]}
        """
        XCTAssertEqual(try MediaClient.unpack(Data(response.utf8), endpoint: example()), .bytes(Data([1, 2, 3])))
        for (response, clue) in [
            (#"{"promptFeedback":{"blockReason":"SAFETY"}}"#, "拦截"),
            (#"{"candidates":[{"finishReason":"IMAGE_SAFETY"}]}"#, "拦截"),
            (#"{"candidates":[{"content":{"parts":[{"text":"no image"}]}}]}"#, "没有图片"),
            (#"{"candidates":[{"content":{"parts":[{"inlineData":{"data":"***"}}]}}]}"#, "不完整")
        ] {
            XCTAssertThrowsError(try MediaClient.unpack(Data(response.utf8), endpoint: example())) { error in
                XCTAssertTrue(error.localizedDescription.contains(clue))
            }
        }
    }

    func testSubmission404NeverRetriesOnAnotherProtocol() async throws {
        for native in [false, true] {
            var service = example()
            service.useGeminiImage = native
            var calls = 0
            do {
                _ = try await MediaClient.generate(service, input: "风景") { _ in
                    calls += 1
                    throw MediaFailure("private-response", statusCode: 404)
                }
                XCTFail("Expected a submission error")
            } catch let error as MediaFailure {
                let message = error.localizedDescription
                XCTAssertTrue(message.contains("提交生图请求") && message.contains("404"))
                XCTAssertEqual(message.contains("开启"), !native)
                XCTAssertFalse(message.contains("private-response"))
            }
            XCTAssertEqual(calls, 1)
        }
    }

    func testDownloadAndPoll404AreNotReportedAsSubmissionErrors() async throws {
        for polling in [false, true] {
            var service = example()
            service.useGeminiImage = false
            if polling { service.pollURL = "https://example.org/jobs/{{id}}" }
            var calls = 0
            do {
                _ = try await MediaClient.generate(service, input: "风景") { request in
                    calls += 1
                    if calls == 1 {
                        return Data((polling ? #"{"id":"23"}"# : #"{"data":[{"url":"https://cdn.example.org/img"}]}"#).utf8)
                    }
                    XCTAssertEqual(request.httpMethod, "GET")
                    if !polling { XCTAssertNil(request.value(forHTTPHeaderField: "Authorization")) }
                    throw MediaFailure("missing", statusCode: 404)
                }
                XCTFail("Expected a second-stage error")
            } catch let error as MediaFailure {
                XCTAssertTrue(error.localizedDescription.contains(polling ? "查询生图任务" : "下载生成图片"))
                XCTAssertFalse(error.localizedDescription.contains("提交生图请求"))
            }
            XCTAssertEqual(calls, 2)
        }
    }
}
