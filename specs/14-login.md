# SPEC 14 — Inicio de sesión

> **Status:** Aprobado
> **Depends on:** SPEC 10, SPEC 11
> **Date:** 2026-12-29
> **Objective:** Pedir usuario y contraseña de `msvc-auth` para entrar a la app, y conservar la sesión en el dispositivo hasta que se cierre o el servicio la rechace.

---

## Por qué esta spec

Hoy cualquiera que abra la app puede ver y modificar el catálogo. `msvc-auth` ya está detrás del gateway, bajo `/auth`:

| Ruta | Body | Respuesta 200 |
| --- | --- | --- |
| `POST /auth/login` | `{"username", "password"}` | sesión |
| `POST /auth/refresh` | `{"refresh_token"}` | sesión nueva |

La sesión tiene esta forma:

```json
{
  "access_token": "…",
  "refresh_token": "…",
  "token_type": "Bearer",
  "expires_in": 900,
  "user": { "id": 1, "username": "alfredo", "role": "ADMIN" }
}
```

Reglas del servicio que afectan a la app:

- El `access_token` dura 15 minutos y el `refresh_token`, 7 días.
- Cada renovación invalida el `refresh_token` anterior. Si se envía uno ya usado, el servicio revoca la sesión completa. **La app nunca debe enviar dos renovaciones a la vez.**
- Los errores llegan como `{"message"}` en español. El login responde 401 si las credenciales son incorrectas o el usuario está inactivo. Responde 429 si la cuenta está bloqueada: 15 minutos después de 5 fallos seguidos.
- `/auth/refresh` responde 401 si la sesión caducó, fue revocada o el usuario se desactivó.

**Relación con la SPEC 20 de `msvc-products`** (exigir el token en los servicios): esta spec **no basta** para desplegarla. La app todavía no envía `Authorization`, así que productos y marcas responderían 401. Antes hace falta otra spec en la app que envíe el token.

## Alcance

**Dentro:**

- **Red** (`Chofi/Features/Login/Services/`):
  - `AuthEndpoint`, con `POST /auth/login` y `POST /auth/refresh`;
  - `AuthDataManagerProtocol` y `AuthDataManager`.
- **Sesión**:
  - `Session` (`Chofi/Shared/Models/Session.swift`), con los tokens, la fecha de caducidad y el usuario;
  - `SessionStorage` y `KeychainSessionStorage` (`Chofi/Shared/Utils/KeychainSessionStorage.swift`), que la guardan en el Keychain;
  - `SessionStore` (`Chofi/Shared/State/SessionStore.swift`), la única fuente de verdad de si hay sesión. Se inyecta con `.environment`.
- **Raíz** (`RootView`, `Chofi/Shared/Views/RootView.swift`): muestra `LoginView` sin sesión y `MainTabView` con sesión. `ChofiApp` la usa en lugar de `MainTabView`.
- **Pantalla de login** (`LoginView` y `LoginViewModel`):
  - ícono `cart` de SF Symbols y el título "Abarrotes Chofi";
  - campo "Usuario" (`textContentType(.username)`, sin mayúsculas automáticas ni autocorrección);
  - campo "Contraseña" (`textContentType(.password)`), oculta por defecto, con un botón de ojo (`eye` / `eye.slash`) para mostrarla u ocultarla. Sus etiquetas de accesibilidad son "Mostrar contraseña" y "Ocultar contraseña";
  - botón "Iniciar sesión", deshabilitado si falta un campo;
  - "Siguiente" en el teclado pasa de usuario a contraseña. "Ir" en la contraseña envía el formulario;
  - durante la petición, los campos y el botón se deshabilitan y el botón muestra un `ProgressView`;
  - los errores salen en rojo debajo de los campos. Se borran al volver a intentar, y lo escrito se conserva.
- **Mensajes de error del login:**
  - 401 y 429: el `message` del servicio. Si no se puede leer, "Usuario o contraseña incorrectos" y "Cuenta bloqueada temporalmente, intenta más tarde";
  - cualquier otro error: "No se pudo iniciar sesión. Revisa tu conexión e intenta de nuevo."
- **Renovación:**
  - se intenta al arrancar y cada vez que la app pasa a primer plano, solo si al `access_token` le queda menos de 1 minuto o ya caducó;
  - ocurre en segundo plano: el catálogo se muestra de inmediato, sin pantalla de espera;
  - con 401 se borra la sesión y se vuelve al login;
  - con cualquier otro error (sin conexión, 5xx) se conserva la sesión y se intenta la próxima vez.
