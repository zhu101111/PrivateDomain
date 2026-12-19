import XCTest
import UIKit
@testable import PrivateDomain

final class ImageEndpointTests: XCTestCase {
    func testAddressEditPreservesProxyPrefixPortAndVersion() throws {
        var service = MediaTemplate.custom.make(.image)
        let origin = "https://example.org:8443"
        for (path, expected) in [
            ("", "/v1/images/generations"),
            ("/", "/v1/images/generations"),
            ("/dashboard/?tab=usage", "/v1/images/generations"),
            ("/models", "/v1/images/generations"),
            ("/v1/", "/v1/images/generations"),
            ("/proxy/v1/models/", "/proxy/v1/images/generations"),
            ("/a%20b/v1?version=2", "/a%20b/v1/images/generations?version=2")
        ] {
            service.url = origin + path
            XCTAssertEqual(service.suggestedImageURL?.absoluteString, origin + expected)
            let exact = try MediaClient.request(service, input: "街景")
            XCTAssertEqual(exact.url?.absoluteString, origin + path)
        }
    }

    func testCustomPathsAndOtherProtocolsStayUntouched() {
        var service = MediaTemplate.custom.make(.image)
        for path in ["/v1/images/generations", "/v1/render", "/models/{{model}}/render", "/v1/chat/completions",
                     "/sdapi/v1/txt2img", "/v1beta", "/v1?key={{key}}"] {
            service.url = "https://example.org" + path
            XCTAssertNil(service.suggestedImageURL)
        }
        service.url = "https://example.org"
        service.method = .get
        XCTAssertNil(service.suggestedImageURL)
        service.method = .post
        service.kind = .speech
        XCTAssertNil(service.suggestedImageURL)
    }

    func testHomepageReturnedAsHTTP200StopsBeforeImageDecode() async throws {
        var service = MediaTemplate.custom.make(.image)
        service.url = "https://example.org"
        service.key = "private-fixture"
        XCTAssertEqual(try MediaClient.imageModelsRequest(service).url?.path, "/v1/models")
        var calls = 0
        do {
            _ = try await MediaClient.generate(service, input: "街景") { _ in
                calls += 1
                return Data("\u{feff} \n<!doctype html>\n<html lang=\"zh-CN\"><body>private-fixture</body></html>".utf8)
            }
            XCTFail("Expected an address hint")
        } catch let error as MediaFailure {
            let message = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(message.contains("网页"))
            XCTAssertTrue(message.contains("/v1/images/generations"))
            XCTAssertFalse(message.contains(service.key))
        }
        XCTAssertEqual(calls, 1)
    }

    func testCompletedAddressGeneratesOnePreviewWithChosenModel() async throws {
        var service = MediaTemplate.custom.make(.image)
        service.url = "https://example.org/dashboard"
        service.key = "fixture"
        service.chooseImageModel("demo-image")
        service.url = try XCTUnwrap(service.suggestedImageURL).absoluteString
        XCTAssertNil(service.suggestedImageURL)
        let sample = try XCTUnwrap(UIImage(named: "MistHarbor")?.jpegData(compressionQuality: 0.6))
        let reply = try JSONSerialization.data(withJSONObject: ["data": [["b64_json": sample.base64EncodedString()]]])
        var calls = 0
        let jpeg = try await MediaClient.generate(service, input: "街景") { request in
            calls += 1
            XCTAssertEqual(request.url?.absoluteString, "https://example.org/v1/images/generations")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody))
            XCTAssertEqual(body as? [String: String], ["model": "demo-image", "prompt": "街景"])
            return reply
        }
        XCTAssertEqual(calls, 1)
        XCTAssertNotNil(UIImage(data: jpeg))
    }

    func testDownloadPageIdentifiesSecondStageAndOmitsCredentials() async throws {
        var service = MediaTemplate.compatible.make(.image)
        service.key = "private-fixture"
        var methods: [String] = []
        do {
            _ = try await MediaClient.generate(service, input: "海面") { request in
                methods.append(request.httpMethod ?? "")
                if methods.count == 1 {
                    return Data(#"{"data":[{"url":"https://cdn.example.org/preview?token=hidden"}]}"#.utf8)
                }
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                return Data("<HTML>Sign in</HTML>".utf8)
            }
            XCTFail("Expected a download hint")
        } catch let error as MediaFailure {
            let message = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(message.contains("图片下载链接"))
            XCTAssertFalse(message.contains("hidden"))
            XCTAssertFalse(message.contains("/v1/images/generations"))
        }
        XCTAssertEqual(methods, ["POST", "GET"])
    }

    func testImageResponseErrorsAreDistinctAndDoNotRevealResponseText() throws {
        var service = MediaTemplate.compatible.make(.image)
        for (body, hint) in [
            (#"{"error":{"message":"private-fixture"}}"#, "服务返回了错误"),
            (#"{"task_id":"private-fixture"}"#, "任务信息"),
            ("data: {\"text\":\"private-fixture\"}", "流式")
        ] {
            XCTAssertThrowsError(try MediaClient.unpack(Data(body.utf8), endpoint: service)) { error in
                XCTAssertTrue(error.localizedDescription.contains(hint))
                XCTAssertFalse(error.localizedDescription.contains("private-fixture"))
            }
        }
        service.responsePath = "images[0].url"
        let valid = Data(#"{"data":[{"b64_json":"AQID"}]}"#.utf8)
        XCTAssertThrowsError(try MediaClient.unpack(valid, endpoint: service)) { error in
            XCTAssertTrue(error.localizedDescription.contains("自动识别"))
        }
        service.responsePath = ""
        XCTAssertEqual(try MediaClient.unpack(valid, endpoint: service), .bytes(Data([1, 2, 3])))
    }
}
