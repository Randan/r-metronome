import AppKit
import SwiftUI

enum KeyboardCommand {
    case togglePlayback
    case decreaseTempo
    case increaseTempo
}

struct KeyboardAndFocusMonitor: NSViewRepresentable {
    var hasTextFocus: () -> Bool
    var handleCommand: (KeyboardCommand) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            hasTextFocus: hasTextFocus,
            handleCommand: handleCommand
        )
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.view = view
        context.coordinator.installMonitor()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.view = nsView
        context.coordinator.hasTextFocus = hasTextFocus
        context.coordinator.handleCommand = handleCommand
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    final class Coordinator: NSObject {
        weak var view: NSView?
        var hasTextFocus: () -> Bool
        var handleCommand: (KeyboardCommand) -> Void
        private var monitor: Any?

        init(
            hasTextFocus: @escaping () -> Bool,
            handleCommand: @escaping (KeyboardCommand) -> Void
        ) {
            self.hasTextFocus = hasTextFocus
            self.handleCommand = handleCommand
        }

        func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            handleKeyDown(event)
        }

        /// Any text field being edited (including ones outside the view's own focus state).
        private func isEditingText(in window: NSWindow?) -> Bool {
            // Key events are always delivered on the main thread.
            MainActor.assumeIsolated {
                (window ?? NSApp.keyWindow)?.firstResponder is NSText
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard !hasTextFocus(), !isEditingText(in: event.window) else { return event }

            switch event.keyCode {
            case 49:
                handleCommand(.togglePlayback)
                return nil
            case 123:
                handleCommand(.decreaseTempo)
                return nil
            case 124:
                handleCommand(.increaseTempo)
                return nil
            default:
                return event
            }
        }
    }
}
