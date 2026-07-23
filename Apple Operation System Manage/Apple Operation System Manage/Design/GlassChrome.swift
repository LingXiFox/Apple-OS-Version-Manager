//
//  GlassChrome.swift
//  Apple Operation System Manage
//

import AppKit
import SwiftUI

enum GlassChrome {
    static let sidebarWidth: CGFloat = 272
    static let corner: CGFloat = 22
    static let panelPadding: CGFloat = 14

    /// True system vibrancy / liquid glass via NSVisualEffectView.
    @ViewBuilder
    static func panelBackground(cornerRadius: CGFloat = corner) -> some View {
        LiquidGlassBackground(cornerRadius: cornerRadius, material: .hudWindow)
    }

    @ViewBuilder
    static func chromeBackground(cornerRadius: CGFloat = corner) -> some View {
        LiquidGlassBackground(cornerRadius: cornerRadius, material: .sidebar)
    }
}

/// AppKit visual effect = real macOS translucent glass (works better than SwiftUI material alone).
struct LiquidGlassBackground: View {
    var cornerRadius: CGFloat = 22
    var material: NSVisualEffectView.Material = .hudWindow

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.clear)
            .background {
                VisualEffectView(material: material, blendingMode: .behindWindow)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.45),
                                Color.white.opacity(0.12),
                                Color.white.opacity(0.04),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.38), radius: 40, y: 16)
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
    }
}

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct InfiniteGridBackground: View {
    var offset: CGSize
    var zoom: CGFloat
    var colorScheme: ColorScheme

    var body: some View {
        Canvas { context, size in
            let step = max(8, 28 * zoom)
            let ox = offset.width.truncatingRemainder(dividingBy: step)
            let oy = offset.height.truncatingRemainder(dividingBy: step)

            var path = Path()
            var x = ox
            if x > 0 { x -= step }
            while x < size.width + step {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y = oy
            if y > 0 { y -= step }
            while y < size.height + step {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }

            let line = colorScheme == .dark
                ? Color.white.opacity(0.055)
                : Color.black.opacity(0.045)
            context.stroke(path, with: .color(line), lineWidth: 1)

            var major = Path()
            let majorStep = step * 4
            var mx = ox
            if mx > 0 { mx -= majorStep }
            while mx < size.width + majorStep {
                major.move(to: CGPoint(x: mx, y: 0))
                major.addLine(to: CGPoint(x: mx, y: size.height))
                mx += majorStep
            }
            var my = oy
            if my > 0 { my -= majorStep }
            while my < size.height + majorStep {
                major.move(to: CGPoint(x: 0, y: my))
                major.addLine(to: CGPoint(x: size.width, y: my))
                my += majorStep
            }
            context.stroke(
                major,
                with: .color(
                    colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.07)
                ),
                lineWidth: 1
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
