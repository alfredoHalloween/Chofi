# SPEC 09 — Quitar los warnings del lector de código de barras

> **Status:** Aprobado
> **Depends on:** SPEC 02
> **Date:** 2026-11-28
> **Objective:** Dejar la carpeta `Features/BarcodeScanner` sin warnings de deprecación de iOS 17 y sin avisos de concurrencia con `SWIFT_STRICT_CONCURRENCY=complete`, sin cambiar el comportamiento del escáner.

---

## Alcance

**Dentro:**

- Los 6 warnings de deprecación que aparecen hoy al compilar:
  - `BarcodeCaptureViewController.swift:165`: `isVideoOrientationSupported`;
  - `BarcodeCaptureViewController.swift:170-173`: `videoOrientation`, 4 veces;
  - `BarcodeScannerView.swift:57`: `onChange(of:perform:)`.
- Reemplazar la orientación manual de la vista previa por `AVCaptureDevice.RotationCoordinator` (iOS 17) y `videoRotationAngle`.
- Cambiar `onChange` a su forma de dos parámetros.
- Los 13 avisos de concurrencia de `Features/BarcodeScanner` con `SWIFT_STRICT_CONCURRENCY=complete`:
  - `BarcodeScannerViewModel.swift:55`: `sending 'self.camera' risks causing data races`;
  - `BarcodeCaptureViewController.swift`: capturas de `AVCaptureSession` y `AVCaptureMetadataOutput` en closures `@Sendable`, acceso a `device` desde la cola, llamadas a métodos de `@MainActor` desde `sessionQueue` y desde el observer, acceso a propiedades no `Sendable` desde `deinit`, y la conformancia a `AVCaptureMetadataOutputObjectsDelegate`.
- Archivo nuevo `BarcodeCaptureSession.swift`, dueño de la sesión de cámara y su cola.
- Quitar el observer de `AVCaptureSessionDidStartRunning`. Lo reemplaza un callback de `BarcodeCaptureSession`.

**Fuera de alcance (para futuras specs):**

- Cambiar `SWIFT_STRICT_CONCURRENCY` o `SWIFT_VERSION` en `project.pbxproj`. El ajuste `complete` solo se pasa en la línea de comandos para verificar.
- Los 5 avisos de concurrencia fuera de BarcodeScanner, todos `sending 'self.dataManager'`:
  - `BrandPickerViewModel.swift:42`;
  - `ProductFormViewModel.swift:109` y `:111`;
  - `ProductListViewModel.swift:58` y `:89`.
- El aviso `appintentsmetadataprocessor: Metadata extraction skipped`. Lo genera la herramienta de build, no el código.
- Cualquier cambio visible: tipos de código, recuadro guía, linterna, textos, estados, vibración o cierre.
- Mover a Swift 6 language mode.
- Rotar la conexión de `AVCaptureMetadataOutput`. La lectura no depende de ella.

---

## Modelo de datos

No hay datos de dominio nuevos. `BarcodeScannerState` y `BarcodeScannerViewModel` conservan su API pública.

Cambio en el protocolo de autorización (en `BarcodeScannerViewModel.swift`):

```swift
protocol CameraAuthorizing: Sendable {   // antes no era Sendable
    var status: AVAuthorizationStatus { get }
    var isCameraAvailable: Bool { get }
    func requestAccess() async -> Bool
}
```

`SystemCameraAuthorizer` y `MockCameraAuthorizer` (en las pruebas) son structs con propiedades `Sendable`, así que cumplen sin cambios.

Clase nueva `Chofi/Features/BarcodeScanner/Services/BarcodeCaptureSession.swift`:

```swift
/// Dueña de la sesión de cámara. Todo el estado mutable se toca solo desde `queue`.
final class BarcodeCaptureSession: @unchecked Sendable {
    /// Solo para crear `AVCaptureVideoPreviewLayer(session:)` en el hilo principal.
    let session = AVCaptureSession()
    /// Cámara trasera. Se resuelve en `init`. Fuera de `queue` solo se lee (RotationCoordinator, hasTorch).
    let device: AVCaptureDevice?

    private let queue = DispatchQueue(label: "com.chofi.barcode-scanner.session")
    private let metadataOutput = AVCaptureMetadataOutput()

    init()

    /// Agrega entrada y salida, asigna el delegate en la cola `.main` y los tipos soportados, y arranca la sesión.
    func configure(delegate: AVCaptureMetadataOutputObjectsDelegate, onRunning: @escaping @MainActor @Sendable () -> Void)
    /// Llama `onRunning` en el hilo principal cuando `startRunning()` termina.
    func start(onRunning: @escaping @MainActor @Sendable () -> Void)
    func stop()
    func setTorch(_ isOn: Bool)
    func setRectOfInterest(_ rect: CGRect)
}
```

Cambios en `BarcodeCaptureViewController` (sigue en `@MainActor`, el aislamiento implícito de `UIViewController`):

