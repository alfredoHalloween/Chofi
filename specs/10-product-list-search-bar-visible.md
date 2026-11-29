# SPEC 10 — Barra de búsqueda visible en el listado de productos

> **Status:** Implementado
> **Depends on:** SPEC 01, SPEC 03
> **Date:** 2026-11-28
> **Objective:** Hacer que la barra de búsqueda por nombre se vea fija en el listado de productos cuando la lista está cargada, y mostrar un estado "sin resultados" cuando el filtro no encuentra nada.

---

## Por qué esta spec

SPEC 01 pidió `.searchable` en el listado, y el filtrado funciona (lo prueban `ProductListViewModelTests`), pero la barra no se ve en la app.

La causa está en la estructura de vistas actual:

- `MainTabView` → `NavigationStack` → `ProductListView`.
- `ProductListView` → `TabView` → `content`.
- `.searchable` se aplica a la `List` dentro de `content`, es decir, dentro de una pestaña del `TabView`.

Con el `TabView` dentro del `NavigationStack`, iOS no conecta `.searchable` con la barra de navegación. En iOS 27.2 se probó aplicarlo al `TabView` (con y sin condición, envuelto en un `VStack`, con `placement` `.navigationBarDrawer`, `.toolbar` y automático) y con una pestaña `Tab(role: .search)`: en ningún caso aparece el campo de búsqueda. `.navigationTitle("Productos")` y `.toolbar` sí se ven.

La solución es la estructura que pedía SPEC 01: el `TabView` es la raíz y el `NavigationStack` va dentro de la pestaña. Así `.searchable` queda dentro del `NavigationStack` y se muestra.

## Alcance

**Dentro:**

- Reestructurar la navegación:
  - `MainTabView` → `TabView` → pestaña "Productos" (ícono `cart`) → `NavigationStack(path:)` → `ProductListView`;
  - `ProductListView` deja de tener `TabView`. Su raíz es `content`, con el `.task` y los modificadores que hoy tiene el `TabView`.
- Ocultar la barra de pestañas en `ProductDetailView` con `.toolbar(.hidden, for: .tabBar)`. Aplica a los dos caminos al detalle: tocar una fila y encontrar un producto por código de barras.
- Quitar `.searchable` de la `List` en `content`.
- Aplicar `.searchable(text:placement:prompt:)` a la raíz de `ProductListView`, junto a `.navigationTitle` y `.toolbar`:
  - `placement: .navigationBarDrawer(displayMode: .always)`: la barra queda fija y no se esconde al hacer scroll;
  - `prompt: "Buscar por nombre"`, el mismo de hoy.
- Aplicar ese `.searchable` solo cuando `viewModel.state` es `.loaded`. Mientras carga o con error, la barra no se muestra.
- Propiedad calculada `hasNoSearchResults` en `ProductListViewModel`.
- En el caso `.loaded` de `content`, si `hasNoSearchResults` es `true`, mostrar `ContentUnavailableView.search(text: viewModel.searchText)` en lugar de la lista vacía.
- Pruebas de `hasNoSearchResults` en `ChofiTests/ProductListViewModelTests.swift`.

**Fuera de alcance (para futuras specs):**

- Otras pestañas o una pestaña de búsqueda (`Tab(role: .search)`).
- Usar `path` de `MainTabView` para navegar por código. Se conserva como está.
- Estado de catálogo vacío (el servicio devuelve 0 productos con búsqueda vacía). La lista sigue quedando vacía.
- Buscar por otros campos (código de barras, marca) o en el servidor (`GET /product/search`).
- Sugerencias, historial de búsqueda o scopes.
- Cambios en `filteredProducts` o en la regla de filtrado de SPEC 01.
- Pruebas de UI.

---

## Modelo de datos

No hay estructuras nuevas. Se agrega una propiedad calculada a `ProductListViewModel`:

```swift
/// `true` cuando hay texto de búsqueda (sin contar espacios) y ningún producto cargado coincide.
var hasNoSearchResults: Bool {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    return !query.isEmpty && filteredProducts.isEmpty
}
```

- Con búsqueda vacía o solo espacios devuelve `false`, aunque no haya productos.
- No depende del estado: con `.idle`, `.loading` o `.error` y texto, `filteredProducts` está vacío y devuelve `true`, pero la vista solo la consulta en `.loaded`.

---

## Plan de implementación

1. Agregar `hasNoSearchResults` a `Chofi/Features/ProductList/ViewModels/ProductListViewModel.swift`, junto a `filteredProducts`. Pruebas nuevas en `ChofiTests/ProductListViewModelTests.swift`:
   - búsqueda vacía → `false`;
   - solo espacios → `false`;
   - "arroz" (hay coincidencia) → `false`;
   - "zzzz" (sin coincidencia) → `true`.
2. En `Chofi/Features/ProductList/Views/ProductListView.swift`:
   - quitar `.searchable` de la `List` del caso `.loaded`;
   - en el caso `.loaded`, mostrar `ContentUnavailableView.search(text: viewModel.searchText)` si `viewModel.hasNoSearchResults`, y la `List` en caso contrario.