- **Cerrar sesión**, solo en el dispositivo:
  - en `ProductListView`, un `Menu` con el ícono `person.crop.circle` a la izquierda de la barra (accesibilidad: "Cuenta"). Muestra el nombre de usuario y "Cerrar sesión" (`role: .destructive`);
  - se ve en todos los estados del listado, también con error de carga. Se deshabilita mientras `isBusy`;
  - pide confirmación con una alerta "¿Cerrar sesión?" con "Cerrar sesión" (destructivo) y "Cancelar".
- Pruebas unitarias de endpoint, decodificación, `SessionStore` y `LoginViewModel`.
- Actualizar `CLAUDE.md`.

**Fuera de alcance (para futuras specs):**

- Enviar `Authorization: Bearer` en productos y marcas, y manejar sus 401 y 403.
- Llamar a `/auth/logout`.
- Ocultar o bloquear acciones según el rol. `ADMIN` y `CAJERO` ven lo mismo.
- Crear usuarios, cambiar o recuperar la contraseña.
- Face ID, Touch ID o código para abrir la app.
- Renovar con un temporizador mientras la app está abierta.
- Mostrar cuánto falta para que termine el bloqueo (`Retry-After`). NetworkKit no expone los headers de la respuesta.
- Pruebas de UI.

---

## Modelo de datos

```swift
// Chofi/Features/Login/Models/AuthRequests.swift
struct LoginRequest: Encodable, Equatable, Sendable {
    let username: String
    let password: String
}

struct RefreshRequest: Encodable, Equatable, Sendable {
    let refreshToken: String                 // "refresh_token"
}

// Chofi/Features/Login/Models/SessionResponse.swift
/// Respuesta de /auth/login y /auth/refresh.
struct SessionResponse: Decodable, Sendable {
    let accessToken: String                  // "access_token"
    let refreshToken: String                 // "refresh_token"
    let expiresIn: Int                       // "expires_in", en segundos
    let user: SessionUser
}

// Chofi/Shared/Models/Session.swift
struct SessionUser: Codable, Equatable, Sendable {
    let id: Int
    let username: String
    let role: String                         // "ADMIN" o "CAJERO"
}

/// Sesión que se guarda en el Keychain como JSON.
struct Session: Codable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date                      // momento de la respuesta + expiresIn
    let user: SessionUser
}
```

```swift
enum AuthEndpoint: Endpoint {
    case login(LoginRequest)                 // POST /auth/login
    case refresh(RefreshRequest)             // POST /auth/refresh
}

protocol AuthDataManagerProtocol {
    func login(username: String, password: String) async throws -> Session
    func refresh(refreshToken: String) async throws -> Session
}

protocol SessionStorage {
    func load() -> Session?
    func save(_ session: Session)
    func clear()
}

@MainActor @Observable final class SessionStore {
    private(set) var session: Session?       // se lee de storage en el init

    init(storage: SessionStorage = KeychainSessionStorage(),
         dataManager: AuthDataManagerProtocol = AuthDataManager(),
         now: @escaping () -> Date = Date.init)

    func start(_ session: Session)           // guarda y entra
    func close()                             // borra y sale
    func refreshIfNeeded() async
}

@MainActor @Observable final class LoginViewModel {
    var username = ""
    var password = ""
    private(set) var state: LoaderState<Session> = .idle
    var canSubmit: Bool { get }

    init(dataManager: AuthDataManagerProtocol = AuthDataManager())

    /// Regresa la sesión, o nil si falló o ya había una petición en curso.
    func login() async -> Session?
}
```

Convenciones:

