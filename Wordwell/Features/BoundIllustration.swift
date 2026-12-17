import SwiftUI
import WordwellDesign
import WordwellDomain

struct BoundIllustration: View {
    let binding: IllustrationBinding
    let framed: Bool

    private let premium = PremiumAccess.shared

    init(binding: IllustrationBinding, framed: Bool = false) {
        self.binding = binding
        self.framed = framed
    }

    var isUnlocked: Bool {
        premium.isPremium || FreeTier.isIllustrationFree(tags: binding.tags)
    }

    var body: some View {
        if isUnlocked {
            if framed && binding.style == .monochromeLineArt {
                artwork
                    .padding(10)
                    .background(WordwellColor.parchment, in: .rect(cornerRadius: WordwellLayout.cardRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: WordwellLayout.cardRadius)
                            .strokeBorder(WordwellColor.plateBorder, lineWidth: 1)
                    }
                    .environment(\.colorScheme, .light)
            } else {
                artwork
            }
        } else {
            locked
        }
    }

    private var artwork: some View {
        WordwellSVGImage(assetName: binding.assetName,
                         isLineArt: binding.style == .monochromeLineArt,
                         altText: binding.altText, isDecorative: binding.isDecorative)
    }

    /// Same footprint as the flat-colour plate (340×200); small thumbnails just show the lock.
    private var locked: some View {
        ViewThatFits {
            Button { premium.showPaywall() } label: {
                VStack(spacing: 6) {
                    Image(systemName: "lock")
                    WordwellBodyText("B1+ illustration · Premium", secondary: true)
                }
                .frame(minWidth: 220, maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Verbalex Premium")
            Image(systemName: "lock")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Premium illustration")
        }
        .foregroundStyle(WordwellColor.mutedIcon)
        .aspectRatio(340 / 200, contentMode: .fit)
        .overlay {
            RoundedRectangle(cornerRadius: WordwellLayout.cardRadius)
                .strokeBorder(WordwellColor.border, lineWidth: 1)
        }
    }
}
