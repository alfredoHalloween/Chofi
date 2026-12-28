//
//  ProductDetailView.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import PhotosUI
import SwiftUI
import PhotosUI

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

    // Imagen (SPEC 12)
    @State private var imageViewModel = ProductImageViewModel()
    @State private var isPickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    /// Mientras se lee la foto elegida en Fotos, antes de que el ViewModel empiece a subirla.
    @State private var isLoadingPhoto = false
    @State private var isTakingPhoto = false
    @State private var isConfirmingImageRemoval = false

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
            imageMenu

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
        .loadingOverlay(isPresented: isBusy)
        // .disabled no afecta el botón "atrás" de la barra de navegación.
        .navigationBarBackButtonHidden(isBusy)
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
        // Imagen (SPEC 12)
        .photosPicker(isPresented: $isPickingPhoto, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            uploadPickedPhoto(item)
        }
        .fullScreenCover(isPresented: $isTakingPhoto) {
            CameraPicker { image in
                uploadImage(image)
            }
            .ignoresSafeArea()
        }
        .alert("¿Quitar la imagen?", isPresented: $isConfirmingImageRemoval) {
            Button("Quitar", role: .destructive) {
                removeImage()
            }
            Button("Cancelar", role: .cancel) {}
        }
        .retryAlert(
            imageError?.title ?? "",
            message: imageError?.message,
            onRetry: imageError?.canRetry == true ? retryImageOperation : nil,
            onDismiss: imageViewModel.dismissError
        )
    }

    /// Hay una eliminación o una operación de imagen en curso.
    private var isBusy: Bool {
        isDeleting || isLoadingPhoto || imageViewModel.isBusy
    }

    // MARK: - Imagen (SPEC 12)

    /// La imagen o el placeholder, con un botón en la esquina que abre el menú para elegir, tomar o quitar la imagen.
    ///
    /// La etiqueta del `Menu` es solo ese botón. En iOS 26 el menú se abre deformando su etiqueta:
    /// si la etiqueta fuera la imagen completa, la imagen desaparece y se anima un bloque grande.
    private var imageMenu: some View {
        productImage
            .overlay(alignment: .bottomTrailing) {
                imageOptionsButton
                    .padding(12)
            }
    }

    private var imageOptionsButton: some View {
        Menu {
            Button {
                isPickingPhoto = true
            } label: {
                Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
            }
            if CameraPicker.isAvailable {
                Button {
                    isTakingPhoto = true
                } label: {
                    Label("Tomar foto", systemImage: "camera")
                }
            }
            if product.image != nil {
                Button(role: .destructive) {
                    isConfirmingImageRemoval = true
                } label: {
                    Label("Quitar imagen", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: product.image == nil ? "plus" : "camera")
                .font(.title2)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityLabel(product.image == nil ? "Agregar imagen" : "Cambiar imagen")
    }

    private var productImage: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color.secondary.opacity(0.2))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if product.pic != nil {
                    AsyncImage(url: product.pic) { image in
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: 16))
                    } placeholder: {
                        Image(systemName: "photo")
                            .font(.system(size: 64))
                            .foregroundColor(.secondary)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.system(size: 64))
                        Text("Agregar imagen")
                            .font(.headline)
                    }
                    .foregroundColor(.secondary)
                }
            }
    }

    /// Título, mensaje y si se puede reintentar, cuando la última operación de imagen falló.
    private var imageError: (title: String, message: String, canRetry: Bool)? {
        guard case .failed(let title, let message, let canRetry) = imageViewModel.state else { return nil }
        return (title, message, canRetry)
    }

    private func uploadPickedPhoto(_ item: PhotosPickerItem) {
        isLoadingPhoto = true
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            isLoadingPhoto = false
            guard let data, let image = UIImage(data: data) else {
                imageViewModel.reportUnreadableImage()
                return
            }
            uploadImage(image)
        }
    }

    private func uploadImage(_ image: UIImage) {
        Task {
            apply(await imageViewModel.upload(image, for: product))
        }
    }

    private func removeImage() {
        Task {
            apply(await imageViewModel.removeImage(from: product))
        }
    }

    private func retryImageOperation() {
        Task {
            apply(await imageViewModel.retry())
        }
    }

    /// Muestra el producto nuevo y lo propaga al listado (`upsert`). `nil` significa que falló o no se hizo nada.
    private func apply(_ updated: Product?) {
        guard let updated else { return }
        product = updated
        onProductSaved(updated)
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
