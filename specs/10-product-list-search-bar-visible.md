# SPEC 10 — Barra de búsqueda visible en el listado de productos

> **Status:** Aprobado
> **Depends on:** SPEC 01, SPEC 03
> **Date:** 2026-11-28
> **Objective:** Hacer que la barra de búsqueda por nombre se vea fija en el listado de productos cuando la lista está cargada, y mostrar un estado "sin resultados" cuando el filtro no encuentra nada.

---

## Por qué esta spec

SPEC 01 pidió `.searchable` en el listado, y el filtrado funciona (lo prueban `ProductListViewModelTests`), pero la barra no se ve en la app.

La causa está en la estructura de vistas actual:

- `MainTabView` → `NavigationStack` → `ProductListView`.
- `ProductListView` → `TabView` → `content`.
- `.searchable` se aplica a la `List` dentro de `content` (`ProductListView.swift:149`), es decir, dentro de una pestaña del `TabView`.

Un `.searchable` dentro de una pestaña no llega a la barra de navegación del `NavigationStack` que envuelve al `TabView`. `.navigationTitle("Productos")` y `.toolbar` sí se ven porque están aplicados al `TabView`.

## Alcance

**Dentro:**

- Quitar `.searchable` de la `List` en `content`.
- Aplicar `.searchable(text:placement:prompt:)` al `TabView` de `ProductListView`, junto a `.navigationTitle` y `.toolbar`:
  - `placement: .navigationBarDrawer(displayMode: .always)`: la barra queda fija y no se esconde al hacer scroll;
  - `prompt: "Buscar por nombre"`, el mismo de hoy.
- Aplicar ese `.searchable` solo cuando `viewModel.state` es `.loaded`. Mientras carga o con error, la barra no se muestra.
- Propiedad calculada `hasNoSearchResults` en `ProductListViewModel`.
- En el caso `.loaded` de `content`, si `hasNoSearchResults` es `true`, mostrar `ContentUnavailableView.search(text: viewModel.searchText)` en lugar de la lista vacía.
- Pruebas de `hasNoSearchResults` en `ChofiTests/ProductListViewModelTests.swift`.

**Fuera de alcance (para futuras specs):**

- Cambiar la estructura de navegación. Se mantiene la actual: `MainTabView` → `NavigationStack` → `ProductListView` → `TabView`.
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

1. Agregar `hasNoSearchResults` a `Chofi/Features/ProductList/ViewModels/ProductListViewModel.swift`, junto a `filteredProducts`. Pruebas nuevas en `ChofiTests/ProductListViewModelTests.swift`, en la sección "Filtrado sobre lo cargado":
   - búsqueda vacía → `false`;
   - solo espacios → `false`;
   - "arroz" (hay coincidencia) → `false`;
   - "zzzz" (sin coincidencia) → `true`.
2. En `Chofi/Features/ProductList/Views/ProductListView.swift`:
   - quitar `.searchable` de la `List` del caso `.loaded`;
   - en el caso `.loaded`, mostrar `ContentUnavailableView.search(text: viewModel.searchText)` si `viewModel.hasNoSearchResults`, y la `List` en caso contrario.
3. En el mismo archivo, aplicar `.searchable(text: $viewModel.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar por nombre")` al `TabView` solo si `viewModel.state` es `.loaded`. Se hace con un modificador o un `@ViewBuilder` privado en el mismo archivo. `body` necesita `@Bindable var viewModel = viewModel` para el binding, igual que `content`.
4. Compilar y correr en simulador. Verificar los criterios de aceptación.

Cada paso deja el proyecto compilando.

---

## Criterios de aceptación

- [ ] El proyecto compila sin errores ni warnings nuevos.
- [ ] Al cargar el listado se ve la barra de búsqueda bajo el título "Productos", con el texto "Buscar por nombre".
- [ ] La barra sigue visible al hacer scroll hacia abajo en la lista.
- [ ] Mientras carga (`ProgressView`) no se ve la barra.
- [ ] En el estado de error ("No se pudieron cargar los productos") no se ve la barra.
- [ ] Al pasar de error a cargado con "Reintentar", aparece la barra.
- [ ] Escribir "arroz" en la barra deja solo los productos cuyo nombre contiene "arroz".
- [ ] Escribir un texto sin coincidencias (p. ej. "zzzz") muestra `ContentUnavailableView.search` con ese texto.
- [ ] Borrar el texto restaura la lista completa.
- [ ] Escribir solo espacios muestra la lista completa, no "sin resultados".
- [ ] Al tocar un producto filtrado se abre su detalle, y al volver la búsqueda conserva su texto.
- [ ] Los botones de escáner y "+" siguen en la barra de navegación.
- [ ] Al abrir el listado se piden los productos una sola vez (el `TabView` se recrea al pasar a `.loaded`, y el `.task` no vuelve a pedir).
- [ ] Las pruebas de `hasNoSearchResults` y las de SPEC 01 pasan con `Cmd+U`.

---

## Decisiones tomadas y descartadas

- **Sí:** mover `.searchable` al `TabView`. Es el cambio más chico que pone la barra en la barra de navegación del `NavigationStack` de `MainTabView`, sin tocar la estructura de navegación.
- **Sí:** la estructura de navegación actual (`NavigationStack` envolviendo al `TabView`) es la definitiva. Reemplaza la decisión de SPEC 01 de poner un `NavigationStack` dentro de cada pestaña. Que la barra de pestañas se esconda al hacer push al detalle es el comportamiento aceptado.
- **Sí:** `.navigationBarDrawer(displayMode: .always)`. El usuario quiere la barra siempre visible. **No:** el comportamiento nativo, que la esconde al hacer scroll.
- **Sí:** barra solo con `.loaded`, como hoy. Mientras carga o con error no hay nada que filtrar.
- **Sí:** aplicar `.searchable` con una condición, aunque eso recrea el `TabView` al pasar a `.loaded`. El `.task` ya revisa `.idle` y no vuelve a pedir datos. **No:** aplicarlo siempre, porque la barra saldría durante la carga y el error.
- **Sí:** `ContentUnavailableView.search(text:)`, la vista nativa de iOS 17. El target es iOS 17.0.
- **Sí:** la regla "sin resultados" en el ViewModel (`hasNoSearchResults`), para probarla con pruebas unitarias.
- **No:** pruebas de UI. La visibilidad de la barra se verifica a mano en simulador.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| Al recrearse el `TabView` en `.loaded`, el `.task` vuelve a correr | El `.task` ya sale si el estado no es `.idle`. El criterio de "una sola petición" lo comprueba. |
| Con el `TabView` dentro del `NavigationStack`, `.searchable` podría seguir sin verse en alguna versión de iOS | Se verifica en simulador sin cambiar la estructura de navegación. Si no se ve, se revisa la colocación de `.searchable` sobre el `TabView`. |
| `hasNoSearchResults` repite el `trimmingCharacters` de `filteredProducts` | Es una línea. Si cambia la regla de recorte, se cambian las dos en el mismo commit. |
