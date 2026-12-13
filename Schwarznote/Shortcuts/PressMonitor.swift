//
//  PressMonitor.swift
//  Schwarznote
//
//  Installs a local macOS key-down event monitor that routes configured shortcuts to ShortcutCenter
//  without interfering with text inputs.
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Place once in the root view hierarchy to monitor keyboard shortcuts on macOS.
struct PressMonitor: NSViewRepresentable {
    let center: ShortcutCenter

    func makeCoordinator() -> Coordinator {
        Coordinator(center: center)
    }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.start()
        return NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.center = center
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        weak var center: ShortcutCenter?
        private nonisolated(unsafe) var monitor: Any?

        init(center: ShortcutCenter) {
            self.center = center
        }

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.process(event) ?? event
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func process(_ event: NSEvent) -> NSEvent? {
            guard let center else { return event }

            // Recording mode captures the next valid key (or cancels on Escape).
            if center.recording != nil {
                if event.keyCode == UInt16(kVK_Escape) {
                    center.recording = nil
                    return nil
                }
                if let key = ShortcutKey(event) {
                    center.handle(key)
                    return nil
                }
                return event
            }

            guard let key = ShortcutKey(event) else { return event }

            // Don't hijack bare keys while typing in a text field or search bar.
            if !key.hasCommandOrControlOrOption, isEditingText() {
                return event
            }

            return center.handle(key) ? nil : event
        }

        private func isEditingText() -> Bool {
            guard let responder = NSApp.keyWindow?.firstResponder else { return false }
            return responder is NSText || responder is NSTextView || responder is NSTextField
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