```swift
final class BarcodeCaptureViewController: UIViewController {
    var onCode: ((String) -> Void)?
    static let supportedTypes: [AVMetadataObject.ObjectType]      // sin cambio
    static var deviceHasTorch: Bool                              // sin cambio
    static func guideRect(in bounds: CGRect) -> CGRect           // sin cambio

    private let captureSession = BarcodeCaptureSession()         // reemplaza session, sessionQueue, metadataOutput, device
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var hasDeliveredCode = false
    // se eliminan: sessionStartObserver, updatePreviewOrientation()

    func setTorch(_ isOn: Bool)                                  // delega en captureSession
}

extension BarcodeCaptureViewController: @preconcurrency AVCaptureMetadataOutputObjectsDelegate { ... }
```

Convenciones:

- Etiqueta de la cola: `com.chofi.barcode-scanner.session`, la misma de hoy.
- Ángulo de la vista previa: `rotationCoordinator.videoRotationAngleForHorizonLevelPreview`, observado por KVO con `[.initial, .new]`. Antes de asignarlo a `previewLayer.connection.videoRotationAngle`, se comprueba con `isVideoRotationAngleSupported(_:)`.
- El handler de KVO lee el ángulo (`CGFloat`) y salta al hilo principal con `Task { @MainActor [weak self] in ... }`.
- `deinit` solo llama `captureSession.stop()`. `captureSession` es `let` y `Sendable`, así que es válido desde un `deinit` no aislado. `NSKeyValueObservation` se invalida sola al liberarse.

---

## Plan de implementación

Cada paso deja el proyecto compilando y el escáner funcionando igual.

1. En `BarcodeScannerView.swift:57`, cambiar a `.onChange(of: viewModel.scannedCode) { _, code in ... }` con el mismo cuerpo. Compilar: quedan 5 warnings de deprecación.
2. En `BarcodeScannerViewModel.swift`, declarar `protocol CameraAuthorizing: Sendable`. Compilar con `SWIFT_STRICT_CONCURRENCY=complete`: desaparece el aviso de la línea 55. `BarcodeScannerViewModelTests` pasa sin cambios.
3. Crear `Chofi/Features/BarcodeScanner/Services/BarcodeCaptureSession.swift` con la API del modelo de datos. Mover ahí la lógica de `configureSession()`, el arranque y paro de la sesión, `setTorch(_:)` y la asignación de `rectOfInterest`, desde `BarcodeCaptureViewController`. Registrar el archivo en el target `Chofi` de `project.pbxproj` (grupo `BarcodeScanner/Services`). Todavía no se usa. Compila.
4. Cambiar `BarcodeCaptureViewController` para que use `BarcodeCaptureSession`:
   - `viewDidLoad`: crea la capa con `captureSession.session` y llama `captureSession.configure(delegate: self, onRunning: { [weak self] in self?.updateRectOfInterest() })`;
   - `viewWillAppear` llama `captureSession.start(onRunning:)` con el mismo callback, y `viewWillDisappear` llama `setTorch(false)` y `captureSession.stop()`;
   - `updateRectOfInterest()` calcula el rect en main y llama `captureSession.setRectOfInterest(_:)`;
   - se elimina el observer de `AVCaptureSessionDidStartRunning` y la limpieza que hacía `deinit`;
   - la conformancia queda como `@preconcurrency AVCaptureMetadataOutputObjectsDelegate`.

   Compila. Con `complete` solo quedan, en BarcodeScanner, los 5 warnings de deprecación de orientación.
5. Reemplazar `updatePreviewOrientation()` por `AVCaptureDevice.RotationCoordinator`:
   - se crea en `viewDidLoad` con `captureSession.device` y `previewLayer`, si hay dispositivo;
   - se observa `videoRotationAngleForHorizonLevelPreview` con las convenciones de arriba;
   - `viewDidLayoutSubviews` solo ajusta el `frame` de la capa y llama `updateRectOfInterest()`.

   Compilar normal y con `complete`: 0 warnings en `Features/BarcodeScanner`.
6. Verificar en un iPhone real (ver criterios de aceptación).

Comandos de verificación (prefijo de `DEVELOPER_DIR` porque `xcode-select` apunta a las CLT):

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Chofi.xcodeproj -scheme Chofi \
  -destination 'generic/platform=iOS Simulator' build 2>&1 | grep "BarcodeScanner/.*warning:"

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Chofi.xcodeproj -scheme Chofi \
  -destination 'generic/platform=iOS Simulator' SWIFT_STRICT_CONCURRENCY=complete build 2>&1 | grep "BarcodeScanner/.*warning:"
