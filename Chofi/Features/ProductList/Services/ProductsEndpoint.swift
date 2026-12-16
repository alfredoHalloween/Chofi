//
//  ProductsEndpoint.swift
//  Chofi
//
//  Created by Alfredo García on 26/11/26.
//

import Foundation
import NetworkKit

enum ProductsEndpoint: Endpoint {
    case products                                  // GET  /products
    case create(ProductRequest)                    // POST /products
    case update(id: Int, request: ProductRequest)  // PUT  /products/{id}
    case byBarcode(String)                         // GET  /products/barcode/{barcode}
    case delete(id: Int)                           // DELETE /products/{id}
    case uploadImage(id: Int, jpegData: Data)      // PUT    /products/{id}/image (multipart, parte "image")
    case deleteImage(id: Int)                      // DELETE /products/{id}/image

    var baseURL: String {
        APIConfig.baseURL
    }

    var path: String {
        switch self {
        case .products, .create: return "/products"
        case .update(let id, _), .delete(id: let id): return "/products/\(id)"
        case .byBarcode(let barcode): return "/products/barcode/\(barcode)"
        case .uploadImage(let id, _), .deleteImage(let id): return "/products/\(id)/image"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .products: return .get
        case .create: return .post
        case .update: return .put
        case .byBarcode: return .get
        case .delete: return .delete
        case .uploadImage: return .put
        case .deleteImage: return .delete
        }
    }

    var body: (any Encodable)? {
        switch self {
        case .products, .byBarcode, .delete, .uploadImage, .deleteImage: return nil
        case .create(let request), .update(_, let request): return request
        }
    }

    /// Solo `.uploadImage` envía multipart: una parte `image` con el JPEG ya reducido (SPEC 12).
    var multipartBody: MultipartFormData? {
        switch self {
        case .uploadImage(_, let jpegData):
            var form = MultipartFormData()
            form.append(jpegData, name: "image", fileName: "image.jpg", mimeType: "image/jpeg")
            return form
        case .products, .create, .update, .byBarcode, .delete, .deleteImage:
            return nil
        }
    }
}
