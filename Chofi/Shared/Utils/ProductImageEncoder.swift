//
//  ProductImageEncoder.swift
//  Chofi
//
//  Created by Alfredo García on 16/12/26.
//

import UIKit

/// Prepara la imagen de un producto para `PUT /products/{id}/image` (SPEC 12).
///
/// El servicio acepta JPEG, PNG o WebP de máximo 2 MB. Las fotos del iPhone suelen ser HEIC y pesar
/// más, así que se reducen y se convierten a JPEG antes de subirlas.
enum ProductImageEncoder {
    /// Lado mayor máximo, en píxeles.
    static let maxDimension: CGFloat = 1024
    /// Límite del servicio (`spring.servlet.multipart.max-file-size=2MB`).
    static let maxBytes = 2 * 1024 * 1024
    /// Calidades JPEG que se prueban en orden hasta que el resultado cabe en `maxBytes`.
    static let qualities: [CGFloat] = [0.8, 0.6, 0.4]

    /// JPEG con lado mayor de `maxDimension` px como máximo y `maxBytes` o menos, o `nil` si no cabe.
    static func jpegData(from image: UIImage) -> Data? {
        let resized = redraw(image)
        for quality in qualities {
            if let data = resized.jpegData(compressionQuality: quality), data.count <= maxBytes {
                return data
            }
        }
        return nil
    }

    /// Tamaño en píxeles que conserva la proporción y no pasa de `maxDimension`. Nunca agranda.
    static func targetSize(for pixelSize: CGSize) -> CGSize {
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > maxDimension else { return pixelSize }
        let factor = maxDimension / longest
        return CGSize(width: (pixelSize.width * factor).rounded(),
                      height: (pixelSize.height * factor).rounded())
    }

    /// Redibuja la imagen a escala 1 con el tamaño de `targetSize(for:)`.
    /// Siempre redibuja, aunque no haga falta reducir, para aplicar `imageOrientation`
    /// (las fotos de la cámara llegan giradas) y poner fondo blanco a los PNG con transparencia.
    private static func redraw(_ image: UIImage) -> UIImage {
        let pixelSize = CGSize(width: image.size.width * image.scale,
                               height: image.size.height * image.scale)
        let size = targetSize(for: pixelSize)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
