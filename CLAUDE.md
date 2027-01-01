# CLAUDE.md

Guía para Claude Code al trabajar en este repositorio.

## Proyecto

Chofi es una app iOS en SwiftUI para administrar el catálogo de productos de Abarrotes Chofi: listar y buscar productos, crearlos y editarlos, elegir su marca y buscarlos por código de barras con la cámara. Para entrar hay que iniciar sesión.

- iOS 17.0 como mínimo, Swift 5.
- Un único scheme: `Chofi`. Targets: `Chofi`, `ChofiTests` (XCTest) y `ChofiUITests`.
- Única dependencia (SPM): [NetworkKit](https://github.com/alfredoHalloween/NetworkKit) 1.1.0. Provee `Endpoint`, `HTTPMethod`, `NetworkClient`, `NetworkManager` y `MultipartFormData`.
- El código, los comentarios, los textos de la UI y las specs están en español.

## Compilar y probar

En esta Mac, `xcode-select` apunta a CommandLineTools. Antepón `DEVELOPER_DIR` a cada comando de `xcodebuild`; no cambies `xcode-select`.

```sh
# Compilar
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Chofi.xcodeproj -scheme Chofi \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# Todas las pruebas unitarias
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Chofi.xcodeproj -scheme Chofi \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test -only-testing:ChofiTests

# Una sola clase de pruebas
... test -only-testing:ChofiTests/ProductListViewModelTests
```

## Arquitectura

MVVM organizado por feature:

```
Chofi/
├── ChofiApp.swift
├── Features/<Feature>/
│   ├── Models/       estado propio del feature
│   ├── Services/     <Recurso>Endpoint + <Recurso>DataManager
│   ├── ViewModels/
│   └── Views/
└── Shared/
    ├── Formatting/   CurrencyInput
    ├── Models/       Product, Brand, ProductRequest, Product+Samples, Session
    ├── Network/      APIConfig
    ├── State/        LoaderState<T>, SessionStore
    ├── Utils/        ProductImageEncoder, ImageCache, KeychainSessionStorage, URL+ImageAssets
    └── Views/        RootView, MainTabView, CachedAsyncImage, View+Modals
```

Features: `Login`, `ProductList`, `ProductDetail`, `ProductForm`, `BrandPicker` y `BarcodeScanner`.

### Red

- **`APIConfig`** (`Chofi/Shared/Network/APIConfig.swift`) es el único lugar donde vive la URL base: `https://api.abarroteschofi.com`. Todos los endpoints la usan con `var baseURL: String { APIConfig.baseURL }`. Nunca escribas la URL directamente en un endpoint.
- **No hay headers personalizados.** El servicio ya no pasa por ngrok, así que se eliminaron `APIConfig.headers` y el header `ngrok-skip-browser-warning`. Los endpoints no implementan `headers` y usan el valor por defecto de NetworkKit. Si algún día hace falta un header común (por ejemplo, autenticación), agrégalo en `APIConfig` y no repartido entre los endpoints.
- **Endpoints**: cada uno es un `enum` que conforma `Endpoint` y define `baseURL`, `path`, `method` y `body`, o `multipartBody` si sube un archivo (los dos son excluyentes). La ruta y el método se documentan con un comentario en cada `case`:
  - `ProductsEndpoint`: `GET /products`, `POST /products`, `PUT /products/{id}`, `DELETE /products/{id}`, `GET /products/barcode/{barcode}`, `PUT /products/{id}/image` (multipart, parte `image`) y `DELETE /products/{id}/image`.
  - `BrandsEndpoint`: listado de marcas (`GET /brands`).
  - `AuthEndpoint` (`msvc-auth`, SPEC 14): `POST /auth/login` y `POST /auth/refresh`.
- **DataManagers**: hay un protocolo (`ProductsDataManagerProtocol`, `BrandsDataManagerProtocol`, `AuthDataManagerProtocol`) y una clase `final` que recibe `any NetworkClient` en el `init`, con `NetworkManager()` como valor por defecto. Cada recurso tiene un solo DataManager.
- `ProductsEndpointTests` fija las rutas contra el contrato del servicio `msvc-products`. Si cambias una ruta, actualiza esa prueba. `AuthEndpointTests` hace lo mismo con `msvc-auth`.
- **Imagen del producto** (SPEC 12): `image_url` es una ruta relativa (`/products/{id}/image?v=<archivo>`) y `Product.pic` le antepone `APIConfig.baseURL`. Cambia en cada subida, así que la caché no muestra una imagen vieja. Antes de subir, `ProductImageEncoder` reduce la foto a JPEG de 1024 px y 2 MB como máximo (límite del servicio). La subida y la eliminación viven en `ProductImageViewModel` (`Features/ProductDetail/ViewModels`).
- **Miniatura del producto**: `thumbnail_url` (`/products/{id}/thumbnail?v=<archivo>`, JPEG de 300 px como máximo) la genera `msvc-products` al subir la imagen. `ProductRowView` usa `Product.thumbnail` y `ProductDetailView` usa `Product.pic`. Las dos rutas cambian juntas: `replacingImage(_:thumbnail:)` recibe ambas.
- **Caché de imágenes** (SPEC 13): usa `CachedAsyncImage` en lugar de `AsyncImage` para las imágenes del servicio. `ImageCache` las guarda en memoria (decodificadas) y en disco (`URLCache` propio), con la URL completa como clave. No hay que invalidar nada: al cambiar `?v=`, cambia la clave. Depende de que el servicio responda `Cache-Control: immutable`.

### Sesión (SPEC 14)

- **`SessionStore`** (`Chofi/Shared/State/SessionStore.swift`) es la única fuente de verdad de si hay sesión. `ChofiApp` lo crea y lo inyecta con `.environment`. Las vistas lo leen con `@Environment(SessionStore.self)`; en las previews se usa `SessionStore.preview()`, que solo existe en `DEBUG`.
- **Una sola renovación a la vez.** El `access_token` dura 15 minutos y el `refresh_token`, 7 días. Cada renovación invalida el `refresh_token` anterior, y si el servicio recibe uno ya usado, revoca la sesión. Por eso solo `SessionStore.refreshIfNeeded()` llama a `/auth/refresh`. No lo llames desde `.task`: si se cancela a media renovación, se pierde el token nuevo.
- `RootView` llama a `refreshIfNeeded()` al arrancar y al pasar a primer plano. Solo renueva si al token le queda menos de 1 minuto. Solo un 401 cierra la sesión; con cualquier otro error se conserva.
- **`KeychainSessionStorage`** guarda la sesión como JSON en el Keychain. Nunca la guardes en `UserDefaults` ni imprimas los tokens o la contraseña.
- Cerrar sesión (menú "Cuenta" de `ProductListView`) es solo local: no llama a `/auth/logout`.
- Productos y marcas todavía no envían `Authorization`. Hace falta otra spec antes de que los servicios exijan el token.

### ViewModels

- Usan `@MainActor @Observable final class` (framework `Observation`), no `ObservableObject`.
- Reciben el DataManager por su protocolo en el `init`, con la implementación real como valor por defecto, para poder inyectar dobles en las pruebas.
- Las cargas asíncronas exponen `private(set) var state: LoaderState<T>` (`idle`, `loading`, `loaded`, `error(String)`). Si `state.isLoading` es `true`, no se lanza otra petición.
- Búsqueda por texto: subcadena, sin distinguir mayúsculas ni acentos (`[.caseInsensitive, .diacriticInsensitive]`). Si la consulta está vacía o solo tiene espacios, se devuelve todo.

### Navegación

`RootView` muestra `LoginView` sin sesión y `MainTabView` con sesión. Al salir se descarta `MainTabView` con todo su estado. También fija el estilo oscuro de toda la app con `.preferredColorScheme(.dark)`.

`MainTabView` → `TabView` → pestaña "Productos" → `NavigationStack(path:)` → `ProductListView`. El `TabView` tiene que ser la raíz de su rama para que `.searchable` se muestre (SPEC 10). `ProductDetailView` oculta la barra de pestañas con `.toolbar(.hidden, for: .tabBar)`.

## Pruebas

- Se usa XCTest en `ChofiTests/`, con un archivo por ViewModel o modelo (por ejemplo, `ProductListViewModelTests` o `ProductDecodingTests`).
- Los dobles son clases `private` dentro del archivo de pruebas que conforman el protocolo del DataManager (por ejemplo, `FakeProductsDataManager`). Devuelven un `Result` configurable y cuentan las llamadas.
- `Product.samples` (`Product+Samples.swift`) contiene datos de ejemplo para pruebas y previews.

## Flujo de specs

- Cada cambio se describe en una spec numerada en `specs/NN-slug.md` (estado, dependencias, alcance, plan, criterios de aceptación y decisiones).
- Cada spec se implementa en su propia rama, `spec-NN-slug`. Según `specs/.spec-config.yml`, `/spec-impl` crea la rama sola.
- Al terminar, el estado de la spec cambia a "Implementado" y se marcan sus criterios de aceptación.
- Las specs 03 a 08 mencionan ngrok, su header y "el túnel apagado". Esas menciones son históricas. Hoy el servicio está en `https://api.abarroteschofi.com` y no usa headers extra.
