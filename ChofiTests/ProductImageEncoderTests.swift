//
//  ProductImageEncoderTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 16/12/26.
//

import XCTest
import UIKit
@testable import Chofi

/// Reducción y conversión a JPEG antes de subir la imagen (SPEC 12).
final class ProductImageEncoderTests: XCTestCase {

    func testLargeImageIsScaledToMaxDimensionKeepingAspectRatio() throws {
        let data = try XCTUnwrap(ProductImageEncoder.jpegData(from: makeImage(width: 4000, height: 3000)))

        let size = try pixelSize(of: data)
        XCTAssertEqual(size.width, 1024)
        XCTAssertEqual(size.height, 768)
    }

    func testPortraitImageIsScaledByItsHeight() throws {
        let data = try XCTUnwrap(ProductImageEncoder.jpegData(from: makeImage(width: 1500, height: 3000)))

        let size = try pixelSize(of: data)
        XCTAssertEqual(size.width, 512)
        XCTAssertEqual(size.height, 1024)
    }

    func testSmallImageIsNotEnlarged() throws {
        let data = try XCTUnwrap(ProductImageEncoder.jpegData(from: makeImage(width: 500, height: 500)))

        let size = try pixelSize(of: data)
        XCTAssertEqual(size.width, 500)
        XCTAssertEqual(size.height, 500)
    }

    func testImageWithScaleIsMeasuredInPixels() throws {
        // 600×600 puntos a escala 3 son 1800×1800 píxeles.
        let data = try XCTUnwrap(ProductImageEncoder.jpegData(from: makeImage(width: 600, height: 600, scale: 3)))

        let size = try pixelSize(of: data)
        XCTAssertEqual(size.width, 1024)
        XCTAssertEqual(size.height, 1024)
    }

    func testResultIsJPEGWithinTheServiceLimit() throws {
        let data = try XCTUnwrap(ProductImageEncoder.jpegData(from: makeImage(width: 4000, height: 3000)))

        XCTAssertEqual(Array(data.prefix(3)), [0xFF, 0xD8, 0xFF])
        XCTAssertLessThanOrEqual(data.count, ProductImageEncoder.maxBytes)
    }

    // MARK: - Ayudantes

    /// Imagen con ruido para que el JPEG no sea trivialmente pequeño.
    private func makeImage(width: CGFloat, height: CGFloat, scale: CGFloat = 1) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            var generator = SystemRandomNumberGenerator()
            let step: CGFloat = 50
            for x in stride(from: 0, to: width, by: step) {
                for y in stride(from: 0, to: height, by: step) {
                    UIColor(red: .random(in: 0...1, using: &generator),
                            green: .random(in: 0...1, using: &generator),
                            blue: .random(in: 0...1, using: &generator),
                            alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: step, height: step))
                }
            }
        }
    }

    private func pixelSize(of data: Data) throws -> CGSize {
        let image = try XCTUnwrap(UIImage(data: data))
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }
}
