import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

@MainActor
final class RightClickHitDispatcher {
    static let shared = RightClickHitDispatcher()

    let anchors = NSHashTable<RightClickAnchorView>.weakObjects()
    var monitor: Any?

    init() {}

    func register(_ view: RightClickAnchorView) {
        if !anchors.contains(view) {
            anchors.add(view)
        }
        installMonitorIfNeeded()
    }

    func unregister(_ view: RightClickAnchorView) {
        anchors.remove(view)
        if anchors.allObjects.isEmpty, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            MainActor.assumeIsolated {
                Self.shared.handle(event: event)
            }
            return event
        }
    }

    func handle(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isRightClick = event.type == .rightMouseDown
        let isCtrlClick = event.type == .leftMouseDown
            && flags.contains(.control)
            && !flags.contains(.command)
        guard isRightClick || isCtrlClick else { return }
        guard let eventWindow = event.window, eventWindow.attachedSheet == nil else { return }

        for anchor in anchors.allObjects {
            guard anchor.window === eventWindow, !anchor.isHiddenOrHasHiddenAncestor else {
                continue
            }
            let localPoint = anchor.convert(event.locationInWindow, from: nil)
            if anchor.visibleRect.contains(localPoint) {
                anchor.onRightClick?()
                break
            }
        }
    }
}

@MainActor
final class RightClickAnchorView: NSView {
    var onRightClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            RightClickHitDispatcher.shared.register(self)
        } else {
            RightClickHitDispatcher.shared.unregister(self)
        }
    }
}

struct RightClickObserver: NSViewRepresentable {
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> RightClickAnchorView {
        let view = RightClickAnchorView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: RightClickAnchorView, context: Context) {
        nsView.onRightClick = onRightClick
    }

    static func dismantleNSView(_ nsView: RightClickAnchorView, coordinator: ()) {
        nsView.onRightClick = nil
        RightClickHitDispatcher.shared.unregister(nsView)
    }
}

/// The grid tile under the pointer. A plain reference, not observed, so hover moves never redraw the grid.
@MainActor
final class HoveredTileTracker {
    private(set) var id: UUID?

    func update(_ tileID: UUID, inside: Bool) {
        if inside {
            id = tileID
        } else if id == tileID {
            id = nil
        }
    }
}
