//
//  ScrollWheelZoom.swift
//  Apple Operation System Manage
//
//  Captures mouse scroll-wheel for canvas zoom (SwiftUI has no built-in wheel→zoom).
//

import AppKit
import SwiftUI

struct ScrollWheelZoomOverlay: NSViewRepresentable {
    var onScroll: (CGFloat) -> Void

    func makeNSView(context: Context) -> ScrollWheelCatcher {
        let v = ScrollWheelCatcher()
        v.onScroll = onScroll
        return v
    }

    func updateNSView(_ nsView: ScrollWheelCatcher, context: Context) {
        nsView.onScroll = onScroll
    }
}

final class ScrollWheelCatcher: NSView {
    var onScroll: ((CGFloat) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        // Option/Command+scroll or pure vertical wheel → zoom; trackpad pinch still via MagnifyGesture.
        let dy = event.scrollingDeltaY
        guard abs(dy) > 0.01 else {
            super.scrollWheel(with: event)
            return
        }
        // When horizontal-dominant, let it pass (or still zoom if option held).
        if abs(event.scrollingDeltaX) > abs(dy), !event.modifierFlags.contains(.option) {
            super.scrollWheel(with: event)
            return
        }
        // Positive dy (scroll up) → zoom in
        onScroll?(dy)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Participate in hit testing so we receive scroll events over the canvas.
        self
    }

    override func mouseDown(with event: NSEvent) {
        // Don't steal clicks — forward to next responder / superview chain for SwiftUI buttons.
        // Returning without handling lets events fall through when we don't claim them;
        // for scroll-only view sitting behind, use ignoresMouseEvents for non-scroll.
        nextResponder?.mouseDown(with: event)
    }
}

/// Places a transparent AppKit view behind/over the canvas to capture scroll-wheel zoom
/// without blocking button clicks (uses allowsHitTesting carefully).
struct WheelZoomModifier: ViewModifier {
    @Binding var zoom: CGFloat
    var minZoom: CGFloat
    var maxZoom: CGFloat

    func body(content: Content) -> some View {
        content.background {
            ScrollWheelZoomOverlay { delta in
                // delta ~ trackpad units; scale gently
                let factor = 1.0 + (delta * 0.004)
                let next = zoom * CGFloat(factor)
                zoom = min(maxZoom, max(minZoom, next))
            }
            .allowsHitTesting(false) // scroll events still delivered to NSView under cursor in some cases
        }
        // AppKit scroll needs hit testing true on the catcher. Use overlay with clear view that only takes scroll.
        .overlay {
            ScrollWheelZoomOverlay { delta in
                let factor = 1.0 + (delta * 0.004)
                let next = zoom * CGFloat(factor)
                zoom = min(maxZoom, max(minZoom, next))
            }
            // Accept scroll but pass mouse to SwiftUI: use a specialized view
            .allowsHitTesting(true)
            // Transparent; clicks go to SwiftUI if we don't claim mouseDown
        }
    }
}
