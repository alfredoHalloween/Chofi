//
//  ProductImageViewModelTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 16/12/26.
//

import XCTest
import UIKit
@testable import Chofi

/// Doble de `ProductsDataManagerProtocol` para la imagen. Devuelve `uploadResult` o `deleteImageResult`
/// y guarda las llamadas. Con `holdsResponse` en `true`, la respuesta espera hasta llamar a `release()`.
@MainActor
private final class FakeProductsDataManager: ProductsDataManagerProtocol {
    var uploadResult: Result<Product, Error> = .success(Product.samples[0])
    var deleteImageResult: Result<Void, Error> = .success(())
    var holdsResponse = false
    private(set) var uploadedImages: [(productId: Int, jpegData: Data)] = []
    private(set) var deletedImageIds: [Int] = []
    private var pending: CheckedContinuation<Void, Never>?

    var callCount: Int { uploadedImages.count + deletedImageIds.count }

    func uploadImage(productId: Int, jpegData: Data) async throws -> Product {
        uploadedImages.append((productId, jpegData))
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        return try uploadResult.get()
    }

    func deleteImage(productId: Int) async throws {
        deletedImageIds.append(productId)
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        try deleteImageResult.get()
    }

    func release() {
        pending?.resume()
        pending = nil
    }

    // La imagen no usa el resto del protocolo.
    func fetchProducts() async throws -> [Product] { fatalError("No se usa en ProductImageViewModelTests") }
    func fetchProduct(barcode: String) async throws -> Product { fatalError("No se usa en ProductImageViewModelTests") }
    func createProduct(_ request: ProductRequest) async throws -> Product { fatalError("No se usa en ProductImageViewModelTests") }
    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product { fatalError("No se usa en ProductImageViewModelTests") }
    func deleteProduct(id: Int) async throws { fatalError("No se usa en ProductImageViewModelTests") }
}

private struct FakeError: LocalizedError {
    var errorDescription: String? { "Sin conexión" }
}

@MainActor
final class ProductImageViewModelTests: XCTestCase {

    private let product = Product.samples[0]
    private var withImage: Product { product.replacingImage("/products/1/image?v=nueva.jpg", thumbnail: "/products/1/thumbnail?v=nueva.jpg") }

