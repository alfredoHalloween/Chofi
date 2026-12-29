//
//  ProductImageViewModel.swift
//  Chofi
//
//  Created by Alfredo García on 16/12/26.
//

import Observation
import UIKit

/// Operación de imagen en curso o fallida (SPEC 12).
enum ProductImageState: Equatable {
    case idle                                                    // sin operación en curso ni alerta
    case uploading                                               // codificando o PUT en curso
    case removing                                                // DELETE en curso
    case failed(title: String, message: String, canRetry: Bool)  // la alerta de error está visible
}

/// Sube, reemplaza y quita la imagen de un producto desde su detalle (SPEC 12).
///
/// Los métodos regresan el producto nuevo para que el detalle lo muestre y lo propague con `onProductSaved`.
@MainActor
@Observable
final class ProductImageViewModel {

    static let uploadFailedTitle = "No se pudo subir la imagen"
    static let removeFailedTitle = "No se pudo quitar la imagen"
    static let encodingFailedMessage = "No se pudo preparar la imagen."

    private(set) var state: ProductImageState = .idle

    /// `true` mientras se sube o se quita la imagen.
    var isBusy: Bool {
        switch state {
        case .uploading, .removing: return true
        case .idle, .failed: return false
        }
    }

    /// Operación que se puede repetir con `retry()`.
    private enum Operation {
        case upload(productId: Int, jpegData: Data)
        case remove(Product)
    }

    /// Última operación fallida. Vive aparte de `state` porque la alerta llama a `dismissError()`
    /// antes de que corra el `Task` de "Reintentar" (mismo patrón que `failedDeletion`, SPEC 11).
    private var failedOperation: Operation?

    private let dataManager: ProductsDataManagerProtocol

    init(dataManager: ProductsDataManagerProtocol = ProductsDataManager()) {
        self.dataManager = dataManager
    }

    /// Codifica con `ProductImageEncoder` y sube. Regresa el producto nuevo, o nil si falló o ya había una operación.
    func upload(_ image: UIImage, for product: Product) async -> Product? {
        guard !isBusy else { return nil }
        state = .uploading
        failedOperation = nil

        // Reducir una foto grande toma tiempo: se hace fuera del main actor para no congelar el overlay.
        let jpegData = await Task.detached(priority: .userInitiated) {
            ProductImageEncoder.jpegData(from: image)
        }.value

        guard let jpegData else {
            // Reintentar repetiría la misma falla, así que la alerta solo ofrece "Cerrar".
            state = .failed(title: Self.uploadFailedTitle, message: Self.encodingFailedMessage, canRetry: false)
            return nil
        }
        return await perform(.upload(productId: product.id, jpegData: jpegData))
    }

    /// La foto elegida no se pudo leer (por ejemplo, no se descargó de iCloud). Muestra el mismo error
    /// que una imagen que no cabe en 2 MB, sin "Reintentar". Si hay una operación en curso, no hace nada.
    func reportUnreadableImage() {
        guard !isBusy else { return }
        failedOperation = nil
        state = .failed(title: Self.uploadFailedTitle, message: Self.encodingFailedMessage, canRetry: false)
    }

    /// DELETE y, si sale bien, regresa `product.replacingImage(nil, thumbnail: nil)`.
    func removeImage(from product: Product) async -> Product? {
        guard !isBusy else { return nil }
        state = .removing
        failedOperation = nil
        return await perform(.remove(product))
    }

    /// Repite la última operación que falló (los mismos bytes o el mismo DELETE). Si no hubo ninguna, no hace nada.
    func retry() async -> Product? {
        guard !isBusy, let operation = failedOperation else { return nil }
        switch operation {
        case .upload: state = .uploading
        case .remove: state = .removing
        }
        failedOperation = nil
        return await perform(operation)
    }

    /// Cierra la alerta de error. Si "Reintentar" ya volvió a empezar, no hace nada.
    func dismissError() {
        guard !isBusy else { return }
        state = .idle
    }

    // MARK: - Privado

    private func perform(_ operation: Operation) async -> Product? {
        do {
            let product: Product
            switch operation {
            case .upload(let productId, let jpegData):
                product = try await dataManager.uploadImage(productId: productId, jpegData: jpegData)
            case .remove(let original):
                try await dataManager.deleteImage(productId: original.id)
                product = original.replacingImage(nil, thumbnail: nil)
            }
            state = .idle
            return product
        } catch {
            failedOperation = operation
            let title: String
            switch operation {
            case .upload: title = Self.uploadFailedTitle
            case .remove: title = Self.removeFailedTitle
            }
            state = .failed(title: title, message: error.localizedDescription, canRetry: true)
            return nil
        }
    }
}
