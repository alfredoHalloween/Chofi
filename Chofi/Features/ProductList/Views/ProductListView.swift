//
//  ProductListView.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import SwiftUI

struct ProductListView: View {
    @State private var viewModel = ProductListViewModel()
    @State private var isCreatingProduct = false
    @State private var isScanning = false
    @State private var scannedCode: String?
    /// Producto que espera confirmación en el diálogo de eliminar (SPEC 11).
    @State private var productPendingDeletion: Product?

    private var isLookingUp: Bool {
        if case .searching = viewModel.lookupState { return true }
        return false
    }

    private var isDeleting: Bool {
        if case .deleting = viewModel.deletionState { return true }
        return false
    }

    /// Búsqueda por código o eliminación en curso: se muestra el overlay y el listado no responde.
    private var isBusy: Bool {
        isLookingUp || isDeleting
    }

    private var isLoaded: Bool {
        if case .loaded = viewModel.state { return true }
        return false
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        content
        .task {
            // Solo la primera vez: al volver del detalle el .task corre de nuevo.
            guard case .idle = viewModel.state else { return }
            await viewModel.fetchProducts()
        }
        .disabled(isBusy)
        .overlay {
            if isBusy {
                ZStack {
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()
                    ProgressView()
                        .controlSize(.large)
                }
            }
        }
        .navigationTitle("Productos")
        // Va en la raíz del NavigationStack para que se muestre en la barra de navegación (SPEC 10).
        .productSearch(text: $viewModel.searchText, isEnabled: isLoaded)
        .toolbar {
            // upsert solo actúa sobre una lista cargada.
            if case .loaded = viewModel.state {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        isScanning = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Buscar por código de barras")

                    Button {
                        isCreatingProduct = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Nuevo producto")
                }
            }
        }
        .sheet(isPresented: $isCreatingProduct) {
            ProductFormView(mode: .create, onSaved: viewModel.upsert)
        }
        .fullScreenCover(isPresented: $isScanning, onDismiss: lookUpScannedCode) {
            BarcodeScannerView(scannedCode: $scannedCode)
        }
        .alert("Producto no encontrado", isPresented: isShowingNotFound, presenting: notFoundBarcode) { _ in
            Button("Escanear otro") {
                viewModel.dismissLookup()
                isScanning = true
            }
            Button("Cerrar", role: .cancel) {
                viewModel.dismissLookup()
            }
        } message: { barcode in
            Text("No hay ningún producto con el código \(barcode).")
        }
        .alert("No se pudo buscar el producto", isPresented: isShowingLookupError, presenting: lookupErrorMessage) { _ in
            Button("Reintentar") {
                Task { await viewModel.retryLookup() }
            }
            Button("Cerrar", role: .cancel) {
                viewModel.dismissLookup()
            }
        } message: { message in
            Text(message)
        }
        .confirmationDialog(
            "¿Eliminar «\(productPendingDeletion?.name ?? "")»?",
            isPresented: isConfirmingDeletion,
            titleVisibility: .visible,
            presenting: productPendingDeletion
        ) { product in
            Button("Eliminar", role: .destructive) {
                Task { await viewModel.confirmDeletion(of: product) }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("No se pudo eliminar el producto", isPresented: isShowingDeletionError, presenting: deletionErrorMessage) { _ in
            Button("Reintentar") {
                Task { await viewModel.retryDeletion() }
            }
            Button("Cerrar", role: .cancel) {
                viewModel.dismissDeletion()
            }
        } message: { message in
            Text(message)
        }
        .navigationDestination(for: Product.self) { product in
            ProductDetailView(product: product, onProductSaved: viewModel.upsert)
        }
        .navigationDestination(item: $viewModel.scannedProduct) { product in
            ProductDetailView(product: product, onProductSaved: viewModel.upsert)
        }
    }

    // MARK: - Búsqueda por código (SPEC 08)

    /// Se llama al terminar de cerrarse el escáner, para que la navegación no choque con la animación.
    private func lookUpScannedCode() {
        // Cancelar el escáner deja el binding en nil y no busca nada.
        guard let code = scannedCode else { return }
        scannedCode = nil
        Task { await viewModel.lookup(barcode: code) }
    }

    private var notFoundBarcode: String? {
        if case .notFound(let barcode) = viewModel.lookupState { return barcode }
        return nil
    }

    private var lookupErrorMessage: String? {
        if case .failed(_, let message) = viewModel.lookupState { return message }
        return nil
    }

    // El set solo limpia si la alerta sigue vigente: "Reintentar" ya pasó a .searching.
    private var isShowingNotFound: Binding<Bool> {
        Binding(
            get: { notFoundBarcode != nil },
            set: { if !$0, notFoundBarcode != nil { viewModel.dismissLookup() } }
        )
    }

    private var isShowingLookupError: Binding<Bool> {
        Binding(
            get: { lookupErrorMessage != nil },
            set: { if !$0, lookupErrorMessage != nil { viewModel.dismissLookup() } }
        )
    }

    // MARK: - Eliminación (SPEC 11)

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { productPendingDeletion != nil },
            set: { if !$0 { productPendingDeletion = nil } }
        )
    }

    private var deletionErrorMessage: String? {
        if case .failed(_, let message) = viewModel.deletionState { return message }
        return nil
    }

    // Igual que en SPEC 08: el set solo limpia si la alerta sigue vigente.
    private var isShowingDeletionError: Binding<Bool> {
        Binding(
            get: { deletionErrorMessage != nil },
            set: { if !$0, deletionErrorMessage != nil { viewModel.dismissDeletion() } }
        )
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var viewModel = viewModel

        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
        case .loaded:
            if viewModel.hasNoSearchResults {
                ContentUnavailableView.search(text: viewModel.searchText)
            } else {
                List(viewModel.filteredProducts) { product in
                    NavigationLink(value: product) {
                        ProductRowView(product: product)
                    }
                    // Sin role: .destructive, que quitaría la fila antes de confirmar (SPEC 11).
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            productPendingDeletion = product
                        } label: {
                            Label("Eliminar", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
                .listStyle(.plain)
            }
        case .error(let message):
            ContentUnavailableView {
                Label("No se pudieron cargar los productos", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Reintentar") {
                    Task {
                        await viewModel.fetchProducts()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private extension View {
    /// Aplica la búsqueda por nombre solo cuando `isEnabled` es `true`.
    @ViewBuilder
    func productSearch(text: Binding<String>, isEnabled: Bool) -> some View {
        if isEnabled {
            searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar por nombre")
        } else {
            self
        }
    }
}

struct ProductListView_Previews: PreviewProvider {
    static var previews: some View {
        ProductListView()
    }
}
