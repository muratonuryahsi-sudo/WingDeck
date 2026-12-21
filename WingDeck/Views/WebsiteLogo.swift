import SwiftUI

struct WebsiteLogo: View {
    let site: DeckWebsite
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        let inset: CGFloat = switch site.host {
        case "www.netflix.com", "www.instagram.com", "www.disneyplus.com", "www.linkedin.com": 0
        case "www.youtube.com", "www.ebay.de", "www.primevideo.com": 0.11
        default: 0.15
        }
        Image(site.assetName)
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .padding(size * inset)
            .frame(width: size, height: size)
            .background(.white, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.06), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}
