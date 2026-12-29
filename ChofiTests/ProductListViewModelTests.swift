//
//  ProductListViewModelTests.swift
//  ChofiTests
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import XCTest
import NetworkKit
@testable import Chofi

/// Doble de `ProductsDataManagerProtocol`. Devuelve `result` (listado), `barcodeResult` (búsqueda
/// por código), `deleteResult` (eliminación), `uploadImageResult` o `deleteImageResult` (imagen, SPEC 12)
/// y cuenta las llamadas.
/// Con `holdsResponse` en `true`, la respuesta espera hasta llamar a `release()`.
@MainActor
private final class FakeProductsDataManager: ProductsDataManagerProtocol {
    var result: Result<[Product], Error>
    var barcodeResult: Result<Product, Error>
    var deleteResult: Result<Void, Error> = .success(())
    var uploadImageResult: Result<Product, Error> = .success(Product.samples[0])
    var deleteImageResult: Result<Void, Error> = .success(())
    var holdsResponse = false
    private(set) var callCount = 0
    private(set) var requestedBarcodes: [String] = []
    private(set) var deletedIds: [Int] = []
    private(set) var uploadedImages: [(productId: Int, jpegData: Data)] = []
    private(set) var deletedImageIds: [Int] = []
    private var pending: CheckedContinuation<Void, Never>?

    var barcodeCallCount: Int { requestedBarcodes.count }

    init(result: Result<[Product], Error> = .success(Product.samples),
         barcodeResult: Result<Product, Error> = .success(Product.samples[0])) {
        self.result = result
        self.barcodeResult = barcodeResult
    }

    func fetchProducts() async throws -> [Product] {
        callCount += 1
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        return try result.get()
    }

    func fetchProduct(barcode: String) async throws -> Product {
        requestedBarcodes.append(barcode)
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        return try barcodeResult.get()
    }

    func deleteProduct(id: Int) async throws {
        deletedIds.append(id)
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        try deleteResult.get()
    }

    func uploadImage(productId: Int, jpegData: Data) async throws -> Product {
        uploadedImages.append((productId, jpegData))
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        return try uploadImageResult.get()
    }

    func deleteImage(productId: Int) async throws {
        deletedImageIds.append(productId)
        if holdsResponse {
            await withCheckedContinuation { pending = $0 }
        }
        try deleteImageResult.get()
    }

    // El listado no crea ni edita; estos métodos solo cumplen el protocolo.
    func createProduct(_ request: ProductRequest) async throws -> Product {
        fatalError("No se usa en ProductListViewModelTests")
    }

    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product {
        fatalError("No se usa en ProductListViewModelTests")
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

private struct FakeError: LocalizedError {
    var errorDescription: String? { "Sin conexión" }
}

@MainActor
final class ProductListViewModelTests: XCTestCase {

    private func makeLoadedViewModel() async -> ProductListViewModel {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())
        await viewModel.fetchProducts()
        return viewModel
    }

    // MARK: - Carga

    func testInitialStateIsIdle() {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())

        guard case .idle = viewModel.state else {
            return XCTFail("Se esperaba .idle y llegó \(viewModel.state)")
        }
    }

    func testFilteredProductsIsEmptyBeforeLoading() {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())

