# SPEC 11 — Eliminar un producto

> **Status:** Implementado
> **Depends on:** SPEC 03, SPEC 07, SPEC 08, SPEC 10
> **Date:** 2026-12-15
> **Objective:** Permitir eliminar un producto con `DELETE /product/{id}`, deslizando su fila en el listado o con un botón en su detalle, siempre con confirmación previa.

---

## Alcance

**Dentro:**

- Caso nuevo `ProductsEndpoint.delete(id:)` → `DELETE /product/{id}`, sin cuerpo.
- `deleteProduct(id:)` en `ProductsDataManagerProtocol` y en `ProductsDataManager`, con `client.request(_:)` de NetworkKit (la versión que no decodifica). Cualquier respuesta 2xx cuenta como éxito.
- Lógica de eliminación en `ProductListViewModel`:
  - quita el producto de `state` solo después de que el servicio responde bien;
  - expone el estado de la eliminación hecha desde el listado (en curso o fallida).
- **Listado** (`ProductListView`):
  - `.swipeActions` en cada fila con un botón "Eliminar" (ícono `trash`, color rojo);
  - alerta de confirmación con el título "¿Eliminar «{nombre}»?", el botón destructivo "Eliminar" y "Cancelar";
  - mientras se elimina, el mismo overlay de carga y `.disabled` que usa la búsqueda por código (SPEC 08);
  - si falla, alerta "No se pudo eliminar el producto" con el mensaje del error, "Reintentar" y "Cerrar". La fila sigue ahí.
- **Detalle** (`ProductDetailView`):
  - botón `Button("Eliminar producto", role: .destructive)` al final de la vista, debajo del `Spacer`;
  - la misma alerta de confirmación;
  - overlay de carga, vista deshabilitada y botón "atrás" oculto mientras se elimina;
  - si sale bien, alerta "Producto eliminado" con el mensaje "Se eliminó «{nombre}»." y el botón "Aceptar", que llama a `dismiss()` y regresa al listado;
  - si falla, la misma alerta de error con "Reintentar" y "Cerrar". El detalle se queda abierto.
  - Funciona igual si se llegó al detalle desde una fila o desde el escáner.
- Actualizar los dobles que conforman `ProductsDataManagerProtocol`:
  - `FakeProductsDataManager` (`ChofiTests/ProductListViewModelTests.swift`);
  - `FakeProductFormDataManager` (`ChofiTests/ProductFormViewModelTests.swift`);
  - `PreviewProductsDataManager` (`Chofi/Features/ProductForm/Views/ProductFormView.swift`).
- Pruebas unitarias del endpoint y de la lógica del ViewModel.

**Fuera de alcance (para futuras specs):**

- "Deshacer" o restaurar (`PATCH /product/{id}/restore`).
- Ver los productos eliminados (`GET /product/deleted`).
- Eliminar varios a la vez, o un modo de edición con `EditButton` / `.onDelete`.
- Menú contextual (mantener presionada la fila).
- Tratar el 404 de forma especial (por ejemplo, "ya estaba eliminado"). Se ve como cualquier otro error.
- Eliminar marcas.
- Pruebas de UI.

---

## Modelo de datos

No hay modelos de dominio nuevos. Cambios:

```swift
// ProductsEndpoint
case delete(id: Int)   // DELETE /product/{id}
// path: "/product/\(id)", method: .delete, body: nil

// ProductsDataManagerProtocol
func deleteProduct(id: Int) async throws
```

Estado nuevo en `ProductListViewModel.swift`, junto a `BarcodeLookupState`:

```swift
/// Estado de la eliminación iniciada desde el listado (SPEC 11).
enum ProductDeletionState: Equatable {
    case idle                                      // sin eliminación en curso ni alerta
    case deleting(Product)                         // DELETE en curso
    case failed(Product, message: String)          // el servicio respondió con error
}
```

API nueva de `ProductListViewModel`:

```swift
private(set) var deletionState: ProductDeletionState = .idle

/// Llama a DELETE y, si sale bien, quita el producto de `state` por `id`. Lanza el error del servicio.
/// La usa el detalle a través de `onDelete`.
func deleteProduct(_ product: Product) async throws

/// Flujo del listado: pasa a `.deleting`, llama a `deleteProduct(_:)` y termina en `.idle` o `.failed`.
/// Si ya hay una eliminación en curso, no hace nada.
func confirmDeletion(of product: Product) async

/// Repite la última eliminación que terminó en `.failed`.
func retryDeletion() async

func dismissDeletion()
```

- Como en SPEC 08, el producto de la última eliminación fallida se guarda aparte (`failedDeletion: Product?`). Así sobrevive a que la alerta llame a `dismissDeletion()` antes de que corra el `Task` de "Reintentar".
- El producto que espera confirmación es estado de la vista (`@State productPendingDeletion: Product?`), no del ViewModel.
- Firma nueva de `ProductDetailView`:
  ```swift
  init(product: Product,
       onProductSaved: @escaping (Product) -> Void = { _ in },
       onDelete: @escaping (Product) async throws -> Void = { _ in })
  ```
  Los dos `.navigationDestination` del listado le pasan `onDelete: viewModel.deleteProduct`.

