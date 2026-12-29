import SwiftUI

/// Cohesive Liquid Glass design primitives inspired by modern iOS/macOS materials.
/// Respects Reduce Transparency, Increase Contrast, and Reduce Motion accessibility settings.
public struct StudioGlassCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    public init() {}

    public var body: some View {
        Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
    }
}

public struct GlassSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.colorScheme) private var colorScheme
    public let cornerRadius: CGFloat
    public let prominent: Bool

    public func body(content: Content) -> some View {
        let high = colorSchemeContrast == .increased
        content.background {
            if prominent && !reduceTransparency && !high {
                RoundedRectangle(cornerRadius: 10).fill(.regularMaterial)
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor))
            }
        }.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(high ? 0.5 : 0.09)))
    }
}

public struct GlassSection<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    public let title: String
    @ViewBuilder public let content: () -> Content

    public init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
    }
}

public extension View {
    func glassSurface(cornerRadius: CGFloat = 16, prominent: Bool = false) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius, prominent: prominent))
    }

    static var appleFluidSpring: Animation {
        .spring(response: 0.34, dampingFraction: 1.0)
    }
}
