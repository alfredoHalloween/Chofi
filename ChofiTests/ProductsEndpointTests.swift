//
//  ProductsEndpointTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 27/11/26.
//

import XCTest
@testable import Chofi

/// Fija las rutas de `ProductsEndpoint` contra el contrato de msvc-products (SPEC 12 del servicio).
final class ProductsEndpointTests: XCTestCase {

    private let request = ProductRequest(barcode: nil, name: "Producto", brandId: 1, price: 10)

    func testProductsIsGetProduct() {
        let endpoint = ProductsEndpoint.products

        XCTAssertEqual(endpoint.path, "/products")
        XCTAssertEqual(endpoint.method, .get)
    }

    func testCreateIsPostProduct() {
        let endpoint = ProductsEndpoint.create(request)

        XCTAssertEqual(endpoint.path, "/products")
        XCTAssertEqual(endpoint.method, .post)
    }

    func testUpdateIsPutProductWithId() {
        let endpoint = ProductsEndpoint.update(id: 7, request: request)

        XCTAssertEqual(endpoint.path, "/products/7")
        XCTAssertEqual(endpoint.method, .put)
    }

    func testByBarcodeIsGetProductBarcode() {
        let endpoint = ProductsEndpoint.byBarcode("7501000000011")

        XCTAssertEqual(endpoint.path, "/products/barcode/7501000000011")
        XCTAssertEqual(endpoint.method, .get)
        XCTAssertNil(endpoint.body)
    }

    func testDeleteIsDeleteProductWithId() {
        let endpoint = ProductsEndpoint.delete(id: 7)

        XCTAssertEqual(endpoint.path, "/products/7")
        XCTAssertEqual(endpoint.method, .delete)
        XCTAssertNil(endpoint.body)
    }

    // MARK: - Imagen (SPEC 12)

    func testUploadImageIsPutProductImageWithMultipart() throws {
        let jpegData = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let endpoint = ProductsEndpoint.uploadImage(id: 7, jpegData: jpegData)

        XCTAssertEqual(endpoint.path, "/products/7/image")
        XCTAssertEqual(endpoint.method, .put)
        XCTAssertNil(endpoint.body)

        let urlRequest = try endpoint.makeURLRequest()
        let contentType = try XCTUnwrap(urlRequest.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))

        let body = try XCTUnwrap(urlRequest.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.contains("name=\"image\""))
        XCTAssertTrue(text.contains("filename=\"image.jpg\""))
        XCTAssertTrue(text.contains("Content-Type: image/jpeg"))
        XCTAssertNotNil(body.range(of: jpegData))
    }

    func testDeleteImageIsDeleteProductImage() {
        let endpoint = ProductsEndpoint.deleteImage(id: 7)

        XCTAssertEqual(endpoint.path, "/products/7/image")
        XCTAssertEqual(endpoint.method, .delete)
        XCTAssertNil(endpoint.body)
        XCTAssertNil(endpoint.multipartBody)
    }
}
