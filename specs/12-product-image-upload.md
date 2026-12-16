# SPEC 12 — Subir, reemplazar y quitar la imagen de un producto

> **Status:** Aprobado
> **Depends on:** SPEC 07, SPEC 11
> **Date:** 2026-12-16
> **Objective:** Permitir que desde el detalle de un producto se elija una foto de la galería o de la cámara, se suba reducida a JPEG con `PUT /products/{id}/image` y se pueda quitar con `DELETE /products/{id}/image`.

---

## Por qué esta spec

`msvc-products` (su SPEC 17) ya guarda una imagen opcional por producto como subrecurso:

- `PUT /products/{id}/image` recibe `multipart/form-data` con la parte `image`. Acepta JPEG, PNG o WebP de máximo 2 MB y responde 200 con el producto y un `image_url` nuevo.
- `DELETE /products/{id}/image` responde 204, aunque el producto no tuviera imagen.
- `image_url` vale `"/products/{id}/image?v=<archivo>"` o `null`. Cambia en cada reemplazo, así que la caché nunca muestra una imagen vieja.

La app ya decodifica `image_url` (`Product.image`) y lo muestra con `AsyncImage` en `ProductRowView` y `ProductDetailView`. Falta poder subirla. NetworkKit 1.1.0 agrega `MultipartFormData` y `Endpoint.multipartBody`, así que no hace falta armar el body a mano.

## Alcance

**Dentro:**

- Subir NetworkKit a 1.1.0 (`Package.resolved`, ya en el working tree) y actualizar `CLAUDE.md` (versión y lista de rutas).
- Casos nuevos en `ProductsEndpoint`:
  - `uploadImage(id:jpegData:)` → `PUT /products/{id}/image`, con `multipartBody` y una parte `image` (`fileName: "image.jpg"`, `mimeType: "image/jpeg"`);
  - `deleteImage(id:)` → `DELETE /products/{id}/image`, sin cuerpo.
- `uploadImage(productId:jpegData:) async throws -> Product` y `deleteImage(productId:) async throws` en `ProductsDataManagerProtocol` y `ProductsDataManager`. No se crea otro DataManager: la imagen es un subrecurso de producto.
- `ProductImageEncoder` (`Chofi/Shared/Utils/ProductImageEncoder.swift`): reduce un `UIImage` para que su lado mayor mida como máximo 1024 px y lo convierte a JPEG con calidad 0.8. Si el resultado pasa de 2 MB, prueba con 0.6 y luego con 0.4. Si aun así no cabe, devuelve `nil`.
- `Product.replacingImage(_:)`: devuelve una copia con otro `image`. La usa "Quitar imagen", porque el `DELETE` no devuelve el producto.
- `ProductImageViewModel` (`Chofi/Features/ProductDetail/ViewModels/ProductImageViewModel.swift`) con los estados de subida, eliminación, error y reintento.
- **Detalle** (`ProductDetailView`):
  - un botón redondo en la esquina inferior derecha de la imagen (ícono `plus` sin imagen, `camera` con imagen) abre un `Menu` con:
    - "Elegir de Fotos" (`photosPicker`, solo imágenes);
    - "Tomar foto" (solo si `UIImagePickerController.isSourceTypeAvailable(.camera)`);
    - "Quitar imagen", con `role: .destructive`, solo si el producto tiene imagen;
  - sin imagen, el placeholder muestra el ícono `photo` y el texto "Agregar imagen";
  - "Quitar imagen" pide confirmación con una alerta "¿Quitar la imagen?" con los botones "Quitar" (destructivo) y "Cancelar";
  - mientras se sube o se quita, se usa `loadingOverlay` (SPEC 11) y se oculta el botón "atrás";
  - si sale bien, el detalle muestra el producto nuevo y lo propaga con `onProductSaved`, de modo que el listado se actualiza con `upsert`;
  - si falla, `retryAlert` con el título "No se pudo subir la imagen" o "No se pudo quitar la imagen", `error.localizedDescription`, "Reintentar" y "Cerrar". "Reintentar" reenvía los mismos bytes.
  - Si no se pudo leer la foto elegida o no cabe en 2 MB, `retryAlert` "No se pudo subir la imagen" con el mensaje "No se pudo preparar la imagen." Sin "Reintentar" útil: reintentar repite la misma falla, así que solo se muestra "Cerrar".
