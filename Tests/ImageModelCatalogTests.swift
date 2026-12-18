import XCTest
@testable import PrivateDomain

final class ImageModelCatalogTests: XCTestCase {
    private func body(_ endpoint: MediaEndpoint) throws -> [String: Any] {
        let request = try MediaClient.request(endpoint, input: "码头")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    func testDiscoveryUsesSavedCredentialsWithoutSendingPrompt() async throws {
        var endpoint = MediaTemplate.custom.make(.image)
        endpoint.url = "https://example.org/proxy/api/v1/images/generations/?version=old"
        endpoint.key = "fixture"
        endpoint.parameters = "unfinished"
        let options = try await MediaClient.fetchImageModels(endpoint) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://example.org/proxy/api/v1/models")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            return Data(#"{"data":[{"id":"chat"},{"id":"sketch","architecture":{"output_modalities":["image"]}},{"id":"sketch"},{"id":"studio-image"}]}"#.utf8)
        }
        XCTAssertEqual(Set(options.map(\.id)), ["chat", "sketch", "studio-image"])
        XCTAssertEqual(Set(options.filter(\.likelyImage).map(\.id)), ["sketch", "studio-image"])
    }

    func testModelAddressesKeepProxyPrefixAndRejectDifferentOrigins() throws {
        var endpoint = MediaTemplate.custom.make(.image)
        for (address, expected) in [("", "/v1/models"), ("/v1", "/v1/models"), ("/api/v1/custom", "/api/v1/models"),
                                    ("/proxy/images/generations", "/proxy/models"), ("/models", "/models")] {
            endpoint.url = "https://example.org" + address
            XCTAssertEqual(try MediaClient.imageModelsRequest(endpoint).url?.path, expected)
        }
        endpoint.url = "https://example.org/render"
        endpoint.modelListURL = "https://example.org/catalog?kind=image"
        endpoint.headers = #"{"X-Api-Key":"{{key}}"}"#
        endpoint.key = "fixture"
        let custom = try MediaClient.imageModelsRequest(endpoint)
        XCTAssertEqual(custom.url?.absoluteString, endpoint.modelListURL)
        XCTAssertEqual(custom.value(forHTTPHeaderField: "X-Api-Key"), "fixture")
        for blocked in ["https://other.example.org/models", "http://example.org/models",
                        "https://example.org:8123/models", "file:///private", "https://user@example.org/models"] {
            endpoint.modelListURL = blocked
            XCTAssertThrowsError(try MediaClient.imageModelsRequest(endpoint))
        }
    }

    func testWebUIListsCheckpointsAndUsesOnlyRequestLevelOverrides() throws {
        var endpoint = MediaTemplate.local.make(.image)
        endpoint.url = "http://192.168.1.10:7860/proxy/sdapi/v1/txt2img"
        let request = try MediaClient.imageModelsRequest(endpoint)
        XCTAssertEqual(request.url?.absoluteString, "http://192.168.1.10:7860/proxy/sdapi/v1/sd-models")
        let raw = Data(#"[{"title":"studio.safetensors [123]","model_name":"studio"}]"#.utf8)
        let list = try ImageModelOption.parse(raw, webUI: true)
        let checkpoint = try XCTUnwrap(list.first)
        XCTAssertTrue(checkpoint.likelyImage)
        XCTAssertEqual(checkpoint.id, "studio.safetensors [123]")
        endpoint.parameters = #"{"prompt":"{{prompt}}","override_settings":{"CLIP_stop_at_last_layers":2}}"#
        XCTAssertNil(try body(endpoint)["model"])
        endpoint.chooseImageModel(checkpoint.id)
        let fields = try body(endpoint)
        XCTAssertNil(fields["model"])
        XCTAssertEqual(fields["override_settings_restore_afterwards"] as? Bool, true)
        let overrides = try XCTUnwrap(fields["override_settings"] as? [String: Any])
        XCTAssertEqual(overrides["sd_model_checkpoint"] as? String, checkpoint.id)
        XCTAssertEqual(overrides["CLIP_stop_at_last_layers"] as? Int, 2)
    }

    func testOldCustomEndpointStaysUnchangedUntilUserSelectsModel() throws {
        let old = Data(#"{"kind":"image","name":"自定义","url":"https://example.org/draw","parameters":"{\"prompt\":\"{{prompt}}\"}","model":"old-unused"}"#.utf8)
        var endpoint = try JSONDecoder().decode(MediaEndpoint.self, from: old)
        XCTAssertTrue(endpoint.activeModel.isEmpty)
        XCTAssertNil(try body(endpoint)["model"])
        endpoint.chooseImageModel(" new-image ")
        XCTAssertEqual(try body(endpoint)["model"] as? String, "new-image")
        endpoint.imageModels = try ImageModelOption.parse(Data(#"{"models":["new-image","alt"]}"#.utf8), webUI: false)
        var restored = try JSONDecoder().decode(MediaEndpoint.self, from: JSONEncoder().encode(endpoint))
        XCTAssertEqual(restored.activeModel, "new-image")
        XCTAssertEqual(restored.imageModels, endpoint.imageModels)
        restored.chooseImageModel("")
        XCTAssertNil(try body(restored)["model"])
    }

    func testNestedAndPathTemplatesDoNotGetAnExtraModelField() throws {
        var endpoint = MediaTemplate.custom.make(.image)
        endpoint.url = "https://example.org/v1/render"
        endpoint.parameters = #"{"input":{"prompt":"{{prompt}}","checkpoint":"{{model}}"}}"#
        endpoint.chooseImageModel("alpha/beta")
        let fields = try body(endpoint)
        XCTAssertNil(fields["model"])
        XCTAssertEqual((fields["input"] as? [String: String])?["checkpoint"], "alpha/beta")
        endpoint.url = "https://example.org/v1/models/{{model}}/render"
        endpoint.parameters = #"{"prompt":"{{prompt}}"}"#
        let request = try MediaClient.request(endpoint, input: "海浪")
        XCTAssertEqual(request.url?.absoluteString, "https://example.org/v1/models/alpha%2Fbeta/render")
        XCTAssertNil(try body(endpoint)["model"])
        XCTAssertEqual(try MediaClient.imageModelsRequest(endpoint).url?.path, "/v1/models")
    }

    func testModelListFailuresKeepUnknownIDsAvailableForManualSelection() throws {
        let unknown = Data(#"{"data":{"items":[{"name":"my-custom-model"}," my-custom-model ",{"id":"  "}]}}"#.utf8)
        XCTAssertEqual(try ImageModelOption.parse(unknown, webUI: false).map(\.id), ["my-custom-model"])
        for value in ["{}", "[]", "<html>", #"{"error":"unavailable"}"#] {
            XCTAssertThrowsError(try ImageModelOption.parse(Data(value.utf8), webUI: false))
        }
        var endpoint = MediaTemplate.siliconFlow.make(.image)
        endpoint.chooseImageModel("my-custom-model")
        XCTAssertEqual(try body(endpoint)["model"] as? String, "my-custom-model")
        XCTAssertEqual(try body(endpoint)["image_size"] as? String, endpoint.size)
        var speech = MediaTemplate.compatible.make(.speech)
        let original = speech.model
        speech.chooseImageModel("ignored")
        XCTAssertEqual(speech.model, original)
        XCTAssertThrowsError(try MediaClient.imageModelsRequest(speech))
    }
}
