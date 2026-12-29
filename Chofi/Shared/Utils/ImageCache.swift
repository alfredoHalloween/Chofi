//
//  ImageCache.swift
//  Chofi
//
//  Created by Alfredo García on 28/12/26.
//

import UIKit

/// Caché de imágenes remotas en memoria y en disco (SPEC 13).
///
/// La clave es la URL completa. El servicio cambia `?v=<archivo>` en cada subida, así que una imagen
/// nueva siempre es otra clave y no hace falta invalidar nada a mano.
@MainActor
final class ImageCache {

    typealias Download = @Sendable (URL) async throws -> Data

    static let shared = ImageCache()

    /// Límite de las imágenes decodificadas en memoria, en bytes.
    private static let memoryLimit = 50 * 1024 * 1024

    private let images = NSCache<NSURL, UIImage>()
    private let download: Download

    /// `download` se inyecta en las pruebas. Por defecto usa una `URLSession` con caché propia en disco.
    init(download: @escaping Download = ImageCache.makeDownload()) {
        self.download = download
        images.totalCostLimit = Self.memoryLimit
    }

    /// Imagen ya decodificada en memoria, o `nil`. No hace peticiones.
    func cachedImage(for url: URL) -> UIImage? {
        images.object(forKey: url as NSURL)
    }

    /// Busca en memoria, luego en disco y al final en la red. Si falla, no guarda nada y se puede reintentar.
    func image(for url: URL) async throws -> UIImage {
        if let cached = cachedImage(for: url) { return cached }

        let data = try await download(url)
        // Decodificar toma tiempo: se hace fuera del main actor para no trabar el scroll.
        let decoded = await Task.detached(priority: .userInitiated) {
            UIImage(data: data)?.preparingForDisplay()
        }.value
        guard let decoded else { throw URLError(.cannotDecodeContentData) }

        images.setObject(decoded, forKey: url as NSURL, cost: Self.cost(of: decoded))
        return decoded
    }

    // MARK: - Privado

    /// Bytes que ocupa la imagen decodificada.
    private static func cost(of image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 0 }
        return cgImage.bytesPerRow * cgImage.height
    }

    /// Descarga con un `URLCache` propio de 200 MB en disco. Usa la política HTTP normal: el servicio
    /// responde `Cache-Control: max-age=31536000, public, immutable`, así que lo guardado no se vuelve a pedir.
    nonisolated private static func makeDownload() -> Download {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ProductImages", isDirectory: true)
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 10 * 1024 * 1024,
                                          diskCapacity: 200 * 1024 * 1024,
                                          directory: directory)
        let session = URLSession(configuration: configuration)

        return { url in
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            return data
        }
    }
}