- `CameraPicker` (`Chofi/Features/ProductDetail/Views/CameraPicker.swift`): un `UIViewControllerRepresentable` sobre `UIImagePickerController` con `sourceType = .camera`, presentado con `.fullScreenCover`. Cancelar cierra sin cambios.
- Texto nuevo de `NSCameraUsageDescription` (Debug y Release en `project.pbxproj`): "Chofi usa la cámara para leer códigos de barras y tomar fotos de los productos."
- Actualizar los dobles de `ProductsDataManagerProtocol`:
  - `FakeProductsDataManager` (`ChofiTests/ProductListViewModelTests.swift`);
  - `FakeProductFormDataManager` (`ChofiTests/ProductFormViewModelTests.swift`);
  - `PreviewProductsDataManager` (`ProductFormView.swift`).
- Pruebas unitarias del endpoint, del encoder, de `replacingImage` y del ViewModel.

**Fuera de alcance (para futuras specs):**

- Elegir la imagen en `ProductFormView` o al crear el producto.
- Recortar o editar la foto antes de subirla.
- Varias imágenes por producto.
- Mostrar el `{"message"}` del servicio en los errores. Hoy toda la app usa `localizedDescription`. Si se cambia, se cambia en toda la app.
- Barra de progreso de la subida.
- Ver la imagen en pantalla completa o con zoom.
- Caché propia de imágenes (se sigue usando `AsyncImage`).
- Imágenes de marcas.
- Pruebas de UI.

---

## Modelo de datos

No hay modelos de dominio nuevos. Cambios:

```swift
// ProductsEndpoint
case uploadImage(id: Int, jpegData: Data)   // PUT    /products/{id}/image (multipart, parte "image")
case deleteImage(id: Int)                   // DELETE /products/{id}/image
// path: "/products/\(id)/image"; body: nil en los dos
// multipartBody: solo en .uploadImage

// ProductsDataManagerProtocol
func uploadImage(productId: Int, jpegData: Data) async throws -> Product
func deleteImage(productId: Int) async throws     // 204, con client.request(_:) sin decodificar

// Product
func replacingImage(_ image: String?) -> Product

// ProductImageEncoder (enum sin casos)
static let maxDimension: CGFloat = 1024
static let maxBytes = 2 * 1024 * 1024
static func jpegData(from image: UIImage) -> Data?
```

Estado de `ProductImageViewModel.swift`:

```swift
/// Operación de imagen en curso o fallida (SPEC 12).
enum ProductImageState: Equatable {
    case idle
    case uploading
    case removing
    case failed(title: String, message: String, canRetry: Bool)
}

@MainActor @Observable final class ProductImageViewModel {
    private(set) var state: ProductImageState = .idle
    var isBusy: Bool { get }                      // .uploading o .removing

    init(dataManager: ProductsDataManagerProtocol = ProductsDataManager())

    /// Codifica con ProductImageEncoder y sube. Regresa el producto nuevo, o nil si falló o ya había una operación.
    func upload(_ image: UIImage, for product: Product) async -> Product?
    /// DELETE y, si sale bien, regresa product.replacingImage(nil).
    func removeImage(from product: Product) async -> Product?
    /// Repite la última operación que falló (los mismos bytes o el mismo DELETE).
    func retry() async -> Product?
    /// No hace nada si hay una operación en curso.
    func dismissError()
}
```

- Como `failedDeletion` en SPEC 11, la operación fallida (`.upload(productId, Data)` o `.remove(Product)`) se guarda aparte del `state`. Así sobrevive a que la alerta llame a `dismissError()` antes de que corra el `Task` de "Reintentar".
- `ProductDetailView` crea su `ProductImageViewModel` en `@State`. Su `init` no cambia de firma.
- El estado de la vista (selección de `PhotosPickerItem`, mostrar la cámara, confirmar "Quitar") vive en `@State`.

---

## Plan de implementación

1. **NetworkKit y endpoint.**
   - Confirmar NetworkKit 1.1.0 en `Package.resolved` y en `project.pbxproj`.
   - Agregar `.uploadImage` y `.deleteImage` a `ProductsEndpoint.swift`, con `multipartBody`.
   - Pruebas en `ProductsEndpointTests.swift`:
     - `/products/7/image` con `.put` y `.delete`, y `body` en `nil`;
     - `makeURLRequest()` de `.uploadImage` lleva `Content-Type: multipart/form-data; boundary=…`, y su body contiene `name="image"`, `filename="image.jpg"` y `Content-Type: image/jpeg`.