---

## Plan de implementación

1. **Endpoint y DataManager.**
   - Agregar `.delete(id:)` a `Chofi/Features/ProductList/Services/ProductsEndpoint.swift`.
   - Agregar `deleteProduct(id:)` a `ProductsDataManager.swift`.
   - Agregar el método a los tres dobles. En `FakeProductsDataManager` va con `deleteResult: Result<Void, Error>` y `deletedIds`.
   - Prueba nueva en `ChofiTests/ProductsEndpointTests.swift`: `/product/7`, `.delete` y `body` en `nil`.
2. **ViewModel.**
   - Agregar `ProductDeletionState`, `deletionState`, `deleteProduct(_:)`, `confirmDeletion(of:)`, `retryDeletion()` y `dismissDeletion()` a `ProductListViewModel.swift`.
   - Pruebas en `ProductListViewModelTests.swift`:
     - si sale bien, el producto desaparece de `state` y de `filteredProducts`, y `deletionState` es `.idle`;
     - si falla, el producto sigue y `deletionState` es `.failed` con el mensaje;
     - `retryDeletion()` vuelve a llamar con el mismo `id`;
     - una segunda `confirmDeletion` mientras la primera está en curso (`holdsResponse`) no llama al servicio;
     - si `deleteProduct(_:)` falla, lanza el error y no cambia `state`.
3. **Listado.** En `ProductListView.swift`:
   - `.swipeActions(edge: .trailing, allowsFullSwipe: false)` con el botón "Eliminar" (`.tint(.red)`, sin `role: .destructive`). El botón asigna `productPendingDeletion`;
   - alerta de confirmación que, al confirmar, lanza `Task { await viewModel.confirmDeletion(of:) }`;
   - el overlay y `.disabled` pasan a depender de `isLookingUp || isDeleting`;
   - alerta de error con "Reintentar" (`retryDeletion()`) y "Cerrar" (`dismissDeletion()`), con el mismo patrón de `Binding` que las alertas de SPEC 08.
4. **Detalle.** En `ProductDetailView.swift`:
   - parámetro `onDelete` y botón "Eliminar producto";
   - estado local de confirmación, carga, error y éxito;
   - overlay, `.disabled` y `.navigationBarBackButtonHidden` mientras carga;
   - alerta "Producto eliminado" que llama a `dismiss()`, y alerta de error con "Reintentar" y "Cerrar".
   - Refactor de los modales que se repetían entre el listado y el detalle, sin cambiar su comportamiento. Archivo nuevo `Chofi/Shared/Views/View+Modals.swift` con tres extensiones de `View`:
     - `loadingOverlay(isPresented:)`, que junta `.disabled` y el overlay de carga. Lo usan la búsqueda por código, la eliminación desde el listado y la del detalle;
     - `deleteProductConfirmation(for:onConfirm:)`, la alerta "¿Eliminar «{nombre}»?". El detalle pasa a usar `productPendingDeletion: Product?`, como el listado;
     - `retryAlert(_:message:onRetry:onDismiss:)`, la alerta de error con "Reintentar" y "Cerrar". Reemplaza también la alerta "No se pudo buscar el producto" de SPEC 08.
   - `dismissLookup()` y `dismissDeletion()` no hacen nada si ya hay una búsqueda o eliminación en curso. Antes, esa revisión ("solo limpia si la alerta sigue vigente") estaba en los `Binding` de la vista. Hay una prueba para cada uno.
5. **Conexión.** Pasar `onDelete: viewModel.deleteProduct` en los dos `.navigationDestination` de `ProductListView`. Compilar y verificar los criterios en el simulador.

Cada paso deja el proyecto compilando.

---

## Criterios de aceptación

