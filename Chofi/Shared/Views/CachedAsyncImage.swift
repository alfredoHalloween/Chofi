//
//  CachedAsyncImage.swift
//  Chofi
//
//  Created by Alfredo García on 28/12/26.
//

import SwiftUI

/// Como `AsyncImage`, pero con `ImageCache`: si la imagen ya se cargó, se muestra sin pasar por el
/// placeholder (SPEC 13). Si falla, deja el placeholder y lo intenta otra vez al reaparecer.
struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    private let url: URL?
    private let content: (Image) -> Content
    private let placeholder: () -> Placeholder

    /// Última imagen cargada, con su URL para no mostrarla si `url` cambia.
    @State private var loaded: (url: URL, image: UIImage)?

    init(url: URL?,
         @ViewBuilder content: @escaping (Image) -> Content,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        // El ZStack mantiene la identidad de la vista: el paso de placeholder a imagen no reinicia `.task`.
        ZStack {
            if let image = currentImage {
                content(Image(uiImage: image))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url, let image = try? await ImageCache.shared.image(for: url), !Task.isCancelled else { return }
            loaded = (url, image)
        }
    }

    private var currentImage: UIImage? {
        guard let url else { return nil }
        if let loaded, loaded.url == url { return loaded.image }
        return ImageCache.shared.cachedImage(for: url)
    }
}
