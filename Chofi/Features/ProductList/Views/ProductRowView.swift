//
//  ProductRowView.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import SwiftUI

struct ProductRowView: View {
    let product: Product

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 56, height: 56)
                .overlay {
                    CachedAsyncImage(url: product.thumbnail) { image in
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: 8))
                    } placeholder: {
                        Image(systemName: "photo")
                            .foregroundColor(.secondary)
                    }
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(product.name)
                    .font(.headline)
                Text(product.brand.name)
                    .font(.caption)
            }
            Spacer()
            Text(product.formattedPrice)
                .font(.title3)
                .bold()
                .padding(8)
                .background(.red)
                .clipShape(.capsule)
        }
        .padding(.vertical, 4)
        .preferredColorScheme(.dark)
    }
}

struct ProductRowView_Previews: PreviewProvider {
    static var previews: some View {
        ProductRowView(product: Product.samples[0])
            .padding()
            .previewLayout(.sizeThatFits)
    }
}