    private let image: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
    }()

    // MARK: - Subir

    func testSuccessfulUploadReturnsServiceProductAndGoesIdle() async {
        let dataManager = FakeProductsDataManager()
        dataManager.uploadResult = .success(withImage)
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let result = await viewModel.upload(image, for: product)

        XCTAssertEqual(result, withImage)
        XCTAssertEqual(viewModel.state, .idle)
        XCTAssertFalse(viewModel.isBusy)
        XCTAssertEqual(dataManager.uploadedImages.count, 1)
        XCTAssertEqual(dataManager.uploadedImages.first?.productId, product.id)
        XCTAssertEqual(dataManager.uploadedImages.first.map { Array($0.jpegData.prefix(3)) }, [0xFF, 0xD8, 0xFF])
    }

    func testFailedUploadShowsRetryableError() async {
        let dataManager = FakeProductsDataManager()
        dataManager.uploadResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let result = await viewModel.upload(image, for: product)

        XCTAssertNil(result)
        XCTAssertEqual(viewModel.state, .failed(title: "No se pudo subir la imagen", message: "Sin conexión", canRetry: true))
    }

    func testRetryUploadResendsSameBytesToSameProduct() async {
        let dataManager = FakeProductsDataManager()
        dataManager.uploadResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)
        _ = await viewModel.upload(image, for: product)

        // La alerta cierra antes de que corra el Task de "Reintentar".
        viewModel.dismissError()
        dataManager.uploadResult = .success(withImage)
        let result = await viewModel.retry()

        XCTAssertEqual(result, withImage)
        XCTAssertEqual(viewModel.state, .idle)
        XCTAssertEqual(dataManager.uploadedImages.count, 2)
        XCTAssertEqual(dataManager.uploadedImages[1].productId, product.id)
        XCTAssertEqual(dataManager.uploadedImages[1].jpegData, dataManager.uploadedImages[0].jpegData)
    }

    // MARK: - Quitar

    func testSuccessfulRemoveReturnsProductWithoutImage() async {
        let dataManager = FakeProductsDataManager()
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let result = await viewModel.removeImage(from: withImage)

        XCTAssertNotNil(result)
        XCTAssertNil(result?.imageURL)
        XCTAssertNil(result?.thumbnailURL)
        XCTAssertEqual(result?.id, product.id)
        XCTAssertEqual(viewModel.state, .idle)
        XCTAssertEqual(dataManager.deletedImageIds, [product.id])
    }

    func testFailedRemoveShowsRetryableError() async {
        let dataManager = FakeProductsDataManager()
        dataManager.deleteImageResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let result = await viewModel.removeImage(from: withImage)

        XCTAssertNil(result)
        XCTAssertEqual(viewModel.state, .failed(title: "No se pudo quitar la imagen", message: "Sin conexión", canRetry: true))
    }

    func testRetryRemoveCallsDeleteAgain() async {
        let dataManager = FakeProductsDataManager()
        dataManager.deleteImageResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)
        _ = await viewModel.removeImage(from: withImage)

        dataManager.deleteImageResult = .success(())
        let result = await viewModel.retry()

        XCTAssertNil(result?.imageURL)
        XCTAssertNil(result?.thumbnailURL)
        XCTAssertEqual(dataManager.deletedImageIds, [product.id, product.id])
        XCTAssertEqual(viewModel.state, .idle)
    }

    func testRetryWithoutFailureDoesNothing() async {
        let dataManager = FakeProductsDataManager()
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let result = await viewModel.retry()

        XCTAssertNil(result)
        XCTAssertEqual(dataManager.callCount, 0)
        XCTAssertEqual(viewModel.state, .idle)
    }

    // MARK: - Operación en curso

    func testSecondOperationWhileUploadingDoesNotCallService() async {
        let dataManager = FakeProductsDataManager()
        dataManager.holdsResponse = true
        dataManager.uploadResult = .success(withImage)
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        let firstUpload = Task { await viewModel.upload(image, for: product) }
        while dataManager.callCount == 0 { await Task.yield() }
        XCTAssertEqual(viewModel.state, .uploading)
        XCTAssertTrue(viewModel.isBusy)

        let secondUpload = await viewModel.upload(image, for: product)
        let remove = await viewModel.removeImage(from: withImage)
        XCTAssertNil(secondUpload)
        XCTAssertNil(remove)
        XCTAssertEqual(dataManager.callCount, 1)

        dataManager.release()
        let result = await firstUpload.value
        XCTAssertEqual(result, withImage)
    }

    func testDismissErrorDoesNothingWhileOperationIsInProgress() async {
        let dataManager = FakeProductsDataManager()
        dataManager.deleteImageResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)
        _ = await viewModel.removeImage(from: withImage)

        dataManager.holdsResponse = true
        let retry = Task { await viewModel.retry() }
        while dataManager.callCount < 2 { await Task.yield() }

        viewModel.dismissError()
        XCTAssertEqual(viewModel.state, .removing)

        dataManager.release()
        _ = await retry.value
    }

    func testDismissErrorReturnsToIdle() async {
        let dataManager = FakeProductsDataManager()
        dataManager.uploadResult = .failure(FakeError())
        let viewModel = ProductImageViewModel(dataManager: dataManager)
        _ = await viewModel.upload(image, for: product)

        viewModel.dismissError()

        XCTAssertEqual(viewModel.state, .idle)
    }

    func testUnreadableImageShowsErrorWithoutRetry() async {
        let dataManager = FakeProductsDataManager()
        let viewModel = ProductImageViewModel(dataManager: dataManager)

        viewModel.reportUnreadableImage()

        XCTAssertEqual(viewModel.state, .failed(title: "No se pudo subir la imagen",
                                                message: "No se pudo preparar la imagen.",
                                                canRetry: false))
        let result = await viewModel.retry()
        XCTAssertNil(result)
        XCTAssertEqual(dataManager.callCount, 0)
    }
}
