//
//  ImageCacheTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 28/12/26.
//

import XCTest
import UIKit
@testable import Chofi

/// Caché de imágenes por URL (SPEC 13).
@MainActor
final class ImageCacheTests: XCTestCase {

    private let url = URL(string: "https://example.com/products/1/image?v=a.jpg")!
    private let newURL = URL(string: "https://example.com/products/1/image?v=b.jpg")!

    func testSameURLIsDownloadedOnce() async throws {
        let downloader = FakeDownloader(.success(makeImageData()))
        let cache = makeCache(downloader)

        let first = try await cache.image(for: url)
        let second = try await cache.image(for: url)

        XCTAssertTrue(first === second)
        let requested = await downloader.requestedURLs
        XCTAssertEqual(requested, [url])
    }

    func testNewVersionInURLIsDownloadedAgain() async throws {
        let downloader = FakeDownloader(.success(makeImageData()))
        let cache = makeCache(downloader)

        _ = try await cache.image(for: url)
        XCTAssertNil(cache.cachedImage(for: newURL))
        _ = try await cache.image(for: newURL)

        let requested = await downloader.requestedURLs
        XCTAssertEqual(requested, [url, newURL])
    }

    func testCachedImageIsAvailableOnlyAfterLoading() async throws {
        let downloader = FakeDownloader(.success(makeImageData()))
        let cache = makeCache(downloader)

        XCTAssertNil(cache.cachedImage(for: url))
        let image = try await cache.image(for: url)

        XCTAssertTrue(cache.cachedImage(for: url) === image)
    }

    func testDownloadErrorIsNotCachedAndCanBeRetried() async throws {
        try await assertFailureCanBeRetried(.failure(URLError(.notConnectedToInternet)))
    }

    func testInvalidDataIsNotCachedAndCanBeRetried() async throws {
        try await assertFailureCanBeRetried(.success(Data("no es una imagen".utf8)))
    }

    // MARK: - Auxiliares

    private func assertFailureCanBeRetried(_ failure: Result<Data, Error>) async throws {
        let downloader = FakeDownloader(failure)
        let cache = makeCache(downloader)

        do {
            _ = try await cache.image(for: url)
            XCTFail("Se esperaba un error")
        } catch {}
        XCTAssertNil(cache.cachedImage(for: url))

        await downloader.setResult(.success(makeImageData()))
        _ = try await cache.image(for: url)

        XCTAssertNotNil(cache.cachedImage(for: url))
        let requested = await downloader.requestedURLs
        XCTAssertEqual(requested, [url, url])
    }

    private func makeCache(_ downloader: FakeDownloader) -> ImageCache {
        ImageCache(download: { try await downloader.download($0) })
    }

    private func makeImageData() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
    }
}

private actor FakeDownloader {
    private var result: Result<Data, Error>
    private(set) var requestedURLs: [URL] = []

    init(_ result: Result<Data, Error>) {
        self.result = result
    }

    func setResult(_ result: Result<Data, Error>) {
        self.result = result
    }

    func download(_ url: URL) throws -> Data {
        requestedURLs.append(url)
        return try result.get()
    }
}
