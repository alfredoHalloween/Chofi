# SPEC 08 — Buscar producto por código de barras

> **Status:** Aprobado
> **Depends on:** SPEC 02, SPEC 03, SPEC 07
> **Date:** 2026-11-27
> **Objective:** Escanear un código de barras desde el listado de productos, buscarlo en `GET /product/barcode/{barcode}` y abrir el detalle del producto encontrado.

---

## Alcance

**Dentro:**

- Botón `barcode.viewfinder` en la toolbar de `ProductListView`, a la izquierda del botón "+", con `accessibilityLabel` "Buscar por código de barras".
  - Solo aparece con el listado en `.loaded`, igual que "+".
- Al tocarlo, se abre `BarcodeScannerView` (SPEC 02) en `.fullScreenCover`.
- Al cerrarse el escáner con un código leído, se busca el producto en el servicio. Si se cancela, no pasa nada.
- Caso nuevo `ProductsEndpoint.byBarcode(String)`: `GET /product/barcode/{barcode}`.
- Método nuevo `fetchProduct(barcode:)` en `ProductsDataManagerProtocol` y en `ProductsDataManager`.
- Lógica de búsqueda en `ProductListViewModel`, con el estado `BarcodeLookupState`.
- Mientras se busca: `ProgressView` sobre la lista, con la interacción bloqueada.
- Producto encontrado:
  - se integra al listado con `upsert(_:)`;
  - se navega a `ProductDetailView` con `.navigationDestination(item:)`;
  - editar desde ese detalle actualiza el listado igual que hoy.
- Producto no encontrado (HTTP 404):
  - alerta "Producto no encontrado" con el mensaje "No hay ningún producto con el código {código}.";
  - botón "Escanear otro", que vuelve a abrir el escáner;
  - botón "Cerrar".
- Cualquier otro error (red, 5xx, decodificación):
  - alerta "No se pudo buscar el producto" con la descripción del error;
  - botón "Reintentar", que repite la búsqueda con el mismo código;
  - botón "Cerrar".
- Pruebas en `ProductsEndpointTests` y `ProductListViewModelTests`.

**Fuera de alcance (para futuras specs):**

- Crear un producto con el código precargado cuando no existe.
- Buscar primero en el listado local o funcionar sin red.
- Normalizar el código (UPC-A, ceros iniciales) o validar el dígito de control. Se envía tal cual lo entrega el escáner (SPEC 02).
- Escribir el código a mano para buscarlo.
- Escaneo continuo o de varios productos seguidos.
- Mostrar el código de barras en `ProductDetailView`.
- Buscar por código desde otra pantalla que no sea el listado.
- Cambios en `BarcodeScannerView`, `MainTabView`, `ProductDetailView` o `ProductFormView`.
- Corregir los warnings de deprecación de `BarcodeScanner`.

---

## Modelo de datos

No cambian `Product` ni los cuerpos del servicio. La respuesta de `GET /product/barcode/{barcode}` tiene la misma forma que un elemento de `GET /product` (SPEC 03). Si el código no existe, el servicio responde 404 `{"message":"Recurso no encontrado"}`.

Endpoint:

| Caso | Método | Ruta |
| --- | --- | --- |
| `.byBarcode(String)` | `GET` | `/product/barcode/{barcode}` |

```swift
enum ProductsEndpoint: Endpoint {
    case products                                  // GET  /product
    case create(ProductRequest)                    // POST /product
    case update(id: Int, request: ProductRequest)  // PUT  /product/{id}
    case byBarcode(String)                         // GET  /product/barcode/{barcode}
}

protocol ProductsDataManagerProtocol {
    func fetchProducts() async throws -> [Product]
    func fetchProduct(barcode: String) async throws -> Product
    func createProduct(_ request: ProductRequest) async throws -> Product
    func updateProduct(id: Int, _ request: ProductRequest) async throws -> Product
}
```

Estado de la búsqueda (en `ProductListViewModel.swift`):

```swift
enum BarcodeLookupState: Equatable {
    case idle                                      // sin búsqueda en curso ni alerta
    case searching(barcode: String)                // consulta en curso
    case notFound(barcode: String)                 // el servicio respondió 404
    case failed(barcode: String, message: String)  // cualquier otro error
}

@MainActor @Observable
final class ProductListViewModel {
    // ... lo existente de SPEC 01, 03 y 04
    private(set) var lookupState: BarcodeLookupState = .idle
    var scannedProduct: Product?                   // destino de .navigationDestination(item:)

    func lookup(barcode: String) async
    func retryLookup() async                       // repite con el barcode de .failed
    func dismissLookup()                           // vuelve a .idle
}
```

Reglas de `lookup(barcode:)`:

- Recorta espacios. Si el código queda vacío, no hace nada.
- Si ya hay una búsqueda en `.searching`, no hace nada.
- Si encuentra el producto: llama `upsert(product)`, asigna `scannedProduct = product` y vuelve a `.idle`.
- Si el error es `NetworkError.httpStatus(code: 404, _)`, pasa a `.notFound(barcode:)`.
- Con cualquier otro error, pasa a `.failed(barcode:message:)` con `error.localizedDescription`.

