import SwiftUI
import AppKit

// MARK: - Panels

struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 22
    var tint: Color? = nil
    var interactive = false
    @EnvironmentObject private var settings: AppSettings

    func body(content: Content) -> some View {
        let base = Glass.regular.tint(tint ?? (settings.glassTint == .none ? nil : settings.glassTint.color.opacity(0.12)))
        content
            .clipShape(.rect(cornerRadius: cornerRadius))
            .glassEffect(interactive ? base.interactive() : base, in: .rect(cornerRadius: cornerRadius))
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    /// Selected-row / chip glass, tinted with the accent colour.
    func glassChip(selected: Bool, cornerRadius: CGFloat = 9) -> some View {
        modifier(GlassChip(selected: selected, cornerRadius: cornerRadius))
    }
}

struct GlassChip: ViewModifier {
    let selected: Bool
    let cornerRadius: CGFloat
    @EnvironmentObject private var settings: AppSettings

    func body(content: Content) -> some View {
        if selected {
            content.glassEffect(.regular.tint(settings.glassTint.color.opacity(0.35)).interactive(), in: .rect(cornerRadius: cornerRadius))
        } else {
            content
        }
    }
}

/// Icon-only glass button used across toolbars.
struct GlassIconButton: View {
    let symbol: String
    var help: String = ""
    var size: CGFloat = 26
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .medium))
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(prominent ? .regular.tint(.accentColor.opacity(0.6)).interactive() : .clear.interactive(), in: .circle)
        .help(help)
    }
}

/// Small plain icon button for dense rows (inside glass panels).
struct RowIconButton: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
                .background(hover ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer()
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

struct GlassTextField: View {
    let placeholder: String
    @Binding var text: String
    var symbol: String? = nil
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.secondary).font(.system(size: 12))
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .onSubmit(onSubmit)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .glassEffect(.clear.interactive(), in: .capsule)
    }
}

// MARK: - Backdrop

/// The colourful layer behind all glass. Liquid Glass needs something to refract.
struct BackdropView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            switch settings.backdrop {
            case .glass, .clearGlass:
                WindowGlassView(style: settings.backdrop == .clearGlass ? .clear : .regular,
                                tint: windowTint)
            default:
                TimelineView(.animation(minimumInterval: 1 / 15, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    MeshGradient(width: 3, height: 3, points: points(t), colors: colors)
                        .overlay(scheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.12))
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Tint for the window glass: the chosen glass tint (or a neutral shade), at the chosen strength.
    private var windowTint: NSColor {
        let strength = settings.backdropTintStrength
        let base: NSColor = settings.glassTint == .none
            ? (scheme == .dark ? .black : .white)
            : NSColor(settings.glassTint.color)
        return base.withAlphaComponent(strength)
    }

    private func points(_ t: Double) -> [SIMD2<Float>] {
        let a = Float(sin(t / 9) * 0.12), b = Float(cos(t / 11) * 0.12), c = Float(sin(t / 13) * 0.1)
        return [
            [0, 0], [0.5 + a, 0], [1, 0],
            [0, 0.5 + b], [0.5 + c, 0.5 - a], [1, 0.5 + c],
            [0, 1], [0.5 - b, 1], [1, 1],
        ]
    }

    private var colors: [Color] {
        let dark = scheme == .dark
        switch settings.backdrop {
        case .aurora:
            return dark
                ? [.init(red: 0.07, green: 0.06, blue: 0.2), .init(red: 0.18, green: 0.08, blue: 0.36), .init(red: 0.05, green: 0.2, blue: 0.33),
                   .init(red: 0.1, green: 0.28, blue: 0.4), .init(red: 0.33, green: 0.13, blue: 0.45), .init(red: 0.05, green: 0.33, blue: 0.36),
                   .init(red: 0.06, green: 0.1, blue: 0.24), .init(red: 0.24, green: 0.1, blue: 0.3), .init(red: 0.04, green: 0.16, blue: 0.22)]
                : [.init(red: 0.78, green: 0.85, blue: 1), .init(red: 0.9, green: 0.8, blue: 1), .init(red: 0.75, green: 0.95, blue: 0.97),
                   .init(red: 0.82, green: 0.92, blue: 1), .init(red: 0.97, green: 0.84, blue: 0.95), .init(red: 0.78, green: 0.97, blue: 0.9),
                   .init(red: 0.86, green: 0.86, blue: 1), .init(red: 0.95, green: 0.88, blue: 0.95), .init(red: 0.8, green: 0.93, blue: 0.97)]
        case .ocean:
            return dark
                ? [.init(red: 0.02, green: 0.08, blue: 0.2), .init(red: 0.02, green: 0.18, blue: 0.32), .init(red: 0.0, green: 0.12, blue: 0.24),
                   .init(red: 0.03, green: 0.22, blue: 0.38), .init(red: 0.0, green: 0.3, blue: 0.42), .init(red: 0.02, green: 0.16, blue: 0.3),
                   .init(red: 0.01, green: 0.06, blue: 0.16), .init(red: 0.03, green: 0.2, blue: 0.3), .init(red: 0.0, green: 0.1, blue: 0.2)]
                : [.init(red: 0.72, green: 0.87, blue: 1), .init(red: 0.65, green: 0.92, blue: 0.97), .init(red: 0.78, green: 0.88, blue: 1),
                   .init(red: 0.6, green: 0.85, blue: 0.97), .init(red: 0.7, green: 0.95, blue: 0.95), .init(red: 0.75, green: 0.86, blue: 0.99),
                   .init(red: 0.82, green: 0.92, blue: 1), .init(red: 0.68, green: 0.9, blue: 0.95), .init(red: 0.8, green: 0.9, blue: 1)]
        case .sunset:
            return dark
                ? [.init(red: 0.2, green: 0.05, blue: 0.12), .init(red: 0.35, green: 0.1, blue: 0.1), .init(red: 0.25, green: 0.06, blue: 0.2),
                   .init(red: 0.42, green: 0.16, blue: 0.08), .init(red: 0.45, green: 0.12, blue: 0.22), .init(red: 0.3, green: 0.08, blue: 0.28),
                   .init(red: 0.16, green: 0.04, blue: 0.14), .init(red: 0.3, green: 0.1, blue: 0.18), .init(red: 0.14, green: 0.05, blue: 0.2)]
                : [.init(red: 1, green: 0.85, blue: 0.78), .init(red: 1, green: 0.78, blue: 0.7), .init(red: 1, green: 0.82, blue: 0.9),
                   .init(red: 1, green: 0.9, blue: 0.72), .init(red: 1, green: 0.8, blue: 0.85), .init(red: 0.95, green: 0.8, blue: 0.95),
                   .init(red: 1, green: 0.88, blue: 0.82), .init(red: 1, green: 0.83, blue: 0.8), .init(red: 0.95, green: 0.85, blue: 0.95)]
        case .graphite, .glass, .clearGlass:
            let g: (Double) -> Color = { v in Color(white: dark ? v : 1 - v * 0.4) }
            return [g(0.1), g(0.16), g(0.12), g(0.18), g(0.22), g(0.15), g(0.09), g(0.14), g(0.11)]
        }
    }
}

/// Full-window AppKit Liquid Glass. In a transparent window it refracts
/// whatever is behind the window (desktop, other apps).
struct WindowGlassView: NSViewRepresentable {
    let style: NSGlassEffectView.Style
    let tint: NSColor

    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.contentView = NSView()
        update(v)
        return v
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        update(nsView)
    }