        XCTAssertTrue(viewModel.filteredProducts.isEmpty)
    }

    func testSuccessfulFetchLoadsProducts() async {
        let viewModel = await makeLoadedViewModel()

        XCTAssertEqual(viewModel.state.data, Product.samples)
    }

    func testFailedFetchSetsError() async {
        let dataManager = FakeProductsDataManager(result: .failure(FakeError()))
        let viewModel = ProductListViewModel(dataManager: dataManager)

        await viewModel.fetchProducts()

        XCTAssertEqual(viewModel.state.error, "Sin conexión")
        XCTAssertTrue(viewModel.filteredProducts.isEmpty)
    }

    func testSecondFetchWhileLoadingDoesNotCallDataManagerAgain() async {
        let dataManager = FakeProductsDataManager()
        dataManager.holdsResponse = true
        let viewModel = ProductListViewModel(dataManager: dataManager)

        let firstFetch = Task { await viewModel.fetchProducts() }
        while dataManager.callCount == 0 { await Task.yield() }
        XCTAssertTrue(viewModel.state.isLoading)

        await viewModel.fetchProducts()
        XCTAssertEqual(dataManager.callCount, 1)

        dataManager.release()
        await firstFetch.value
        XCTAssertEqual(viewModel.state.data, Product.samples)
    }

    // MARK: - Upsert (SPEC 04)

    func testUpsertWithExistingIdReplacesProductInPlace() async {
        let viewModel = await makeLoadedViewModel()
        let original = Product.samples[1]
        let edited = Product(id: original.id, name: "Frijol bayo 1 kg", price: 40, barcode: nil, brand: original.brand, imageURL: nil, thumbnailURL: nil)

        viewModel.upsert(edited)

        var expected = Product.samples
        expected[1] = edited
        XCTAssertEqual(viewModel.state.data, expected)
    }

    func testUpsertWithNewIdAppendsProductAtTheEnd() async {
        let viewModel = await makeLoadedViewModel()
        let new = Product(id: 99, name: "Nuevo", price: 10, barcode: nil, brand: Product.samples[0].brand, imageURL: nil, thumbnailURL: nil)

        viewModel.upsert(new)

        XCTAssertEqual(viewModel.state.data, Product.samples + [new])
    }

    func testUpsertWhileIdleDoesNotChangeState() {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())

        viewModel.upsert(Product.samples[0])

        guard case .idle = viewModel.state else {
            return XCTFail("Se esperaba .idle y llegó \(viewModel.state)")
        }
    }

    // MARK: - Filtrado sobre lo cargado (SPEC 01)

    func testEmptySearchReturnsAllProducts() async {
        let viewModel = await makeLoadedViewModel()

        XCTAssertEqual(viewModel.filteredProducts, Product.samples)
    }

    func testWhitespaceSearchReturnsAllProducts() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "   "

        XCTAssertEqual(viewModel.filteredProducts, Product.samples)
    }

    func testSearchMatchesName() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "arroz"

        XCTAssertEqual(viewModel.filteredProducts.map(\.name), ["Arroz 1 kg"])
    }

    func testSearchIgnoresCaseAndDiacritics() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "JABON"

        XCTAssertEqual(viewModel.filteredProducts.map(\.name), ["Jabón de barra"])
    }

    func testSearchMatchesSubstringInTheMiddle() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "ech"

        XCTAssertEqual(viewModel.filteredProducts.map(\.name), ["Leche entera 1 L"])
    }

    func testClearingSearchRestoresAllProducts() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "arroz"
        viewModel.searchText = ""

        XCTAssertEqual(viewModel.filteredProducts, Product.samples)
    }

    func testSearchWithoutMatchesReturnsEmptyList() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "zzzz"

        XCTAssertTrue(viewModel.filteredProducts.isEmpty)
    }

    // MARK: - Sin resultados (SPEC 10)

    func testEmptySearchHasResults() async {
        let viewModel = await makeLoadedViewModel()

        XCTAssertFalse(viewModel.hasNoSearchResults)
    }

    func testWhitespaceSearchHasResults() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "   "

        XCTAssertFalse(viewModel.hasNoSearchResults)
    }

    func testMatchingSearchHasResults() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "arroz"

        XCTAssertFalse(viewModel.hasNoSearchResults)
    }

    func testSearchWithoutMatchesHasNoResults() async {
        let viewModel = await makeLoadedViewModel()
        viewModel.searchText = "zzzz"

        XCTAssertTrue(viewModel.hasNoSearchResults)
    }

    // MARK: - Búsqueda por código de barras (SPEC 08)

    private func makeLoadedViewModel(
        barcodeResult: Result<Product, Error>
    ) async -> (ProductListViewModel, FakeProductsDataManager) {
        let dataManager = FakeProductsDataManager(barcodeResult: barcodeResult)
        let viewModel = ProductListViewModel(dataManager: dataManager)
        await viewModel.fetchProducts()
        return (viewModel, dataManager)
    }

    private var notFoundError: NetworkError {
        .httpStatus(code: 404, data: Data(#"{"message":"Recurso no encontrado"}"#.utf8))
    }

    func testInitialLookupStateIsIdle() {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())

        XCTAssertEqual(viewModel.lookupState, .idle)
        XCTAssertNil(viewModel.scannedProduct)
    }

    func testLookupOfExistingProductUpdatesListAndSetsScannedProduct() async {
        let original = Product.samples[0]
        let fresh = Product(id: original.id, name: "Arroz 1 kg", price: 35, barcode: original.barcode, brand: original.brand, imageURL: nil, thumbnailURL: nil)
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .success(fresh))

        await viewModel.lookup(barcode: "7501000000011")

        XCTAssertEqual(dataManager.requestedBarcodes, ["7501000000011"])
        XCTAssertEqual(viewModel.scannedProduct, fresh)
        XCTAssertEqual(viewModel.lookupState, .idle)
        var expected = Product.samples
        expected[0] = fresh
        XCTAssertEqual(viewModel.state.data, expected)
    }

    func testLookupOfProductNotInListAppendsIt() async {
        let new = Product(id: 99, name: "Café 200 g", price: 89, barcode: "7501000000999", brand: Product.samples[0].brand, imageURL: nil, thumbnailURL: nil)
        let (viewModel, _) = await makeLoadedViewModel(barcodeResult: .success(new))

        await viewModel.lookup(barcode: "7501000000999")

        XCTAssertEqual(viewModel.state.data, Product.samples + [new])
        XCTAssertEqual(viewModel.scannedProduct, new)
    }

    func testLookupWith404SetsNotFound() async {
        let (viewModel, _) = await makeLoadedViewModel(barcodeResult: .failure(notFoundError))

        await viewModel.lookup(barcode: "7501000000000")

        XCTAssertEqual(viewModel.lookupState, .notFound(barcode: "7501000000000"))
        XCTAssertNil(viewModel.scannedProduct)
        XCTAssertEqual(viewModel.state.data, Product.samples)
    }

    func testLookupWithTransportErrorSetsFailed() async {
        let (viewModel, _) = await makeLoadedViewModel(barcodeResult: .failure(FakeError()))

        await viewModel.lookup(barcode: "7501000000011")

        XCTAssertEqual(viewModel.lookupState, .failed(barcode: "7501000000011", message: "Sin conexión"))
        XCTAssertNil(viewModel.scannedProduct)
    }

    func testRetryLookupRepeatsWithSameBarcode() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .failure(FakeError()))
        await viewModel.lookup(barcode: "7501000000011")

        dataManager.barcodeResult = .success(Product.samples[0])
        await viewModel.retryLookup()

        XCTAssertEqual(dataManager.requestedBarcodes, ["7501000000011", "7501000000011"])
        XCTAssertEqual(viewModel.scannedProduct, Product.samples[0])
        XCTAssertEqual(viewModel.lookupState, .idle)
    }

    /// La alerta llama a `dismissLookup()` al cerrarse, antes de que corra el `Task` de "Reintentar".
    func testRetryLookupAfterDismissStillRepeatsWithSameBarcode() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .failure(FakeError()))
        await viewModel.lookup(barcode: "7501000000011")

        viewModel.dismissLookup()
        dataManager.barcodeResult = .success(Product.samples[0])
        await viewModel.retryLookup()

        XCTAssertEqual(dataManager.requestedBarcodes, ["7501000000011", "7501000000011"])
        XCTAssertEqual(viewModel.scannedProduct, Product.samples[0])
    }

    func testRetryLookupWithoutFailureDoesNothing() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .failure(notFoundError))
        await viewModel.lookup(barcode: "7501000000000")

        await viewModel.retryLookup()

        XCTAssertEqual(dataManager.barcodeCallCount, 1)
        XCTAssertEqual(viewModel.lookupState, .notFound(barcode: "7501000000000"))
    }

    func testEmptyOrWhitespaceBarcodeDoesNotCallDataManager() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .success(Product.samples[0]))

        await viewModel.lookup(barcode: "")
        await viewModel.lookup(barcode: "   ")

        XCTAssertEqual(dataManager.barcodeCallCount, 0)
        XCTAssertEqual(viewModel.lookupState, .idle)
    }

    func testSecondLookupWhileSearchingDoesNotCallDataManagerAgain() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .success(Product.samples[0]))
        dataManager.holdsResponse = true

        let firstLookup = Task { await viewModel.lookup(barcode: "7501000000011") }
        while dataManager.barcodeCallCount == 0 { await Task.yield() }
        XCTAssertEqual(viewModel.lookupState, .searching(barcode: "7501000000011"))

        await viewModel.lookup(barcode: "7501000000028")
        XCTAssertEqual(dataManager.barcodeCallCount, 1)

        dataManager.release()
        await firstLookup.value
        XCTAssertEqual(viewModel.scannedProduct, Product.samples[0])
    }

    func testDismissLookupReturnsToIdle() async {
        let (viewModel, _) = await makeLoadedViewModel(barcodeResult: .failure(notFoundError))
        await viewModel.lookup(barcode: "7501000000000")

        viewModel.dismissLookup()

        XCTAssertEqual(viewModel.lookupState, .idle)
    }

    // MARK: - Eliminación (SPEC 11)

    private func makeLoadedViewModel(
        deleteResult: Result<Void, Error>
    ) async -> (ProductListViewModel, FakeProductsDataManager) {
        let dataManager = FakeProductsDataManager()
        dataManager.deleteResult = deleteResult
        let viewModel = ProductListViewModel(dataManager: dataManager)
        await viewModel.fetchProducts()
        return (viewModel, dataManager)
    }

    func testInitialDeletionStateIsIdle() {
        let viewModel = ProductListViewModel(dataManager: FakeProductsDataManager())

        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    func testConfirmDeletionRemovesProductFromStateAndFilteredProducts() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .success(()))
        let arroz = Product.samples[0]
        viewModel.searchText = "arroz"

        await viewModel.confirmDeletion(of: arroz)

        XCTAssertEqual(dataManager.deletedIds, [arroz.id])
        XCTAssertEqual(viewModel.state.data, Array(Product.samples.dropFirst()))
        XCTAssertTrue(viewModel.filteredProducts.isEmpty)
        XCTAssertTrue(viewModel.hasNoSearchResults)
        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    func testConfirmDeletionWithErrorKeepsProductAndSetsFailed() async {
        let (viewModel, _) = await makeLoadedViewModel(deleteResult: .failure(FakeError()))
        let arroz = Product.samples[0]

        await viewModel.confirmDeletion(of: arroz)

        XCTAssertEqual(viewModel.state.data, Product.samples)
        XCTAssertEqual(viewModel.deletionState, .failed(arroz, message: "Sin conexión"))
    }

    func testRetryDeletionRepeatsWithSameProduct() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .failure(FakeError()))
        let arroz = Product.samples[0]
        await viewModel.confirmDeletion(of: arroz)

        dataManager.deleteResult = .success(())
        await viewModel.retryDeletion()

        XCTAssertEqual(dataManager.deletedIds, [arroz.id, arroz.id])
        XCTAssertEqual(viewModel.state.data, Array(Product.samples.dropFirst()))
        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    /// La alerta llama a `dismissDeletion()` al cerrarse, antes de que corra el `Task` de "Reintentar".
    func testRetryDeletionAfterDismissStillRepeatsWithSameProduct() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .failure(FakeError()))
        let arroz = Product.samples[0]
        await viewModel.confirmDeletion(of: arroz)

        viewModel.dismissDeletion()
        dataManager.deleteResult = .success(())
        await viewModel.retryDeletion()

        XCTAssertEqual(dataManager.deletedIds, [arroz.id, arroz.id])
        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    func testRetryDeletionWithoutFailureDoesNothing() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .success(()))

        await viewModel.retryDeletion()

        XCTAssertTrue(dataManager.deletedIds.isEmpty)
    }

    func testSecondConfirmDeletionWhileDeletingDoesNotCallDataManagerAgain() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .success(()))
        dataManager.holdsResponse = true
        let arroz = Product.samples[0]

        let firstDeletion = Task { await viewModel.confirmDeletion(of: arroz) }
        while dataManager.deletedIds.isEmpty { await Task.yield() }
        XCTAssertEqual(viewModel.deletionState, .deleting(arroz))

        await viewModel.confirmDeletion(of: Product.samples[1])
        XCTAssertEqual(dataManager.deletedIds, [arroz.id])

        dataManager.release()
        await firstDeletion.value
        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    func testDeleteProductWithErrorThrowsAndKeepsState() async {
        let (viewModel, _) = await makeLoadedViewModel(deleteResult: .failure(FakeError()))

        do {
            try await viewModel.deleteProduct(Product.samples[0])
            XCTFail("Se esperaba un error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Sin conexión")
        }
        XCTAssertEqual(viewModel.state.data, Product.samples)
        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    func testDismissDeletionReturnsToIdle() async {
        let (viewModel, _) = await makeLoadedViewModel(deleteResult: .failure(FakeError()))
        await viewModel.confirmDeletion(of: Product.samples[0])

        viewModel.dismissDeletion()

        XCTAssertEqual(viewModel.deletionState, .idle)
    }

    /// "Reintentar" ya volvió a eliminar cuando la alerta llama a `dismissDeletion()` al cerrarse.
    func testDismissDeletionWhileDeletingKeepsDeleting() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(deleteResult: .success(()))
        dataManager.holdsResponse = true
        let arroz = Product.samples[0]

        let deletion = Task { await viewModel.confirmDeletion(of: arroz) }
        while dataManager.deletedIds.isEmpty { await Task.yield() }

        viewModel.dismissDeletion()
        XCTAssertEqual(viewModel.deletionState, .deleting(arroz))

        dataManager.release()
        await deletion.value
    }

    /// "Reintentar" ya volvió a buscar cuando la alerta llama a `dismissLookup()` al cerrarse.
    func testDismissLookupWhileSearchingKeepsSearching() async {
        let (viewModel, dataManager) = await makeLoadedViewModel(barcodeResult: .success(Product.samples[0]))
        dataManager.holdsResponse = true

        let lookup = Task { await viewModel.lookup(barcode: "7501000000011") }
        while dataManager.barcodeCallCount == 0 { await Task.yield() }

        viewModel.dismissLookup()
        XCTAssertEqual(viewModel.lookupState, .searching(barcode: "7501000000011"))

        dataManager.release()
        await lookup.value
    }
}
