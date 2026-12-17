import XCTest
import ImageIO
import UniformTypeIdentifiers
import SwiftUI
@testable import PrivateDomain

final class ThinkingEffectTests: XCTestCase {
    func testStyleSelection() {
        XCTAssertEqual(ThinkingStyle.allCases.count, 21)
        XCTAssertEqual(Set(ThinkingStyle.allCases.map(\.key)).count, 21)
        for style in ThinkingStyle.allCases {
            XCTAssertEqual(ThinkingStyle.resolve(style.key, fallback: .bars), style)
            XCTAssertEqual(ThinkingStyle.resolve("random", fallback: style), style)
        }
    }

    @MainActor func testDrawingCatalogAndLicense() {
        XCTAssertNotNil(Bundle.main.url(forResource: "ThinkingAnimations-MIT", withExtension: "txt"))
        for style in ThinkingStyle.allCases {
            let glyph = ThinkingGlyph(style: style, tint: .blue, size: 19, speed: 1, still: true)
            let image = ImageRenderer(content: glyph).uiImage
            XCTAssertEqual(image?.size, CGSize(width: 19, height: 19), style.title)
        }
    }

    @MainActor func testRenderCatalogPreview() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("PrivateDomain-ThinkingCatalog.gif")
        let gif = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, UTType.gif.identifier as CFString, 48, nil))
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in 0..<48 {
            try autoreleasepool {
                let chart = VStack(spacing: 12) {
                    ForEach(0..<7, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(0..<3, id: \.self) { column in
                                let style = ThinkingStyle.allCases[row * 3 + column]
                                VStack(spacing: 5) {
                                    ThinkingGlyph(style: style, tint: Color(hex: "#81E4CB"), size: 34,
                                                  speed: 1, still: true, sampleTime: 3 + Double(frame) * 0.08)
                                    Text(style.chineseName).font(.system(size: 12)).foregroundColor(.white)
                                }.frame(width: 102)
                            }
                        }
                    }
                }.padding(16).background(Color(hex: "#131B24"))
                let renderer = ImageRenderer(content: chart)
                renderer.scale = 2
                let image = try XCTUnwrap(renderer.cgImage)
                CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]] as CFDictionary)
            }
        }
        XCTAssertTrue(CGImageDestinationFinalize(gif))
    }
}