- [x] El proyecto compila sin errores ni warnings nuevos.
- [x] Al deslizar una fila hacia la izquierda aparece un botón rojo "Eliminar" con ícono de bote de basura.
- [x] Deslizar la fila por completo no elimina nada ni abre la alerta de confirmación.
- [x] Al tocar "Eliminar" aparece la alerta de confirmación "¿Eliminar «{nombre}»?" con "Eliminar" y "Cancelar".
- [x] "Cancelar" cierra la alerta, no llama al servicio, y la fila sigue ahí.
- [x] Al confirmar se ve el overlay de carga y el listado no responde a toques hasta que termina.
- [x] Si el servicio responde 204, la fila desaparece y el producto ya no sale al recargar la app.
- [x] Con una búsqueda activa, eliminar el único resultado muestra `ContentUnavailableView.search`.
- [x] Sin conexión, al confirmar aparece "No se pudo eliminar el producto" con el mensaje del error, y la fila sigue.
- [x] "Reintentar" en esa alerta vuelve a llamar a `DELETE` con el mismo producto. "Cerrar" la cierra sin llamar al servicio.
- [x] El detalle muestra el botón rojo "Eliminar producto" debajo del precio, al fondo de la vista.
- [x] En el detalle, "Cancelar" en la alerta de confirmación no llama al servicio.
- [x] En el detalle, mientras se elimina, se ve el overlay y no aparece el botón "atrás".
- [x] En el detalle, si sale bien, aparece "Producto eliminado". Al tocar "Aceptar" se vuelve al listado, y el producto ya no está.
- [x] Lo anterior funciona igual si se llegó al detalle desde el escáner.
- [x] En el detalle, si falla, aparece la alerta de error con "Reintentar" y "Cerrar", y el detalle se queda abierto.
- [x] Las pruebas nuevas de `ProductsEndpointTests` y `ProductListViewModelTests`, y las que ya existían, pasan con `Cmd+U`.

---

## Decisiones tomadas y descartadas

- **Sí:** `.swipeActions`, el patrón nativo de iOS. **No:** menú contextual ni modo edición con `EditButton`, que competiría con los botones de escáner y "+".
- **Sí:** `allowsFullSwipe: false` y botón con `.tint(.red)` en lugar de `role: .destructive`. Con `role: .destructive`, SwiftUI anima la fila como eliminada antes de la confirmación y del servicio.
- **Sí:** confirmación con `.alert` en los dos caminos. Evita eliminar algo con un toque accidental.
- **No:** `confirmationDialog` (decisión inicial, reemplazada el 2026-12-15 tras probar en iPad). En iPad se vuelve un popover anclado a la vista que lo presenta: en el listado sale arriba y sin "Cancelar", y en el detalle se ve vacío. La alerta sale centrada en iPhone y en iPad.
- **Sí:** quitar la fila solo cuando el servicio responde bien. **No:** eliminación optimista con rollback, porque obliga a restaurar el índice. **No:** recargar con `GET /product`, porque son dos peticiones y se vería el `ProgressView`.
- **Sí:** alerta de error con "Reintentar", igual que SPEC 08.
- **Sí:** `client.request(_:)` sin decodificar. El servicio responde 204 sin cuerpo.
- **Sí:** la lógica en `ProductListViewModel`, compartida con el detalle por medio de `onDelete`, igual que `onProductSaved`. **No:** un `ProductDetailViewModel` nuevo con su propio DataManager, que sería más código para la misma llamada.
- **Sí:** `deleteProduct(_:)` lanza el error para que el detalle maneje sus propias alertas. El flujo del listado (`confirmDeletion`) lo atrapa y lo guarda en `deletionState`.
- **Sí:** alerta "Producto eliminado" antes de regresar desde el detalle, como pidió el usuario. **No:** regresar sin avisar.
- **Sí:** extraer el overlay de carga, la confirmación de eliminar y la alerta con "Reintentar" a `View+Modals.swift`. Se repetían entre el listado y el detalle, y la alerta de SPEC 08 tenía la misma forma. **No:** dejarlos repetidos en cada vista.
- **Sí:** la revisión de "no cerrar una operación que ya volvió a empezar" vive en `dismissLookup()` y `dismissDeletion()`, no en la vista. Así `retryAlert` no necesita saber del estado, y la regla tiene pruebas unitarias.
- **Sí:** ocultar el botón "atrás" mientras se elimina desde el detalle. `.disabled` no afecta la barra de navegación.
- **No:** "Deshacer" ni restaurar. Va en otra spec, junto con `GET /product/deleted`.
- **No:** tratar el 404 como "ya eliminado". Se ve como cualquier error.
- **No:** pruebas de UI. Los gestos y las alertas se verifican a mano en el simulador.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| Con `role: .destructive` en `.swipeActions`, la fila desaparece antes de confirmar y reaparece si se cancela | Botón sin `role`, con `.tint(.red)` y `allowsFullSwipe: false`. |
| La alerta de error llama a `dismissDeletion()` antes de que corra el `Task` de "Reintentar" | `failedDeletion` se guarda aparte de `deletionState`, como `failedBarcode` en SPEC 08. |
| Al quitar el producto de `state` mientras su detalle está abierto, la ruta del `NavigationStack` todavía lo contiene | El detalle tiene su propia copia en `@State` y regresa con `dismiss()`. Lo comprueban los criterios del detalle. |
| Salir del detalle mientras se elimina deja la petición sin alerta | Se oculta el botón "atrás" mientras carga. |

---

## Lo que **no** está en esta spec

- Deshacer, restaurar o ver productos eliminados.
- Eliminar varios productos a la vez.
- Menú contextual o modo edición.
- Manejo especial del 404.
- Eliminar marcas.

Cada uno de esos, si llega, va en su propia spec.
