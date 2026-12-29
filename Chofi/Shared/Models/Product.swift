//
//  Product.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import Foundation

struct Product: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let name: String
    let price: Decimal   // BigDecimal en el servicio
    let barcode: String?
    let brand: Brand
    let imageURL: String?
    let thumbnailURL: String?
    var pic: URL? {
        guard let image = imageURL else { return nil }
        let urlString = APIConfig.baseURL + image
        return URL(string: urlString)
    }
    var thumbnail: URL? {
        guard let thumbnail = thumbnailURL else { return nil }
        let urlString = APIConfig.baseURL + thumbnail
        return URL(string: urlString)
    }

    enum CodingKeys: String, CodingKey {
        case id, price, barcode, brand
        case name = "product_name"
        case imageURL = "image_url"
        case thumbnailURL = "thumbnail_url"
    }

    /// Copia con otros `image_url` y `thumbnail_url`, que siempre cambian juntos (SPEC 12).
    /// "Quitar imagen" la usa con `nil`, porque el `DELETE` no devuelve el producto.
    func replacingImage(_ image: String?, thumbnail: String?) -> Product {
        Product(id: id, name: name, price: price, barcode: barcode, brand: brand,
                imageURL: image, thumbnailURL: thumbnail)
    }

    var formattedPrice: String {
        price.formatted(.currency(code: "MXN").locale(Locale(identifier: "es_MX")))
    }
}
