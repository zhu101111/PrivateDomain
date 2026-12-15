import SwiftUI
import XCTest
@testable import PrivateDomain

final class PortraitTileTests: XCTestCase {
    @MainActor func testCoverDoesNotResizeGridCell() {
        for compact in [true, false] {
            for width: CGFloat in [98, 129, 188, 264] {
                for ratio: CGFloat in [0.35, 1, 1.8, 4] {
                    let tile = PortraitTile(compact: compact) {
                        Color.blue.aspectRatio(ratio, contentMode: .fill)
                    }
                    let host = UIHostingController(rootView: tile)
                    let size = host.sizeThatFits(in: CGSize(width: width, height: 600))
                    XCTAssertEqual(size.width, width, accuracy: 0.5)
                    XCTAssertEqual(size.height, compact ? 158 : 228, accuracy: 0.5)
                }
            }
        }
    }
}