- Keychain: `kSecClassGenericPassword`, servicio `com.chofi.catalog.Chofi.session`, cuenta `current`, accesibilidad `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
- Si lo guardado no se puede leer o decodificar, `load()` regresa `nil` y se pide login. No hay versionado.
- `username` se envía sin espacios al inicio ni al final. `password` se envía tal como se escribió.
- `canSubmit` es falso si alguno de los dos campos está vacío o solo tiene espacios, o si hay una petición en curso.
- Ni los tokens ni la contraseña se imprimen en consola.

Reglas de `refreshIfNeeded()`:

- No hace nada sin sesión, si al token le queda 1 minuto o más, o si ya hay una renovación en curso.
- Al recibir la respuesta, buena o mala, solo la aplica si `session` sigue siendo la misma que inició la renovación. Así, cerrar sesión mientras tanto no la revive, y un 401 tardío no borra una sesión nueva.

---

## Plan de implementación

El proyecto no usa carpetas sincronizadas: cada archivo nuevo se agrega a `project.pbxproj`, en su grupo y su target.

1. **Red.**
   - Crear `AuthRequests.swift`, `SessionResponse.swift`, `Session.swift`, `AuthEndpoint.swift` y `AuthDataManager.swift`.
   - Pruebas en `ChofiTests/AuthEndpointTests.swift`: ruta, método y JSON del body de los dos casos.
   - Pruebas en `ChofiTests/SessionDecodingTests.swift`: el JSON de ejemplo se decodifica, y un rol desconocido no falla.
2. **Sesión.**
   - Crear `KeychainSessionStorage.swift` y `SessionStore.swift`.
   - Pruebas en `ChofiTests/SessionStoreTests.swift`, con dobles privados de `SessionStorage` y `AuthDataManagerProtocol` y un reloj fijo:
     - el `init` recupera la sesión guardada, `start` la guarda y `close` la borra;
     - con el token vigente no se llama al servicio;
     - con el token caducado, o con menos de 1 minuto, se renueva y se guarda la sesión nueva;
     - dos llamadas simultáneas hacen una sola petición;
     - un 401 borra la sesión. Un error de transporte y un 503 la conservan;
     - cerrar sesión durante una renovación no la revive.
3. **ViewModel del login.**
   - Crear `LoginViewModel.swift`.
   - Pruebas en `ChofiTests/LoginViewModelTests.swift`: `canSubmit`, recorte del usuario, contraseña sin cambios, los mensajes de 401, 429 y error de transporte, y que un segundo envío en curso no llame al servicio.
4. **Pantalla de login.** Crear `LoginView.swift`, con previews. La app todavía abre en `MainTabView`.
5. **Cerrar sesión.**
   - Crear el `SessionStore` en `ChofiApp` con `@State` e inyectarlo con `.environment`.
   - Agregar el menú "Cuenta" y la alerta a `ProductListView`. Inyectar un `SessionStore` en las previews de `ProductListView` y `MainTabView`.
6. **Raíz.**
   - Crear `RootView.swift` y usarla en `ChofiApp`.
   - Llamar a `refreshIfNeeded()` cuando `scenePhase` sea `.active`, incluido el arranque.
7. **Documentación.** En `CLAUDE.md`:
   - el feature `Login`, `AuthEndpoint` y sus rutas;
   - `SessionStore`, el Keychain y la regla de una sola renovación a la vez;
   - la navegación, que ahora empieza en `RootView`.

Cada paso deja el proyecto compilando y la app funcionando.

---

## Criterios de aceptación

Login:

- [ ] El proyecto compila sin errores ni warnings nuevos.
- [ ] Sin sesión guardada, la app abre en el login y no se ve ningún producto.
- [ ] "Iniciar sesión" está deshabilitado si falta el usuario o la contraseña.
- [ ] Con credenciales correctas se entra al listado de productos.
- [ ] Con una contraseña incorrecta se lee "Usuario o contraseña incorrectos" debajo de los campos, y lo escrito se conserva.
- [ ] Con la cuenta bloqueada se lee "Cuenta bloqueada temporalmente, intenta más tarde".
- [ ] Sin conexión se lee "No se pudo iniciar sesión. Revisa tu conexión e intenta de nuevo."
- [ ] El botón de ojo muestra y oculta la contraseña sin borrarla.
- [ ] Tocar "Iniciar sesión" dos veces seguidas envía una sola petición.

Sesión:

- [ ] Al cerrar la app por completo y reabrirla, se entra directo a Productos.
- [ ] Al reabrir la app después de más de 15 minutos se sigue dentro, y se hace una sola petición a `/auth/refresh`.
- [ ] Al pasar a primer plano con el token vigente no se llama a `/auth/refresh`.
- [ ] Con el token caducado y sin conexión, la app sigue dentro.
- [ ] Si un `ADMIN` desactiva al usuario, la app vuelve al login en la siguiente renovación.

Cerrar sesión:

- [ ] El menú "Cuenta" muestra el nombre de usuario y "Cerrar sesión", también cuando el listado falla al cargar.
- [ ] "Cancelar" en la alerta conserva la sesión.
- [ ] Al confirmar se vuelve al login, y al reabrir la app se sigue en el login.
- [ ] Se puede entrar con otro usuario, y el menú muestra su nombre.

General:

- [ ] La búsqueda por nombre sigue visible en Productos (SPEC 10).
- [ ] Escanear, crear, editar y eliminar productos siguen funcionando.
- [ ] Las pruebas nuevas y las existentes de `ChofiTests` pasan.

---

## Decisiones tomadas y descartadas

- **Sí:** incluir `/auth/refresh`, aunque la idea inicial era usar solo el login. Sin él, la sesión sería inútil a los 15 minutos. **No:** volver a pedir la contraseña cada 15 minutos.
- **No:** `/auth/logout`. Cerrar sesión es local. A cambio, el `refresh_token` sigue vigente en el servidor hasta 7 días, aunque la app ya no lo tenga.
- **No:** enviar el token en productos y marcas. Los servicios aún no lo exigen. Va en otra spec, con el manejo de 401 y 403.
- **Sí:** Keychain. **No:** `UserDefaults`, que guarda los tokens sin cifrar. **No:** solo memoria, que obliga a entrar en cada arranque.
- **Sí:** accesibilidad `AfterFirstUnlockThisDeviceOnly`. iOS puede preparar la app con el teléfono bloqueado, y con `WhenUnlocked` la lectura fallaría y parecería que no hay sesión. `ThisDeviceOnly` evita que los tokens pasen a otro dispositivo con un respaldo.
- **Sí:** renovar al arrancar y al pasar a primer plano. **No:** un temporizador, porque hoy ninguna petición usa el token.
- **Sí:** seguir dentro si la renovación falla sin un 401. Una falla de red no debe sacar a nadie de la tienda. **No:** una pantalla de bloqueo con "Reintentar".
- **Sí:** mostrar el catálogo mientras se renueva. **No:** una pantalla de carga al arrancar, que agrega espera sin proteger nada mientras los servicios no exijan el token.
- **Sí:** los errores en el formulario y con el `message` del servicio en 401 y 429. `localizedDescription` no distingue una contraseña incorrecta de una cuenta bloqueada. El resto de la app no cambia.
- **Sí:** el menú a la izquierda de la barra. **No:** una pestaña "Cuenta", que agrega un feature para un solo botón.
- **Sí:** una alerta para confirmar el cierre. **No:** un `confirmationDialog`, por el problema en iPad de la SPEC 11.
- **Sí:** guardar `role` como `String`. La app no lo usa todavía, y un rol nuevo en el servicio no debe impedir entrar. **No:** un `enum`; llegará con la spec de permisos.
- **Sí:** `RootView` alterna entre dos vistas. Al salir se descarta `MainTabView` con todo su estado, y el `TabView` sigue siendo la raíz de su rama, como pide la SPEC 10. **No:** presentar el login en un `fullScreenCover`, que cargaría el catálogo debajo.

---

## Riesgos identificados

| Riesgo | Mitigación |
| --- | --- |
| Se despliega la SPEC 20 de `msvc-products` solo con esta spec, y la app deja de cargar productos | Se documenta arriba: antes hace falta la spec que envía el token. |
| Dos renovaciones a la vez revocan la sesión | `SessionStore` es el único que renueva, y no inicia otra si hay una en curso. |
| El servicio renueva, pero la respuesta se pierde (sin red o app suspendida). El token guardado ya no sirve | La siguiente renovación recibe 401 y se pide login. No se puede evitar desde la app. |
| Un 401 al volver a primer plano cierra un formulario con cambios sin guardar | Se acepta. Solo pasa si la sesión caducó, fue revocada o el usuario se desactivó. |
| Falla la escritura en el Keychain | La sesión sigue en memoria. En el siguiente arranque se pide login. |
| El Keychain sobrevive a desinstalar la app, y al reinstalarla se entra con la sesión anterior | Se acepta. Si pasaron más de 7 días sin renovar, el servicio responde 401 y se pide login. |

---

## Lo que **no** está en esta spec

- Envío del token en productos y marcas.
- Cierre de sesión en el servidor.
- Permisos por rol.
- Administración de usuarios y contraseñas.
- Face ID o Touch ID.
- Renovación con temporizador.

Cada uno de esos, si llega, va en su propia spec.