2. **DataManager y dobles.**
   - Agregar `uploadImage` y `deleteImage` a `ProductsDataManager.swift` y a los tres dobles. En `FakeProductsDataManager` con resultados configurables y contadores.
   - Agregar `Product.replacingImage(_:)` y una prueba en `ProductDecodingTests.swift`.
3. **Encoder.**
   - Crear `ProductImageEncoder.swift`.
   - Pruebas nuevas en `ChofiTests/ProductImageEncoderTests.swift`:
     - una imagen de 4000×3000 sale con lado mayor 1024 y proporción 4:3;
     - una de 500×500 no se agranda;
     - el resultado empieza con `FF D8 FF` y pesa 2 MB o menos.
4. **ViewModel.**
   - Crear `ProductImageViewModel.swift`.
   - Pruebas en `ChofiTests/ProductImageViewModelTests.swift`, con su propio `FakeProductsDataManager` privado:
     - si la subida sale bien, regresa el producto del servicio y `state` vuelve a `.idle`;
     - si falla, `state` es `.failed("No se pudo subir la imagen", …, canRetry: true)`;
     - `retry()` reenvía los mismos bytes al mismo `productId`;
     - si quitar sale bien, regresa el producto con `image == nil`, y si falla, `.failed("No se pudo quitar la imagen", …)`;
     - una segunda operación mientras otra está en curso (`holdsResponse`) no llama al servicio;
     - `dismissError()` no hace nada durante una operación en curso.
5. **Cámara.** Crear `CameraPicker.swift` y cambiar el texto de `NSCameraUsageDescription` en las dos configuraciones.
6. **Detalle.** En `ProductDetailView.swift`:
   - botón con `Menu` en la esquina de la imagen, y el placeholder "Agregar imagen";
   - `photosPicker`: carga `Data` con `loadTransferable` y luego `UIImage(data:)`;
   - `fullScreenCover` con `CameraPicker`;
   - alerta "¿Quitar la imagen?";
   - `loadingOverlay(isPresented: isDeleting || imageViewModel.isBusy)` y `navigationBarBackButtonHidden` con la misma condición;
   - `retryAlert` del ViewModel;
   - al obtener el producto nuevo: `product = nuevo; onProductSaved(nuevo)`.
7. **Documentación.** En `CLAUDE.md`, NetworkKit 1.1.0, la ruta real `/products` y las dos rutas de imagen. Compilar y verificar los criterios en el simulador y en un iPhone (cámara).

Cada paso deja el proyecto compilando.

---

## Criterios de aceptación

- [ ] El proyecto compila sin errores ni warnings nuevos con NetworkKit 1.1.0.
- [ ] En el detalle de un producto sin imagen se ve el placeholder con "Agregar imagen" y un botón con `plus` en la esquina. Al tocar el botón aparece un menú con "Elegir de Fotos" y "Tomar foto" (este último solo en un dispositivo con cámara), sin "Quitar imagen".
- [ ] En el simulador, el menú no muestra "Tomar foto".
- [ ] Elegir una foto de Fotos muestra el overlay de carga, oculta el botón "atrás" y, al terminar, la imagen aparece en el detalle.
- [ ] Al regresar al listado, la fila de ese producto muestra la imagen nueva sin recargar.
- [ ] Una foto HEIC de más de 2 MB del iPhone se sube bien (llega como JPEG de 2 MB o menos y lado mayor de 1024 px o menos).
- [ ] Reemplazar la imagen de un producto que ya tenía una muestra la nueva en el detalle y en el listado.
- [ ] En un iPhone, "Tomar foto" abre la cámara. "Cancelar" cierra sin cambios y "Usar foto" sube la imagen.
- [ ] Con imagen, el menú muestra "Quitar imagen". Al tocarlo aparece "¿Quitar la imagen?". "Cancelar" no llama al servicio.
- [ ] Al confirmar "Quitar", el detalle y la fila vuelven al placeholder, y al recargar la app el producto sigue sin imagen.
- [ ] Sin conexión, subir muestra "No se pudo subir la imagen" con "Reintentar" y "Cerrar". "Reintentar" con conexión sube la misma foto.
- [ ] Sin conexión, quitar muestra "No se pudo quitar la imagen" con "Reintentar" y "Cerrar".
- [ ] Editar el producto con "Editar" después de subir la imagen no la borra.
- [ ] Eliminar el producto (SPEC 11) sigue funcionando desde el detalle.
- [ ] Las pruebas nuevas (`ProductsEndpointTests`, `ProductImageEncoderTests`, `ProductImageViewModelTests`, `ProductDecodingTests`) y las existentes pasan con `Cmd+U`.

---

