//
//  ProductsDataManager.swift
//  Chofi
//
//  Created by Alfredo García on 26/11/26.
//

import Foundation
import NetworkKit

protocol ProductsDataManagerProtocol {
    func fetchProducts() async throws -> [Product]
    func fetchProduct(barcode: String) async throws -> Product
    func createProduct(_ request: ProductRequest) async throws -> Product
    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product
    func deleteProduct(id: Int) async throws
    func uploadImage(productId: Int, jpegData: Data) async throws -> Product
    func deleteImage(productId: Int) async throws
}

final class ProductsDataManager: ProductsDataManagerProtocol {

    private let client: any NetworkClient

    init(client: any NetworkClient = NetworkManager()) {
        self.client = client
    }

    func fetchProducts() async throws -> [Product] {
        return try await client.request(ProductsEndpoint.products)
    }

    func fetchProduct(barcode: String) async throws -> Product {
        return try await client.request(ProductsEndpoint.byBarcode(barcode))
    }

    func createProduct(_ request: ProductRequest) async throws -> Product {
        return try await client.request(ProductsEndpoint.create(request))
    }

    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product {
        return try await client.request(ProductsEndpoint.update(id: id, request: request))
    }

    /// El servicio responde 204 sin cuerpo, así que no se decodifica nada.
    func deleteProduct(id: Int) async throws {
        try await client.request(ProductsEndpoint.delete(id: id))
    }

    /// Sube o reemplaza la imagen (SPEC 12). El servicio responde con el producto y su `image_url` nuevo.
    func uploadImage(productId: Int, jpegData: Data) async throws -> Product {
        return try await client.request(ProductsEndpoint.uploadImage(id: productId, jpegData: jpegData))
    }

    /// Quita la imagen (SPEC 12). El servicio responde 204 sin cuerpo.
    func deleteImage(productId: Int) async throws {
        try await client.request(ProductsEndpoint.deleteImage(id: productId))
    }
}
