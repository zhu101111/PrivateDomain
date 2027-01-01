import UIKit
import XCTest
@testable import PrivateDomain

final class PhotoPagerTests: XCTestCase {
    @MainActor private func makePager() throws -> (PhotoPagingView, [String]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let storage = StorageService(customRoot: root)
        let colors: [UIColor] = [.red, .green, .blue, .orange, .purple, .yellow]
        let names = try colors.enumerated().map { i, color -> String in
            let size = i.isMultiple(of: 2) ? CGSize(width: 144, height: 80) : CGSize(width: 88, height: 160)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let data = UIGraphicsImageRenderer(size: size, format: format).pngData { renderer in
                color.setFill()
                renderer.fill(CGRect(origin: .zero, size: size))
            }
            return try XCTUnwrap(storage.saveMedia(data))
        }
        let pager = PhotoPagingView(storage: storage)
        pager.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
        pager.configure(files: names, index: 2, animating: false)
        pager.layoutIfNeeded()
        return (pager, names)
    }

    @MainActor private func ready(_ pager: PhotoPagingView) async throws {
        for _ in 0..<200 {
            if !pager.pages.isEmpty && pager.pages.values.allSatisfy({ $0.hasPreview }) { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(pager.pages.values.allSatisfy { $0.hasPreview })
        pager.layoutIfNeeded()
    }

    @MainActor private func scroll(_ pager: PhotoPagingView, _ position: CGFloat) {
        pager.setContentOffset(CGPoint(x: pager.bounds.width * position, y: 0), animated: false)
        pager.scrollViewDidScroll(pager)
        pager.layoutIfNeeded()
    }

    @MainActor func testAdjacentPagesStayVisibleThroughRepeatedSwipeAndReversal() async throws {
        let (pager, names) = try makePager()
        defer { pager.releasePages() }
        try await ready(pager)
        let first = try XCTUnwrap(pager.pages[2])
        let second = try XCTUnwrap(pager.pages[3])
        let a = try XCTUnwrap(first.picture.image)
        let b = try XCTUnwrap(second.picture.image)
        XCTAssertEqual(a.cgImage?.width, 144)
        XCTAssertEqual(b.cgImage?.width, 88)
        for _ in 0..<12 {
            for fraction: CGFloat in [2.1, 2.55, 2.3, 2.8, 3, 2.5, 2.1, 2] {
                scroll(pager, fraction)
                XCTAssertTrue(pager.pages[2] === first && pager.pages[3] === second)
                XCTAssertTrue(first.picture.image === a && second.picture.image === b)
                XCTAssertEqual(first.fileName, names[2])
                XCTAssertEqual(second.fileName, names[3])
                XCTAssertLessThanOrEqual(pager.pages.count, 3)
                if fraction == 3 || fraction == 2 {
                    pager.scrollViewDidEndDecelerating(pager)
                    XCTAssertEqual(pager.selection, Int(fraction))
                }
            }
        }
        XCTAssertTrue(first.picture.image === a && second.picture.image === b)
    }

    @MainActor func testFastJumpsDeletionAndLateLoadsCannotDisplayOldPage() async throws {
        let (pager, names) = try makePager()
        defer { pager.releasePages() }
        let discarded = try XCTUnwrap(pager.pages[1])
        for index in [5, 0, 3, 2, 4] {
            scroll(pager, CGFloat(index))
            pager.scrollViewDidEndDecelerating(pager)
            XCTAssertEqual(pager.selection, index)
            XCTAssertLessThanOrEqual(pager.pages.count, 3)
        }
        try await ready(pager)
        XCTAssertNil(discarded.picture.image)
        let following = try XCTUnwrap(pager.pages[5])
        let image = try XCTUnwrap(following.picture.image)
        var remaining = names
        remaining.remove(at: 4)
        pager.configure(files: remaining, index: 4, animating: false)
        XCTAssertTrue(pager.pages[4] === following)
        XCTAssertTrue(following.picture.image === image)
        XCTAssertEqual(following.fileName, names[5])
        XCTAssertEqual(pager.contentOffset.x, 4 * pager.bounds.width, accuracy: 0.01)
        XCTAssertEqual(pager.pages.count, 2)
    }

    @MainActor func testZoomResetsWithoutClearingImageAndRotationKeepsPage() async throws {
        let (pager, names) = try makePager()
        defer { pager.releasePages() }
        try await ready(pager)
        let page = try XCTUnwrap(pager.pages[2])
        page.layoutIfNeeded()
        page.setZoomScale(2.5, animated: false)
        page.contentOffset = CGPoint(x: 22, y: 0)
        scroll(pager, 3)
        pager.scrollViewDidEndDecelerating(pager)
        XCTAssertEqual(page.zoomScale, 1, accuracy: 0.001)
        XCTAssertEqual(page.contentOffset, .zero)
        XCTAssertNotNil(page.picture.image)
        pager.frame = CGRect(x: 0, y: 0, width: 812, height: 375)
        pager.setNeedsLayout()
        pager.layoutIfNeeded()
        XCTAssertEqual(pager.selection, 3)
        XCTAssertEqual(pager.pages[3]?.fileName, names[3])
        XCTAssertEqual(pager.contentOffset.x, 3 * 812, accuracy: 0.01)
    }

    @MainActor func testRevisitedPageUsesPreviewCacheImmediatelyAndClearsOnRelease() async throws {
        let (pager, _) = try makePager()
        try await ready(pager)
        scroll(pager, 5)
        pager.scrollViewDidEndDecelerating(pager)
        XCTAssertNil(pager.pages[2])
        scroll(pager, 2)
        pager.scrollViewDidEndDecelerating(pager)
        XCTAssertTrue(try XCTUnwrap(pager.pages[2]).hasPreview)
        pager.releasePages()
        XCTAssertTrue(pager.pages.isEmpty)
    }
}