## Decisiones tomadas y descartadas

- **Sí:** editar la imagen desde el detalle, como subrecurso aparte de "Editar". Coincide con el servicio (`PUT /{id}/image` separado de `PUT /{id}`). **No:** un campo en `ProductFormView`, que obliga a dos llamadas al guardar y a manejar un guardado a medias. Queda fuera de alcance.
- **Sí:** un `Menu` cuya etiqueta es un botón redondo en la esquina de la imagen (cambio del 2026-12-16, tras probar en iOS 26). **No:** la imagen completa como etiqueta del `Menu`, la decisión inicial. En iOS 26 el menú se abre deformando su etiqueta: la imagen desaparece mientras el menú está abierto y se anima un bloque del tamaño del cuadro. **No:** tocar la imagen para abrir un `confirmationDialog`, por el problema de iPad de SPEC 11. **No:** otro botón en la toolbar junto a "Editar".
- **Sí:** `PhotosPicker` (no pide permiso de fotos) y la cámara con `UIImagePickerController`. SwiftUI no tiene una vista de cámara nativa, y se reutiliza el permiso `NSCameraUsageDescription` que ya existe.
- **Sí:** reducir a 1024 px y JPEG con calidad 0.8, bajando hasta 0.4. Así cabe en el límite de 2 MB y convierte HEIC, que el servicio no acepta. **No:** subir los bytes originales, que fallarían con 400 o 413.
- **Sí:** incluir "Quitar imagen", con confirmación. El endpoint ya existe y es idempotente.
- **Sí:** `Product.replacingImage(nil)` después del `DELETE`. **No:** pedir el producto otra vez, porque la app no tiene `GET /products/{id}` y sería otra petición.
- **Sí:** `ProductImageViewModel` nuevo con `ProductsDataManagerProtocol` inyectado, para probar los estados y el reintento. **No:** callbacks desde `ProductListViewModel` como en SPEC 11. Aquí hay codificación, dos operaciones y reintento con bytes, y esa lógica quedaría en `@State` sin pruebas.
- **Sí:** los métodos nuevos van en `ProductsDataManager`. **No:** un `ProductImagesDataManager`. La regla del proyecto es un DataManager por recurso, y la imagen es un subrecurso de producto.
- **Sí:** propagar el producto con el `onProductSaved` que ya existe (`upsert` en el listado). **No:** otro callback.
- **Sí:** `retryAlert` con `localizedDescription`, igual que SPEC 08 y SPEC 11. **No:** leer `{"message"}` del servicio solo en este flujo.
- **Sí:** guardar aparte la operación fallida para el reintento, como `failedDeletion` (SPEC 11).
- **Sí:** `MultipartFormData` de NetworkKit 1.1.0. **No:** armar el body a mano en la app.
- **No:** pruebas de UI. El menú, el picker y la cámara se verifican a mano.
- **Sí:** corregir en esta rama las 5 pruebas de `ProductsEndpointTests` (y los comentarios de `ProductsEndpoint`) que esperaban `/product`. El código usa `/products` desde el commit `b80c762` y fallaban antes de esta spec. Se corrigen aquí para poder cumplir el criterio de que pasen las pruebas existentes (decisión tomada al implementar el paso 1).

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| El simulador no tiene cámara y `UIImagePickerController` con `.camera` truena | "Tomar foto" solo aparece si `isSourceTypeAvailable(.camera)`. |
| Una imagen con mucho detalle sigue pesando más de 2 MB después de reducirla | Se baja la calidad hasta 0.4. Si aun así no cabe, se muestra "No se pudo preparar la imagen." sin llamar al servicio. |
| La alerta de error llama a `dismissError()` antes de que corra el `Task` de "Reintentar" | La operación fallida se guarda aparte del `state`. |
| Salir del detalle mientras se sube deja la petición sin alerta | Se oculta el botón "atrás" mientras `isBusy`. |
| `AsyncImage` muestra la imagen anterior en caché | `image_url` cambia con `?v=<archivo>` en cada subida, así que la URL es otra. |
| La foto de la cámara llega girada | `UIImage` respeta `imageOrientation`. El encoder redibuja con `UIGraphicsImageRenderer`, que la aplica. |

---

## Lo que **no** está en esta spec

- Imagen en el formulario o al crear el producto.
- Recortar o editar la foto.
- Galería de varias imágenes.
- Mensajes de error del servicio.
- Progreso de la subida, pantalla completa o zoom.
- Imágenes de marcas.

Cada uno de esos, si llega, va en su propia spec.
