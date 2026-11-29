//
//  BarcodeCaptureSession.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 28/11/26.
//

import AVFoundation

/// Dueña de la sesión de cámara. Todo el estado mutable se toca solo desde `queue`.
///
/// Es `@unchecked Sendable` porque AVFoundation no anota sus tipos: la seguridad la da que
/// todo lo mutable sea privado y se use dentro de `queue`. `session` y `device` son `let`
/// y, fuera de la cola, solo se leen.
final class BarcodeCaptureSession: @unchecked Sendable {

    /// Tipos de código soportados.
    static let supportedTypes: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce]

    /// Solo para crear `AVCaptureVideoPreviewLayer(session:)` en el hilo principal.
    let session = AVCaptureSession()

    /// Cámara trasera. Se resuelve en `init`. Fuera de `queue` solo se lee (RotationCoordinator, hasTorch).
    let device: AVCaptureDevice?

    private let queue = DispatchQueue(label: "com.chofi.barcode-scanner.session")
    private let metadataOutput = AVCaptureMetadataOutput()

    init() {
        device = AVCaptureDevice.default(for: .video)
    }

    /// Agrega entrada y salida, asigna el delegate en la cola `.main` y los tipos soportados, y arranca la sesión.
    func configure(
        delegate: any AVCaptureMetadataOutputObjectsDelegate & Sendable,
        onRunning: @escaping @MainActor @Sendable () -> Void
    ) {
        queue.async { [self] in
            guard
                let device,
                let input = try? AVCaptureDeviceInput(device: device)
            else { return }

            session.beginConfiguration()
            guard session.canAddInput(input), session.canAddOutput(metadataOutput) else {
                session.commitConfiguration()
                return
            }
            session.addInput(input)
            session.addOutput(metadataOutput)

            metadataOutput.setMetadataObjectsDelegate(delegate, queue: .main)
            metadataOutput.metadataObjectTypes = Self.supportedTypes.filter {
                metadataOutput.availableMetadataObjectTypes.contains($0)
            }
            session.commitConfiguration()

            // Arranca en cuanto está configurada. No depende de que SwiftUI reenvíe `viewWillAppear`
            // al controlador, porque se inserta cuando la pantalla ya está visible.
            startRunningIfNeeded(onRunning: onRunning)
        }
    }

    /// Llama `onRunning` en el hilo principal cuando `startRunning()` termina.
    func start(onRunning: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            startRunningIfNeeded(onRunning: onRunning)
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    /// Enciende o apaga la linterna. No hace nada si el dispositivo no tiene.
    func setTorch(_ isOn: Bool) {
        queue.async { [self] in
            guard let device, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = isOn ? .on : .off
                device.unlockForConfiguration()
            } catch {
                // Si no se puede bloquear el dispositivo, la linterna conserva su estado.
            }
        }
    }

    /// Limita la lectura al rectángulo dado, en coordenadas de metadata (0...1).
    func setRectOfInterest(_ rect: CGRect) {
        queue.async { [self] in
            metadataOutput.rectOfInterest = rect
        }
    }

    // MARK: - Privado

    /// Se ejecuta en `queue`. Solo avisa si la sesión quedó corriendo.
    private func startRunningIfNeeded(onRunning: @escaping @MainActor @Sendable () -> Void) {
        if !session.isRunning {
            session.startRunning()
        }
        guard session.isRunning else { return }
        Task { @MainActor in
            onRunning()
        }
    }
}
