//
//  LiquidGlass.swift
//  Schwarznote
//
//  Native macOS 26+ Liquid Glass wrappers (glassEffect, GlassEffectContainer, .glass /
//  .glassProminent button styles) with graceful material fallbacks for earlier deployment targets.
//

import AppKit
import SwiftUI

/// Native macOS progressive blur backdrop (渐进模糊):
/// Layers GPU-accelerated `NSVisualEffectView` with smooth vertical gradient masks and a subtle
/// background-tone veil so scrolling content dissolves seamlessly underneath floating top controls.
struct ProgressiveBlurHeaderBackground: View {
    @Environment(AppearanceSettings.self) private var appearance
    var height: CGFloat = 88

    var body: some View {
        ZStack {
            // Deep top blur layer (strongest at top edge, feathers out around 60%)
            VisualEffectBackdrop(material: .headerView)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black.opacity(0.92), location: 0.36),
                            .init(color: .black.opacity(0.35), location: 0.66),
                            .init(color: .clear, location: 0.92),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

            // Secondary softer feathered blur layer extending cleanly to bottom edge
            VisualEffectBackdrop(material: .hudWindow)
                .opacity(0.65)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black.opacity(0.65), location: 0.45),
                            .init(color: .black.opacity(0.18), location: 0.78),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

            // Soft global background tone veil so warm paper/custom tones harmonize effortlessly
            LinearGradient(
                stops: [
                    .init(color: appearance.backgroundColor.opacity(0.76), location: 0.0),
                    .init(color: appearance.backgroundColor.opacity(0.46), location: 0.48),
                    .init(color: appearance.backgroundColor.opacity(0.12), location: 0.80),
                    .init(color: appearance.backgroundColor.opacity(0.0), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }
}

private struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .withinWindow
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
    }
}

/// Wraps sibling Liquid Glass elements in a native `GlassEffectContainer` on macOS 26+
/// so neighboring glass surfaces dynamically morph and blend.
struct GlassContainer<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    /// Applies native Liquid Glass (`glassEffect(_:in:)`) on macOS 26+, falling back to ultraThinMaterial.
    @ViewBuilder
    func liquidGlass<S: Shape>(
        _ shape: S = Capsule(),
        tint: Color? = nil,
        interactive: Bool = false,
        clear: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted: Glass = tint.map { base.tint($0) } ?? base
            let finalGlass: Glass = interactive ? tinted.interactive() : tinted
            self.glassEffect(finalGlass, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    if let tint {
                        shape.fill(tint.opacity(0.22)).allowsHitTesting(false)
                    }
                }
        }
    }

    /// Applies native `.glass` / `.glassProminent` button style on macOS 26+.
    @ViewBuilder
    func liquidGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }

    /// Removes the window/navigation title text ("Schwarznote") while preserving native traffic lights
    /// and the Liquid Glass sidebar toggle.
    @ViewBuilder
    func hideWindowTitle() -> some View {
        if #available(macOS 15.0, *) {
            self
                .navigationTitle("")
                .toolbar(removing: .title)
        } else {
            self.navigationTitle("")
        }
    }

    /// Reports whether a `ScrollView` is currently scrolled to its top edge (within 10pt).
    @ViewBuilder
    func trackScrollAtTop(_ onChange: @escaping (Bool) -> Void) -> some View {
        if #available(macOS 15.0, *) {
            self.onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y <= geo.contentInsets.top + 10
            } action: { _, isAtTop in
                onChange(isAtTop)
            }
        } else {
            self
        }
    }

    /// Dismisses a macOS modal `.sheet` when the user clicks anywhere on the dimmed parent window
    /// outside the sheet itself (never interferes with child popovers, menus, or file panels).
    func dismissSheetOnOutsideClick(_ onDismiss: @escaping () -> Void) -> some View {
        self.background(SheetOutsideClickDismissView(onDismiss: onDismiss))
    }
}

private struct SheetOutsideClickDismissView: NSViewRepresentable {
    let onDismiss: () -> Void

    func makeNSView(context: Context) -> OutsideClickObserverNSView {
        let view = OutsideClickObserverNSView()
        view.onDismiss = onDismiss
        return view
    }

    func updateNSView(_ nsView: OutsideClickObserverNSView, context: Context) {
        nsView.onDismiss = onDismiss
    }

    final class OutsideClickObserverNSView: NSView {
        var onDismiss: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            teardownMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let sheetWindow = self.window, let parent = sheetWindow.sheetParent else {
                    return event
                }
                // Only dismiss when the click lands directly on the dimmed parent window behind this sheet,
                // and this sheet is the top-most attached sheet (no nested sheet/panel above it).
                if event.window === parent, sheetWindow.attachedSheet == nil {
                    DispatchQueue.main.async {
                        self.onDismiss?()
                    }
                    return nil
                }
                return event
            }
        }

        private func teardownMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            teardownMonitor()
        }
    }
}

/// Placeholder identifiable token for Bool-driven `SecondaryPageContainer` instances.
struct SecondaryPageFlag: Identifiable {
    let id = 0
}

/// Smooth native-feeling push/pop secondary page container:
/// - Clips the transition strictly inside the detail pane so it never bleeds over the sidebar
/// - Keeps the underlying page visible with subtle parallax & scrim (no blank background flash)
/// - Captures `item` directly in `if let item` so both push and pop slide smoothly without vanishing
struct SecondaryPageContainer<Item: Identifiable, Root: View, Detail: View>: View {
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(AppNavigation.self) private var navigation
    let item: Item?
    let hidesTopBar: Bool
    @ViewBuilder let root: () -> Root
    @ViewBuilder let detail: (Item) -> Detail

    private var isShowingDetail: Bool { item != nil }

    init(
        item: Item?,
        hidesTopBar: Bool = true,
        @ViewBuilder root: @escaping () -> Root,
        @ViewBuilder detail: @escaping (Item) -> Detail
    ) {
        self.item = item
        self.hidesTopBar = hidesTopBar
        self.root = root
        self.detail = detail
    }

    init(
        isShowingDetail: Bool,
        hidesTopBar: Bool = true,
        @ViewBuilder root: @escaping () -> Root,
        @ViewBuilder detail: @escaping () -> Detail
    ) where Item == SecondaryPageFlag {
        self.item = isShowingDetail ? SecondaryPageFlag() : nil
        self.hidesTopBar = hidesTopBar
        self.root = root
        self.detail = { _ in detail() }
    }

    var body: some View {
        ZStack {
            root()
                .offset(x: isShowingDetail ? -28 : 0)
                .allowsHitTesting(!isShowingDetail)
                .accessibilityHidden(isShowingDetail)

            if let item {
                Color.black.opacity(0.14)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(1)

                detail(item)
                    .id(item.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(appearance.backgroundColor)
                    .shadow(color: .black.opacity(0.18), radius: 14, x: -3)
                    .transition(.move(edge: .trailing))
                    .zIndex(2)
            }
        }
        .clipped()
        .animation(.snappy(duration: 0.28, extraBounce: 0), value: isShowingDetail)
        .onChange(of: isShowingDetail) { oldValue, newValue in
            guard hidesTopBar else { return }
            if !oldValue && newValue {
                navigation.secondaryPageDepth += 1
            } else if oldValue && !newValue {
                navigation.secondaryPageDepth = max(0, navigation.secondaryPageDepth - 1)
            }
        }
        .onDisappear {
            if hidesTopBar && isShowingDetail {
                navigation.secondaryPageDepth = max(0, navigation.secondaryPageDepth - 1)
            }
        }
    }
}
