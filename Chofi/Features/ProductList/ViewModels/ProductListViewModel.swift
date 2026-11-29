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

    func dismissLookup() {
        lookupState = .idle
    }
}
