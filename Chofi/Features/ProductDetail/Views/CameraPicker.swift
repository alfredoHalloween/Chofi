//
//  CameraPicker.swift
//  Chofi
//
//  Created by Alfredo García on 16/12/26.
//

import SwiftUI
import UIKit

/// Toma una foto con la cámara para la imagen del producto (SPEC 12).
///
/// SwiftUI no tiene una vista de cámara, así que envuelve `UIImagePickerController` con `sourceType = .camera`.
/// Se presenta con `.fullScreenCover` y solo si `UIImagePickerController.isSourceTypeAvailable(.camera)`:
/// en el simulador no hay cámara y el controlador truena.
/// "Usar foto" llama a `onImagePicked` y cierra; "Cancelar" solo cierra.
struct CameraPicker: UIViewControllerRepresentable {
    let onImagePicked: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImagePicked(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
