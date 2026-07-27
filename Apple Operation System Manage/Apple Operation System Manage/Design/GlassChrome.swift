//
//  GlassChrome.swift
//  Apple Operation System Manage
//

import SwiftUI

enum GlassChrome {
    static let sidebarWidth: CGFloat = 272
    static let corner: CGFloat = 22
    static let panelPadding: CGFloat = 14
}

extension View {
    func liquidGlassSurface(
        cornerRadius: CGFloat = GlassChrome.corner,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let baseGlass = Glass.regular.tint(tint)
        let glass = interactive ? baseGlass.interactive() : baseGlass
        return glassEffect(
            glass,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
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
            // Major lines must wrap on their own period; wrapping on `step` made them
            // jump back every minor cell while panning (grid appeared to "swim").
            let mox = offset.width.truncatingRemainder(dividingBy: majorStep)
            let moy = offset.height.truncatingRemainder(dividingBy: majorStep)
            var mx = mox
            if mx > 0 { mx -= majorStep }
            while mx < size.width + majorStep {
                major.move(to: CGPoint(x: mx, y: 0))
                major.addLine(to: CGPoint(x: mx, y: size.height))
                mx += majorStep
            }
            var my = moy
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