Convenciones:

- Nombre del icono: `barcode.viewfinder`, el mismo que en `ProductFormView`.
- La vista guarda `@State isScanning: Bool` y `@State scannedCode: String?`.
- La búsqueda se lanza en el `onDismiss` del `.fullScreenCover`, no con `onChange`. Así la navegación no choca con la animación de cierre del escáner.

---

## Plan de implementación

Cada paso registra sus archivos nuevos en `project.pbxproj`, si hay. Esta spec no crea archivos de app nuevos.

1. En `ChofiTests/ProductsEndpointTests.swift`, agregar la prueba `.byBarcode("7501000000011")`: `path == "/product/barcode/7501000000011"` y `method == .get`. Agregar el caso `byBarcode(String)` a `Chofi/Features/ProductList/Services/ProductsEndpoint.swift`, con `path`, `method == .get`, `body == nil` y su comentario. Las pruebas pasan.
2. Agregar `fetchProduct(barcode:)` a `ProductsDataManagerProtocol` y a `ProductsDataManager` (`client.request(ProductsEndpoint.byBarcode(barcode))`). Completar los dobles para que compilen:
   - `FakeProductsDataManager` en `ProductListViewModelTests` (con `barcodeResult` y `barcodeCallCount`);
   - `FakeProductFormDataManager` en `ProductFormViewModelTests` (`fatalError`, no se usa);
   - `PreviewProductsDataManager` en `ProductFormView.swift`.
3. En `ProductListViewModel.swift`, agregar `BarcodeLookupState`, `lookupState`, `scannedProduct`, `lookup(barcode:)`, `retryLookup()` y `dismissLookup()`. Pruebas en `ProductListViewModelTests`:
   - si encuentra un producto que ya estaba, `scannedProduct` es ese producto, la lista lo trae actualizado y `lookupState == .idle`;
   - si encuentra un producto que no estaba, se agrega al final de la lista;
   - un 404 deja `.notFound(barcode: "750...")` y `scannedProduct == nil`;
   - un error de transporte deja `.failed(barcode:message:)` con "Sin conexión";
   - `retryLookup()` desde `.failed` vuelve a llamar al data manager con el mismo código;
   - un código vacío o con solo espacios no llama al data manager;
   - una segunda búsqueda mientras otra está en `.searching` no llama al data manager (con `holdsResponse`);
   - `dismissLookup()` deja `.idle`.
4. En `ProductListView.swift`:
   - botón de toolbar `barcode.viewfinder`, solo en `.loaded`, que pone `isScanning = true`;
   - `.fullScreenCover(isPresented: $isScanning, onDismiss:)` con `BarcodeScannerView(scannedCode: $scannedCode)`. En `onDismiss`, si hay código, se limpia `scannedCode` y se lanza `Task { await viewModel.lookup(barcode:) }`;
   - overlay con `ProgressView` sobre un fondo atenuado mientras `lookupState` es `.searching`, con la interacción bloqueada;
   - alerta de `.notFound` con "Escanear otro" (`dismissLookup()` + `isScanning = true`) y "Cerrar" (`dismissLookup()`);
   - alerta de `.failed` con "Reintentar" (`retryLookup()`) y "Cerrar" (`dismissLookup()`);
   - `.navigationDestination(item: $viewModel.scannedProduct)` con `ProductDetailView(product:onProductSaved: viewModel.upsert)`.

   Verificar en un iPhone real contra msvc-products.

Cada paso deja el proyecto compilando.

---

## Criterios de aceptación

- [ ] El proyecto compila sin errores ni warnings nuevos fuera de `BarcodeScanner`.
- [ ] Con la lista cargada, la toolbar muestra el botón `barcode.viewfinder` a la izquierda de "+".
- [ ] Mientras la lista carga o está en error, el botón del escáner no aparece.
- [ ] Al tocar el botón, se abre el escáner a pantalla completa.
- [ ] Cancelar el escáner regresa al listado sin overlay, sin alerta y sin llamar al servicio.
- [ ] Al escanear el código de un producto existente, el servicio recibe `GET /product/barcode/{código}` con los dígitos leídos.
- [ ] Mientras se espera la respuesta, se ve un `ProgressView` sobre la lista y no se pueden tocar filas ni botones.
- [ ] Si el producto existe, se abre su `ProductDetailView` con nombre y precio correctos.
- [ ] Al volver del detalle, el listado muestra los datos del producto que devolvió el servicio.
- [ ] Editar el producto desde ese detalle actualiza su fila en el listado.
- [ ] Si el código no existe, aparece "Producto no encontrado" con el código leído, "Escanear otro" y "Cerrar".
- [ ] "Escanear otro" vuelve a abrir el escáner. "Cerrar" deja el listado sin cambios.
- [ ] Con el túnel de ngrok apagado, escanear muestra "No se pudo buscar el producto" con "Reintentar" y "Cerrar".
- [ ] "Reintentar", con el túnel ya encendido, encuentra el producto y abre el detalle.
- [ ] Las pruebas nuevas de `ProductsEndpointTests` y `ProductListViewModelTests` pasan con `Cmd+U`.
- [ ] Las pruebas existentes (`ProductDecodingTests`, `ProductFormViewModelTests`, `ProductRequestEncodingTests`, `CurrencyInputTests`, `BrandPickerViewModelTests`, `BrandDecodingTests`, `BarcodeScannerViewModelTests`) siguen pasando.
- [ ] `BarcodeScannerView`, `MainTabView`, `ProductDetailView` y `Product.swift` no cambian.

