//
//  ProductFormView.swift
//  Chofi
//
//  Created by Alfredo García on 26/11/26.
//

import SwiftUI

/// Formulario para crear o editar un producto. Se presenta en `.sheet`.
struct ProductFormView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: ProductFormViewModel
    @State private var isScanning = false
    @State private var scannedCode: String?
    @State private var isConfirmingDiscard = false
    /// Lo que muestra el campo "Precio". La fuente de verdad es `viewModel.priceCents`.
    @State private var priceText: String

    private let onSaved: (Product) -> Void

    init(
        mode: ProductFormMode,
        dataManager: ProductsDataManagerProtocol = ProductsDataManager(),
        onSaved: @escaping (Product) -> Void
    ) {
        let viewModel = ProductFormViewModel(mode: mode, dataManager: dataManager)
        _viewModel = State(initialValue: viewModel)
        _priceText = State(initialValue: CurrencyInput.text(fromCents: viewModel.priceCents))
        self.onSaved = onSaved
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Form {
                Section("Código de barras") {
                    HStack {
                        TextField("Opcional", text: $viewModel.barcode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            isScanning = true
                        } label: {
                            Image(systemName: "barcode.viewfinder")
                                .font(.title2)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Escanear código de barras")
                    }
                }

                Section("Nombre") {
                    TextField("Nombre del producto", text: $viewModel.name)
                }

                Section("Marca") {
                    NavigationLink {
                        BrandPickerView(selection: $viewModel.selectedBrand)
                    } label: {
                        LabeledContent("Marca") {
                            if let brand = viewModel.selectedBrand {
                                Text(brand.name)
                            } else {
                                Text("Seleccionar")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Precio") {
                    TextField("$0.00", text: $priceText)
                        .keyboardType(.numberPad)
                        .onChange(of: priceText) { _, text in
                            reformatPrice(text)
                        }
                }
            }
            .disabled(viewModel.saveState.isLoading)
            .navigationTitle(viewModel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .confirmationDialog("¿Descartar los cambios?", isPresented: $isConfirmingDiscard, titleVisibility: .hidden) {
                Button("Descartar cambios", role: .destructive) {
                    dismiss()
                }
                Button("Seguir editando", role: .cancel) {}
            }
            .alert("No se pudo guardar el producto", isPresented: errorAlertBinding) {
                Button("OK") {
                    viewModel.dismissError()
                }
            } message: {
                Text(viewModel.saveState.error ?? "")
            }
            .fullScreenCover(isPresented: $isScanning) {
                BarcodeScannerView(scannedCode: $scannedCode)
            }
            .onChange(of: scannedCode) { _, code in
                // Cancelar el escáner deja el binding en nil y no cambia el campo.
                guard let code else { return }
                viewModel.barcode = code
                scannedCode = nil
            }
        }
        .interactiveDismissDisabled(viewModel.hasChanges || viewModel.saveState.isLoading)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancelar") {
                if viewModel.hasChanges {
                    isConfirmingDiscard = true
                } else {
                    dismiss()
                }
            }
            .disabled(viewModel.saveState.isLoading)
        }

        ToolbarItem(placement: .confirmationAction) {
            if viewModel.saveState.isLoading {
                ProgressView()
            } else {
                Button("Guardar") {
                    Task {
                        guard let product = await viewModel.save() else { return }
                        onSaved(product)
                        dismiss()
                    }
                }
                .disabled(!viewModel.canSave)
            }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.saveState.error != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissError() }
            }
        )
    }

    /// Entrada tipo caja registradora: actualiza los centavos y reescribe el campo ya formateado.
    /// Si el texto excede el máximo, se conserva el valor anterior.
    ///
    /// Se reescribe un `@State` desde `.onChange` porque SwiftUI no reemplaza el texto
    /// de un `TextField` en edición cuando el `get` de un `Binding` calculado regresa otro valor.
    private func reformatPrice(_ text: String) {
        let cents = CurrencyInput.cents(from: text) ?? viewModel.priceCents
        viewModel.priceCents = cents

        let formatted = CurrencyInput.text(fromCents: cents)
        // Reasignar dispara `.onChange` otra vez, pero con el texto ya formateado no hay más cambios.
        if formatted != text {
            priceText = formatted
        }
    }
}

// MARK: - Preview

#if DEBUG
/// Responde al instante con el producto que se envía, sin tocar el servicio.
private struct PreviewProductsDataManager: ProductsDataManagerProtocol {
    func fetchProducts() async throws -> [Product] { Product.samples }

    func fetchProduct(barcode: String) async throws -> Product { Product.samples[0] }

    func createProduct(_ request: ProductRequest) async throws -> Product {
        try await Task.sleep(for: .seconds(1))
        return Product(id: 99, name: request.name, price: request.price, barcode: request.barcode,
                       brand: Brand(id: request.brandId, name: "Marca \(request.brandId)"), imageURL: nil, thumbnailURL: nil)
    }

    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product {
        try await Task.sleep(for: .seconds(1))
        return Product(id: id, name: request.name, price: request.price, barcode: request.barcode,
                       brand: Brand(id: request.brandId, name: "Marca \(request.brandId)"), imageURL: nil, thumbnailURL: nil)
    }

    func deleteProduct(id: Int) async throws {}

    func uploadImage(productId: Int, jpegData: Data) async throws -> Product {
        try await Task.sleep(for: .seconds(1))
        return Product.samples.first { $0.id == productId } ?? Product.samples[0]
    }

    func deleteImage(productId: Int) async throws {}
}

#Preview("Nuevo producto") {
    ProductFormView(mode: .create, dataManager: PreviewProductsDataManager()) { _ in }
}

#Preview("Editar producto") {
    ProductFormView(mode: .edit(Product.samples[0]), dataManager: PreviewProductsDataManager()) { _ in }
}
#endif
