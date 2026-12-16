//
//  ProductDetailView.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import SwiftUI

struct ProductDetailView: View {
    /// Se reemplaza con el producto que devuelve el servicio al editar.
    @State private var product: Product
    @State private var isEditing = false

    // Eliminación (SPEC 11)
    /// Producto que espera confirmación en la alerta de eliminar.
    @State private var productPendingDeletion: Product?
    @State private var isDeleting = false
    @State private var deletionError: String?
    @State private var isShowingDeleted = false

    @Environment(\.dismiss) private var dismiss

    private let onProductSaved: (Product) -> Void
    /// Elimina el producto en el servicio. El listado pasa `ProductListViewModel.deleteProduct`.
    private let onDelete: (Product) async throws -> Void

    init(product: Product,
         onProductSaved: @escaping (Product) -> Void = { _ in },
         onDelete: @escaping (Product) async throws -> Void = { _ in }) {
        _product = State(initialValue: product)
        self.onProductSaved = onProductSaved
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.secondary.opacity(0.2))
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    AsyncImage(url: product.pic) { image in
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(16)
                    } placeholder: {
                        Image(systemName: "photo")
                            .font(.system(size: 64))
                            .foregroundColor(.secondary)
                    }
                }

            Text(product.name)
                .font(.title)
                .multilineTextAlignment(.center)
            Text(product.formattedPrice)
                .font(.title2)
                .foregroundColor(.secondary)

            Spacer()

            Button("Eliminar producto", role: .destructive) {
                productPendingDeletion = product
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding()
        .navigationTitle(product.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Editar") {
                    isEditing = true
                }
            }
        }
        // Después de .toolbar para que "Editar" también quede deshabilitado.
        .loadingOverlay(isPresented: isDeleting)
        // .disabled no afecta el botón "atrás" de la barra de navegación.
        .navigationBarBackButtonHidden(isDeleting)
        .sheet(isPresented: $isEditing) {
            ProductFormView(mode: .edit(product)) { saved in
                product = saved
                onProductSaved(saved)
            }
        }
        .deleteProductConfirmation(for: $productPendingDeletion) { _ in
            deleteProduct()
        }
        .alert("Producto eliminado", isPresented: $isShowingDeleted) {
            Button("Aceptar") {
                dismiss()
            }
        } message: {
            Text("Se eliminó «\(product.name)».")
        }
        .retryAlert(
            "No se pudo eliminar el producto",
            message: deletionError,
            onRetry: deleteProduct,
            onDismiss: { deletionError = nil }
        )
    }

    // MARK: - Eliminación (SPEC 11)

    private func deleteProduct() {
        guard !isDeleting else { return }
        isDeleting = true
        deletionError = nil

        Task {
            do {
                try await onDelete(product)
                isShowingDeleted = true
            } catch {
                deletionError = error.localizedDescription
            }
            isDeleting = false
        }
    }
}

struct ProductDetailView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            ProductDetailView(product: Product.samples[0])
        }
    }
}
