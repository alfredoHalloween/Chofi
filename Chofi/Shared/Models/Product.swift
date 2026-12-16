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
    let image: String?
    var pic: URL? {
        guard let image = image else { return nil }
        let urlString = APIConfig.baseURL + image
        return URL(string: urlString)
    }

    enum CodingKeys: String, CodingKey {
        case id, price, barcode, brand
        case name = "product_name"
        case image = "image_url"
    }

    var formattedPrice: String {
        price.formatted(.currency(code: "MXN").locale(Locale(identifier: "es_MX")))
    }
}
