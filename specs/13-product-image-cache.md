# SPEC 13 — Caché de imágenes de producto

> **Status:** En progreso
> **Depends on:** SPEC 12
> **Date:** 2026-12-28
> **Objective:** Descargar cada imagen de producto una sola vez y mostrarla al instante al reaparecer, hasta que cambie su URL.

---

## Por qué esta spec

`AsyncImage` no conserva la imagen decodificada: al hacer scroll o volver a abrir un detalle, empieza otra vez en el placeholder. La SPEC 12 dejó la caché propia fuera de alcance; esta spec la agrega.

El servicio ya lo permite: `image_url` y `thumbnail_url` cambian `?v=<archivo>` en cada subida, y las dos rutas responden `Cache-Control: max-age=31536000, public, immutable`.

## Alcance

**Dentro:**

- `ImageCache` (`Chofi/Shared/Utils/ImageCache.swift`): memoria (`NSCache`, 50 MB de imágenes decodificadas) y disco (`URLCache` propio, 200 MB). La clave es la URL completa.
- `CachedAsyncImage` (`Chofi/Shared/Views/CachedAsyncImage.swift`): reemplaza a `AsyncImage` en `ProductRowView` y `ProductDetailView`, sin cambiar el diseño.
- Pruebas unitarias en `ChofiTests/ImageCacheTests.swift`.

**Fuera de alcance:**

- Caché del listado de productos o modo sin conexión.
- Precargar imágenes.
- Un botón para vaciar la caché.

---

## Plan de implementación

1. Crear `ImageCache` con la descarga inyectable, y sus pruebas.
2. Crear `CachedAsyncImage` y usarla en la fila y en el detalle.
3. Actualizar `CLAUDE.md`.

---

## Criterios de aceptación

- [x] El proyecto compila sin errores ni warnings nuevos.
- [x] La misma URL se descarga una sola vez, y otro `?v=` se descarga de nuevo.
- [x] Un error o datos inválidos no se guardan, y se puede reintentar.
- [x] Al cerrar y reabrir la app, las imágenes salen del disco.
- [ ] Al hacer scroll o reabrir un detalle, la imagen aparece sin pasar por el placeholder.
- [ ] Al reemplazar la imagen de un producto, el detalle y el listado muestran la nueva.
- [x] Las pruebas nuevas y las existentes pasan.

---

## Decisiones tomadas y descartadas

- **Sí:** la URL completa como clave. **No:** invalidar a mano, porque una imagen nueva siempre trae otra URL.
- **Sí:** `URLCache` propio para el disco. **No:** archivos administrados por la app; `URLCache` ya aplica el límite y las cabeceras HTTP. **No:** `URLCache.shared`, que es pequeño y se comparte con las demás peticiones.
- **Sí:** guardar en memoria la imagen decodificada. Solo con disco seguiría parpadeando el placeholder.
- **No:** una dependencia como Kingfisher o Nuke para dos vistas.
- **No:** guardar errores. La imagen se intenta cargar otra vez al reaparecer.