3. En el mismo archivo, aplicar `.searchable(text: $viewModel.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar por nombre")` solo si `viewModel.state` es `.loaded`, con un `@ViewBuilder` privado (`productSearch(text:isEnabled:)`). `body` necesita `@Bindable var viewModel = viewModel` para el binding.
4. Reestructurar la navegación:
   - `Chofi/Shared/Views/MainTabView.swift`: `TabView` con una pestaña que contiene `NavigationStack(path: $path) { ProductListView() }` y `.tabItem { Label("Productos", systemImage: "cart") }`;
   - `ProductListView.swift`: quitar el `TabView` y su `.tabItem`. `content` con su `.task` pasa a ser la raíz de `body`, y conserva el resto de modificadores en el mismo orden;
   - `Chofi/Features/ProductDetail/Views/ProductDetailView.swift`: agregar `.toolbar(.hidden, for: .tabBar)`.
5. Compilar y correr en simulador. Verificar los criterios de aceptación.

Cada paso deja el proyecto compilando.

---

## Criterios de aceptación

- [x] El proyecto compila sin errores ni warnings nuevos.
- [x] Al cargar el listado se ve la barra de búsqueda bajo el título "Productos", con el texto "Buscar por nombre".
- [x] La barra sigue visible al hacer scroll hacia abajo en la lista.
- [x] Mientras carga (`ProgressView`) no se ve la barra.
- [x] En el estado de error ("No se pudieron cargar los productos") no se ve la barra.
- [x] Al pasar de error a cargado con "Reintentar", aparece la barra.
- [x] Escribir "arroz" en la barra deja solo los productos cuyo nombre contiene "arroz".
- [x] Escribir un texto sin coincidencias (p. ej. "zzzz") muestra `ContentUnavailableView.search` con ese texto.
- [x] Borrar el texto restaura la lista completa.
- [x] Escribir solo espacios muestra la lista completa, no "sin resultados".
- [x] Al tocar un producto filtrado se abre su detalle, y al volver la búsqueda conserva su texto.
- [x] En el listado se ve la barra de pestañas con la pestaña "Productos".
- [x] En el detalle (desde una fila o desde el escáner) la barra de pestañas no se ve, y reaparece al volver al listado.
- [x] Los botones de escáner y "+" siguen en la barra de navegación del listado, y "Editar" en la del detalle.
- [x] Al abrir el listado se piden los productos una sola vez.
- [x] Las pruebas de `hasNoSearchResults` y las de SPEC 01 pasan con `Cmd+U`.

---

## Decisiones tomadas y descartadas

- **Sí:** `TabView` como raíz en `MainTabView` y `NavigationStack` dentro de la pestaña, como pedía SPEC 01. Es la única estructura probada en la que `.searchable` se muestra.
- **No:** mantener el `NavigationStack` envolviendo al `TabView` (decisión inicial de esta spec, reemplazada el 2026-11-28 tras probarla en iOS 27.2). Con esa estructura, `.searchable` no aparece en ninguna colocación.
- **No:** pestaña de búsqueda con `Tab(role: .search)`. Con la estructura anterior el botón aparecía, pero sin campo de búsqueda, y además es API de iOS 18 con target 17.0.
- **No:** barra de búsqueda propia con `TextField`. Funcionaría con cualquier estructura, pero el usuario prefirió el `.searchable` nativo.
- **Sí:** ocultar la barra de pestañas en el detalle con `.toolbar(.hidden, for: .tabBar)`. El usuario lo pidió. Reemplaza el criterio de SPEC 01 "La barra de pestañas sigue visible en el detalle".
- **Sí:** el `.disabled` y el overlay de búsqueda por código quedan sobre el contenido del listado, no sobre la barra de pestañas. Con una sola pestaña no hay a dónde cambiar.
- **Sí:** `.navigationBarDrawer(displayMode: .always)`. El usuario quiere la barra siempre visible. **No:** el comportamiento nativo, que la esconde al hacer scroll.
- **Sí:** barra solo con `.loaded`, como hoy. Mientras carga o con error no hay nada que filtrar. Aplicarla con una condición recrea la vista al pasar a `.loaded`; el `.task` ya revisa `.idle` y no vuelve a pedir datos.
- **Sí:** `ContentUnavailableView.search(text:)`, la vista nativa de iOS 17. El target es iOS 17.0.
- **Sí:** la regla "sin resultados" en el ViewModel (`hasNoSearchResults`), para probarla con pruebas unitarias.
- **No:** pruebas de UI. La visibilidad de la barra se verifica a mano en simulador.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| Al recrearse la vista en `.loaded`, el `.task` vuelve a correr | El `.task` ya sale si el estado no es `.idle`. El criterio de "una sola petición" lo comprueba. |
| `.navigationDestination(item:)` del escáner y `.navigationDestination(for:)` dejan de funcionar al mover el `NavigationStack` | Siguen en `ProductListView`, que sigue siendo la raíz del `NavigationStack`. Lo comprueba el criterio del detalle desde fila y desde escáner. |
| `hasNoSearchResults` repite el `trimmingCharacters` de `filteredProducts` | Es una línea. Si cambia la regla de recorte, se cambian las dos en el mismo commit. |
