//
//  View+Modals.swift
//  Chofi
//
//  Created by Alfredo García on 15/12/26.
//

import SwiftUI

/// Modales compartidos por el listado y el detalle de productos (SPEC 08 y SPEC 11).
extension View {

    /// Deshabilita la vista y le pone encima un fondo oscuro con un `ProgressView` grande.
    /// `.disabled` solo alcanza a lo que ya está en la cadena: aplícalo después de `.toolbar`
    /// si los botones de la barra también deben quedar deshabilitados.
    func loadingOverlay(isPresented: Bool) -> some View {
        disabled(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(0.2)
                            .ignoresSafeArea()
                        ProgressView()
                            .controlSize(.large)
                    }
                }
            }
    }

    /// Diálogo "¿Eliminar «{nombre}»?" con "Eliminar" (destructivo) y "Cancelar".
    /// Se muestra mientras `product` no es `nil` y lo vuelve `nil` al cerrarse.
    func deleteProductConfirmation(for product: Binding<Product?>, onConfirm: @escaping (Product) -> Void) -> some View {
        confirmationDialog(
            "¿Eliminar «\(product.wrappedValue?.name ?? "")»?",
            isPresented: Binding(
                get: { product.wrappedValue != nil },
                set: { if !$0 { product.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: product.wrappedValue
        ) { pending in
            Button("Eliminar", role: .destructive) {
                onConfirm(pending)
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    /// Alerta de error con "Reintentar" y "Cerrar". Se muestra mientras `message` no es `nil`.
    /// `onDismiss` corre siempre que la alerta se cierra, también después de "Reintentar":
    /// no debe borrar una operación que ya volvió a empezar.
    func retryAlert(
        _ title: String,
        message: String?,
        onRetry: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) -> some View {
        alert(
            title,
            isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { onDismiss() } }
            ),
            presenting: message
        ) { _ in
            Button("Reintentar", action: onRetry)
            Button("Cerrar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}