---

## Decisiones tomadas y descartadas

- **Sí:** buscar en el servicio con `GET /product/barcode/{barcode}`. Siempre trae el dato actual, aunque el producto se haya creado en otro dispositivo después de cargar la lista. Lo eligió el usuario.
- **No:** buscar solo en el listado local, ni local primero y luego servicio. El primero falla con datos viejos. El segundo suma lógica y pruebas sin una necesidad real.
- **Sí:** botón en la toolbar junto a "+". Es el patrón de iOS para acciones de la pantalla y reutiliza el icono de `ProductFormView`.
- **No:** botón flotante (no es nativo y tapa filas), ni botón junto al buscador (`.searchable` no admite botones propios).
- **Sí:** botón visible solo en `.loaded`. Es igual que "+", y `upsert` solo actúa con la lista cargada.
- **Sí:** lógica en `ProductListViewModel`. Ya tiene el data manager y `upsert`, y las pruebas viven en `ProductListViewModelTests`.
- **No:** un `BarcodeLookupViewModel` aparte. Sería un archivo y una inyección más para tres métodos.
- **Sí:** `.navigationDestination(item:)` en `ProductListView`. iOS 17 lo soporta, y no cambia `MainTabView` ni la firma de `ProductListView`.
- **No:** pasar el `NavigationPath` desde `MainTabView`.
- **Sí:** `upsert` del producto encontrado antes de navegar. El listado queda con los datos frescos.
- **Sí:** distinguir 404 del resto con `NetworkError.httpStatus(code: 404, _)`. Un código desconocido no es un fallo de red y merece un mensaje propio.
- **Sí:** alerta de no encontrado con "Escanear otro" y "Cerrar". **No:** "Crear producto" con el código precargado. Exige cambiar `ProductFormView` y va en su propia spec.
- **Sí:** overlay de carga y alerta de error con "Reintentar". **No:** navegar a un detalle en estado de carga, porque obligaría a que `ProductDetailView` maneje carga y error.
- **Sí:** lanzar la búsqueda en `onDismiss` del `.fullScreenCover`. Evita que la navegación ocurra mientras el escáner todavía se está cerrando.
- **Sí:** enviar el código sin normalizar. Se respeta la decisión de SPEC 02, y el servicio guarda el valor tal como se capturó en el formulario.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| El producto se guardó con otro formato de código (p. ej. UPC-A de 12 dígitos) y el escáner entrega 13 con `0` inicial, así que no se encuentra | Se ve la alerta "Producto no encontrado". La normalización queda fuera de alcance y va en su propia spec si aparece en la práctica. |
| Presentar el escáner desde el botón "Escanear otro" de una alerta puede ignorarse si la alerta todavía se está cerrando | Se pone `isScanning = true` en la acción del botón, después de `dismissLookup()`. Se verifica en un iPhone real. Si falla, se difiere al siguiente ciclo con `Task { @MainActor in ... }`. |
| Que `.navigationDestination(item:)` y `.navigationDestination(for: Product.self)` convivan en la misma vista | Son APIs independientes en iOS 17. El criterio de aceptación de abrir el detalle lo verifica. |
| Un 404 de ruta inexistente (servicio sin SPEC 12) se confunde con "producto no encontrado" | El servicio con SPEC 12 es requisito de SPEC 07. Con un servicio anterior, el listado ya falla antes de poder escanear. |
| Cambiar `ProductsDataManagerProtocol` rompe los dobles existentes | El paso 2 actualiza los tres dobles en el mismo paso. |
| La cámara no corre en el simulador | El flujo completo se verifica en un iPhone real. La lógica se cubre con `ProductListViewModelTests`. |

---

## Qué **no** está en esta spec

- Crear un producto desde un código no encontrado.
- Búsqueda local o sin red.
- Normalización o validación del código.
- Captura manual del código o escaneo continuo.
- Mostrar el código en el detalle.
- Escanear desde otras pantallas.
- Cambios en `BarcodeScannerView`, `MainTabView`, `ProductDetailView` o `ProductFormView` (salvo el doble de preview).

Cada uno, si se hace, va en su propia spec.
