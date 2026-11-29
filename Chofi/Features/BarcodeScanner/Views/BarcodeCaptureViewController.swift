//
//  BarcodeCaptureViewController.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 24/11/26.
//

import AVFoundation
import UIKit

/// Muestra la cámara y lee códigos EAN-13, EAN-8 y UPC-E dentro del recuadro guía.
final class BarcodeCaptureViewController: UIViewController {

    /// Se llama en el hilo principal con el primer código leído. Las lecturas posteriores se ignoran.
    var onCode: ((String) -> Void)?

    /// Tipos de código soportados.
    static let supportedTypes = BarcodeCaptureSession.supportedTypes

    /// Indica si la cámara trasera tiene linterna.
    static var deviceHasTorch: Bool {
        AVCaptureDevice.default(for: .video)?.hasTorch ?? false
    }

    /// Recuadro guía centrado. La vista SwiftUI dibuja el mismo rectángulo encima de la cámara.
    static func guideRect(in bounds: CGRect) -> CGRect {
        let width = min(bounds.width * 0.8, 320)
        let height = width * 0.5
        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }

    private let captureSession = BarcodeCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var hasDeliveredCode = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let previewLayer = AVCaptureVideoPreviewLayer(session: captureSession.session)
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)
        self.previewLayer = previewLayer

        captureSession.configure(delegate: self, onRunning: { [weak self] in self?.sessionDidStartRunning() })
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updateRectOfInterest()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        captureSession.start(onRunning: { [weak self] in self?.sessionDidStartRunning() })
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        captureSession.stop()
    }

    deinit {
        // Respaldo por si `viewWillDisappear` no llega: la cámara no debe quedar encendida.
        captureSession.stop()
    }

    /// Enciende o apaga la linterna. No hace nada si el dispositivo no tiene.
    func setTorch(_ isOn: Bool) {
        captureSession.setTorch(isOn)
    }

    // MARK: - Configuración

    /// La sesión ya corre y la capa ya tiene conexión: se crea el coordinador de rotación
    /// (una sola vez) y se recalcula el área de lectura.
    private func sessionDidStartRunning() {
        if rotationCoordinator == nil, let previewLayer {
            observePreviewRotation(previewLayer: previewLayer)
        }
        updateRectOfInterest()
    }

    /// Limita la lectura al recuadro guía. Solo es exacto con la sesión corriendo y la capa con tamaño.
    private func updateRectOfInterest() {
        guard let previewLayer, !view.bounds.isEmpty else { return }
        let guide = Self.guideRect(in: view.bounds)
        let rect = previewLayer.metadataOutputRectConverted(fromLayerRect: guide)
        captureSession.setRectOfInterest(rect)
    }

    // MARK: - Rotación

    /// Mantiene la imagen derecha cuando el dispositivo gira. `RotationCoordinator` calcula el ángulo
    /// a partir de la cámara y la capa; aquí solo se observa y se aplica.
    private func observePreviewRotation(previewLayer: AVCaptureVideoPreviewLayer) {
        guard let device = captureSession.device else { return }

        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.initial, .new]
        ) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor [weak self] in
                self?.applyPreviewRotation(angle)
            }
        }
    }

    private func applyPreviewRotation(_ angle: CGFloat) {
        guard
            let connection = previewLayer?.connection,
            connection.isVideoRotationAngleSupported(angle)
        else { return }
        connection.videoRotationAngle = angle
        // La conversión al área de lectura depende de la rotación de la capa.
        updateRectOfInterest()
    }
}

// MARK: - AVCaptureMetadataOutputObjectsDelegate

/// El delegate se registra en la cola `.main` (ver `BarcodeCaptureSession.configure`).
/// `MainActor.assumeIsolated` lo comprueba en tiempo de ejecución, y no depende del modo
/// de verificación de concurrencia (`@preconcurrency` avisa "has no effect" con `minimal`).
extension BarcodeCaptureViewController: AVCaptureMetadataOutputObjectsDelegate {
    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        // Se extrae el valor antes de entrar a main: `String` es Sendable, los objetos de metadata no.
        guard
            let code = metadataObjects
                .compactMap({ $0 as? AVMetadataMachineReadableCodeObject })
                .first(where: { BarcodeCaptureSession.supportedTypes.contains($0.type) })?
                .stringValue,
            !code.isEmpty
        else { return }

        MainActor.assumeIsolated {
            guard !hasDeliveredCode else { return }
            hasDeliveredCode = true
            onCode?(code)
        }
    }
}
