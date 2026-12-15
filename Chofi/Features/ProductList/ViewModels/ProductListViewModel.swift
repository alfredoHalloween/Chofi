//
//  ProductListViewModel.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import Foundation
import NetworkKit
import Observation

/// Estado de la búsqueda de un producto por código de barras (SPEC 08).
enum BarcodeLookupState: Equatable {
    case idle                                      // sin búsqueda en curso ni alerta
    case searching(barcode: String)                // consulta en curso
    case notFound(barcode: String)                 // el servicio respondió 404
    case failed(barcode: String, message: String)  // cualquier otro error
}

/// Estado de la eliminación iniciada desde el listado (SPEC 11).
enum ProductDeletionState: Equatable {
    case idle                                      // sin eliminación en curso ni alerta
    case deleting(Product)                         // DELETE en curso
    case failed(Product, message: String)          // el servicio respondió con error
}

@MainActor
@Observable
final class ProductListViewModel {

    var searchText = ""

    private(set) var state: LoaderState<[Product]> = .idle

    private(set) var lookupState: BarcodeLookupState = .idle

    /// Producto encontrado por código. La vista navega a su detalle con `.navigationDestination(item:)`.
    var scannedProduct: Product?

    /// Código de la última búsqueda fallida. Vive aparte de `lookupState` porque la alerta llama a
    /// `dismissLookup()` al cerrarse, antes de que corra el `Task` de "Reintentar".
    private var failedBarcode: String?

    private(set) var deletionState: ProductDeletionState = .idle

    /// Producto de la última eliminación fallida. Vive aparte de `deletionState` por la misma razón
    /// que `failedBarcode`: la alerta llama a `dismissDeletion()` antes de que corra "Reintentar".
    private var failedDeletion: Product?

    private let dataManager: ProductsDataManagerProtocol

    init(dataManager: ProductsDataManagerProtocol = ProductsDataManager()) {
        self.dataManager = dataManager
    }

    var filteredProducts: [Product] {
        let products = state.data ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return products }
        return products.filter {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// `true` cuando hay texto de búsqueda (sin contar espacios) y ningún producto cargado coincide.
    var hasNoSearchResults: Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !query.isEmpty && filteredProducts.isEmpty
    }

    func fetchProducts() async {
        guard !state.isLoading else { return }

        state = .loading

        do {
            let products = try await dataManager.fetchProducts()
            state = .loaded(products)
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    /// Reemplaza el producto con el mismo `id` o lo agrega al final. Solo actúa si el listado está cargado.
    func upsert(_ product: Product) {
        guard var products = state.data else { return }

        if let index = products.firstIndex(where: { $0.id == product.id }) {
            products[index] = product
        } else {
            products.append(product)
        }
        state = .loaded(products)
    }

    // MARK: - Búsqueda por código de barras (SPEC 08)

    /// Busca el producto en el servicio. Si lo encuentra, lo integra al listado y lo asigna a `scannedProduct`.
    func lookup(barcode: String) async {
        let barcode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !barcode.isEmpty else { return }
        if case .searching = lookupState { return }

        lookupState = .searching(barcode: barcode)
        failedBarcode = nil

        do {
            let product = try await dataManager.fetchProduct(barcode: barcode)
            upsert(product)
            scannedProduct = product
            lookupState = .idle
        } catch NetworkError.httpStatus(code: 404, _) {
            lookupState = .notFound(barcode: barcode)
        } catch {
            failedBarcode = barcode
            lookupState = .failed(barcode: barcode, message: error.localizedDescription)
        }
    }

    /// Repite la última búsqueda que terminó en `.failed`. Si no hubo ninguna, no hace nada.
    func retryLookup() async {
        guard let barcode = failedBarcode else { return }
        lookupState = .idle
        await lookup(barcode: barcode)
    }

    /// Cierra la alerta de no encontrado o de error. Si "Reintentar" ya volvió a buscar, no hace nada.
    func dismissLookup() {
        if case .searching = lookupState { return }
        lookupState = .idle
    }

    // MARK: - Eliminación (SPEC 11)

    /// Llama a DELETE y, si sale bien, quita el producto de `state` por `id`. Lanza el error del servicio.
    /// La usa el detalle a través de `onDelete`.
    func deleteProduct(_ product: Product) async throws {
        try await dataManager.deleteProduct(id: product.id)

        guard var products = state.data else { return }
        products.removeAll { $0.id == product.id }
        state = .loaded(products)
    }

    /// Flujo del listado: pasa a `.deleting`, llama a `deleteProduct(_:)` y termina en `.idle` o `.failed`.
    /// Si ya hay una eliminación en curso, no hace nada.
    func confirmDeletion(of product: Product) async {
        if case .deleting = deletionState { return }

        deletionState = .deleting(product)
        failedDeletion = nil

        do {
            try await deleteProduct(product)
            deletionState = .idle
        } catch {
            failedDeletion = product
            deletionState = .failed(product, message: error.localizedDescription)
        }
    }

    /// Repite la última eliminación que terminó en `.failed`. Si no hubo ninguna, no hace nada.
    func retryDeletion() async {
        guard let product = failedDeletion else { return }
        deletionState = .idle
        await confirmDeletion(of: product)
    }

    /// Cierra la alerta de error. Si "Reintentar" ya volvió a eliminar, no hace nada.
    func dismissDeletion() {
        if case .deleting = deletionState { return }
        deletionState = .idle
    }
}