```

Los dos deben salir vacíos.

---

## Criterios de aceptación

- [ ] El build normal no muestra ningún warning en archivos de `Features/BarcodeScanner`.
- [ ] El build con `SWIFT_STRICT_CONCURRENCY=complete` no muestra ningún warning en archivos de `Features/BarcodeScanner`.
- [ ] Ningún archivo usa `videoOrientation`, `isVideoOrientationSupported` ni `onChange(of:perform:)` con un solo parámetro.
- [ ] `project.pbxproj` no cambia `SWIFT_STRICT_CONCURRENCY` ni `SWIFT_VERSION`. Solo registra `BarcodeCaptureSession.swift`.
- [ ] `BarcodeScannerViewModelTests` y el resto de las pruebas pasan con `Cmd+U`.
- [ ] En un iPhone real, en vertical: la imagen se ve derecha, un EAN-13 se lee, vibra y la pantalla se cierra sola.
- [ ] En un iPhone real, en horizontal (izquierda y derecha): la imagen se ve derecha y un código dentro del recuadro se lee.
- [ ] Un código fuera del recuadro guía no se lee, ni en vertical ni en horizontal.
- [ ] La linterna se enciende y se apaga, y se apaga al cerrar el escáner.
- [ ] Al cerrar el escáner, el indicador verde de cámara se apaga.
- [ ] El flujo de SPEC 08 (escanear desde el listado y abrir el detalle) sigue funcionando.
- [ ] En el simulador se sigue mostrando "Cámara no disponible" sin crashear.
- [ ] Ningún archivo fuera de `Features/BarcodeScanner`, `ChofiTests` y `project.pbxproj` cambia.

---

## Decisiones tomadas y descartadas

- **Sí:** `AVCaptureDevice.RotationCoordinator` para la vista previa. Es la API que Apple propone en iOS 17 y calcula el ángulo con la cámara y la capa. Lo eligió el usuario.
- **No:** traducir `interfaceOrientation` a ángulos fijos (90/0/180/270). Es más corto, pero los ángulos se escriben a mano y es fácil equivocarse en horizontal.
- **Sí:** `onChange` con dos parámetros (`_, code`). El cuerpo no cambia.
- **Sí:** incluir la concurrencia de BarcodeScanner en esta spec. Lo pidió el usuario.
- **No:** activar `SWIFT_STRICT_CONCURRENCY=complete` en el proyecto. Aparecerían 5 avisos en otras pantallas que no son de esta spec. Se verifica pasando el ajuste en la línea de comandos.
- **Sí:** extraer `BarcodeCaptureSession` (`@unchecked Sendable`), dueña de la sesión, la cola, la salida y la linterna. Es el patrón de AVCam de Apple. El aislamiento queda claro: el controlador vive en main y la sesión en su cola.
- **No:** silenciar los avisos en el mismo archivo con `@preconcurrency import AVFoundation`, `nonisolated(unsafe)` y `MainActor.assumeIsolated`. Esconde el problema en vez de resolverlo.
- **Sí:** `@preconcurrency` en la conformancia del delegate. El delegate se registra en la cola `.main`, y esa anotación agrega una comprobación en tiempo de ejecución de que así ocurre.
- **Sí:** un callback `onRunning` en vez del observer de `AVCaptureSessionDidStartRunning`. Quita el token de `NotificationCenter` que había que liberar en `deinit`.
- **Sí:** `device` como `let` resuelto en `init` de `BarcodeCaptureSession`. Así el controlador puede crear el `RotationCoordinator` en main sin cruzar aislamiento.
- **Sí:** el archivo nuevo va en `Features/BarcodeScanner/Services/`, igual que `ProductList/Services`.
- **No:** `isolated deinit`. Exige una versión de runtime mayor que iOS 17.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| `@unchecked Sendable` desactiva la verificación del compilador en `BarcodeCaptureSession` | Todo el estado mutable es `private` y solo se toca dentro de `queue`. `session` y `device` son `let`, y fuera de la cola solo se leen. |
| El handler de KVO del `RotationCoordinator` llega fuera del hilo principal | Se lee el ángulo y se aplica con `Task { @MainActor ... }`. |
| `rectOfInterest` queda mal después de rotar y deja de leer en horizontal | `viewDidLayoutSubviews` y `onRunning` lo recalculan. Lo cubre el criterio de leer en horizontal. |
| `@preconcurrency` en la conformancia crashea si el delegate llega fuera de main | El delegate se registra con `queue: .main`, igual que hoy. |
| Mover la lógica a otra clase rompe arranque, paro o linterna | El paso 4 se hace con la orientación vieja todavía en su lugar, y se verifica antes del paso 5. Los criterios de cámara apagada y linterna lo cubren. |
| La cámara no corre en el simulador | La verificación funcional se hace en un iPhone real. |

---

## Qué **no** está en esta spec

- Cambiar los ajustes de concurrencia o la versión de Swift del proyecto.
- Los avisos `sending 'self.dataManager'` de BrandPicker, ProductForm y ProductList.
- El aviso de `appintentsmetadataprocessor`.
- Cambios visibles en el escáner.
- Swift 6 language mode.

Cada uno, si se hace, va en su propia spec.