    private func update(_ v: NSGlassEffectView) {
        v.style = style
        v.tintColor = tint
        v.cornerRadius = 18
        v.window?.invalidateShadow()
    }
}

/// Configures the hosting NSWindow (transparency for the see-through backdrop).
struct WindowConfigurator: NSViewRepresentable {
    let transparent: Bool

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { configure(v.window) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.isOpaque = !transparent
        window.backgroundColor = transparent ? .clear : .windowBackgroundColor
        window.hasShadow = true
        window.invalidateShadow()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.tabbingMode = .disallowed
    }
}

// MARK: - Resize handle

struct ResizeHandle: View {
    enum Axis { case horizontal, vertical }
    let axis: Axis
    @Binding var value: Double
    let range: ClosedRange<Double>
    var invert = false
    @State private var start: Double?
    @State private var hover = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: axis == .horizontal ? 8 : nil, height: axis == .vertical ? 8 : nil)
            .overlay {
                Capsule()
                    .fill(Color.primary.opacity(hover || start != nil ? 0.25 : 0))
                    .frame(width: axis == .horizontal ? 3 : 40, height: axis == .vertical ? 3 : 40)
            }
            .contentShape(.rect)
            .onHover { inside in
                hover = inside
                if inside { (axis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        if start == nil { start = value }
                        let delta = axis == .horizontal ? g.translation.width : -g.translation.height
                        value = min(range.upperBound, max(range.lowerBound, (start ?? value) + (invert ? -delta : delta)))
                    }
                    .onEnded { _ in start = nil }
            )
    }
}

// MARK: - App icon

enum AppIconRenderer {
    @MainActor
    static func image(size: CGFloat) -> NSImage {
        let renderer = ImageRenderer(content: AppIconView().frame(width: 1024, height: 1024))
        renderer.scale = size / 1024
        return renderer.nsImage ?? NSImage()
    }

    @MainActor
    static func writePNG(to url: URL) {
        let renderer = ImageRenderer(content: AppIconView().frame(width: 1024, height: 1024))
        renderer.scale = 1
        guard let cg = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.45, blue: 1), Color(red: 0.55, green: 0.3, blue: 0.95), Color(red: 0.1, green: 0.8, blue: 0.85)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(100)
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05)], startPoint: .top, endPoint: .center))
                .padding(100)
                .blendMode(.screen)
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 10)
                .padding(100)
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 360, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 20, y: 12)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.7), .clear], center: .center, startRadius: 0, endRadius: 140))
                .frame(width: 280, height: 280)
                .offset(x: -230, y: -250)
                .blendMode(.screen)
        }
        .frame(width: 1024, height: 1024)
    }
}
