import SwiftUI
#if os(macOS)
import AppKit
#endif

private struct ShowDetailKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Reveals the detail column when the split view is collapsed to a single column.
    var showDetail: () -> Void {
        get { self[ShowDetailKey.self] }
        set { self[ShowDetailKey.self] = newValue }
    }
}

struct ContentView: View {
    @Environment(ProPresenterViewModel.self) private var viewModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// Only matters at compact width (iPhone): a split view there shows one column at a time,
    /// and rows that merely mutate the view model never push the detail on their own.
    @State private var preferredColumn: NavigationSplitViewColumn = .detail
    @State private var showRemote = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var wasInBackground = false
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    /// The window Remote switched to full screen, so closing Remote can switch it back. Nil if it
    /// was already full screen, in which case it is left alone.
    @State private var remoteFullScreenWindow: NSWindow?
    #endif

    private func openRemote() {
        #if os(macOS)
        if let window = NSApp.keyWindow, !window.styleMask.contains(.fullScreen) {
            remoteFullScreenWindow = window
            window.toggleFullScreen(nil)
        }
        #endif
        showRemote = true
    }

    private func closeRemote() {
        guard showRemote else { return }
        showRemote = false
        #if os(macOS)
        if let window = remoteFullScreenWindow, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        remoteFullScreenWindow = nil
        #endif
    }

    /// macOS: if the Stream Deck is already in its own window, bring that forward instead of
    /// opening a second copy (two copies would fight over the same Companion surface).
    private func focusPoppedOutDeck() -> Bool {
        #if os(macOS)
        if viewModel.streamDeckWindowOpen {
            openWindow(id: StreamDeckWindow.id)
            return true
        }
        #endif
        return false
    }

    var body: some View {
        @Bindable var vm = viewModel

        // A ZStack, so the sheets and launch work below stay attached while Remote replaces the grid.
        ZStack {
            #if os(macOS)
            if showRemote {
                RemoteView(onClose: closeRemote)
            } else {
                browser
            }
            #else
            browser
            #endif
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showRemote) {
            RemoteView(onClose: closeRemote)
        }
        .fullScreenCover(isPresented: $vm.showStreamDeck) {
            StreamDeckView()
        }
        .fullScreenCover(isPresented: $vm.showMacros) {
            MacrosView()
        }
        #else
        .sheet(isPresented: $vm.showStreamDeck) {
            StreamDeckView()
                .frame(minWidth: 720, minHeight: 480)
        }
        .sheet(isPresented: $vm.showMacros) {
            MacrosView()
                .frame(minWidth: 720, minHeight: 480)
        }
        #endif
        .sheet(isPresented: $vm.showSettings, onDismiss: {
            // A Stream Deck requested from Settings opens only once Settings is fully gone.
            if viewModel.pendingStreamDeck {
                viewModel.pendingStreamDeck = false
                if !focusPoppedOutDeck() { viewModel.showStreamDeck = true }
            }
        }) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { viewModel.showSettings = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 450, minHeight: 350)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from the home screen: ProPresenter has moved on and the websocket may
            // have died while iOS had the app suspended, so catch up before anything is tappable.
            if phase == .background {
                wasInBackground = true
            } else if phase == .active, wasInBackground {
                wasInBackground = false
                viewModel.lockInput(for: 1)
                Task { await viewModel.resume() }
            }
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The click that brings the window forward must not also land on a slide.
            viewModel.lockInput(for: 0.6)
        }
        #endif
        .task {
            // Opening the app is a full refresh (connect() reloads everything) and the controls
            // stay locked until it has finished.
            if !viewModel.host.isEmpty && !viewModel.isConnected {
                await viewModel.connect()
            }
            // With no server there is nothing to control, so open Settings rather than leave
            // an empty grid. Only on launch, and only once: a dropped connection mid-service
            // must never throw a sheet over the operator's slides — the status badge covers
            // that case, and the websocket reconnects on its own.
            if !viewModel.isConnected {
                viewModel.showSettings = true
            }
        }
    }

    /// The normal screen: sidebar and slide grid.
    private var browser: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredColumn) {
            PresentationListView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
                .environment(\.showDetail) { preferredColumn = .detail }
        } detail: {
            // These live on the detail column, not the split view: on iPadOS, toolbar items
            // declared on the NavigationSplitView itself never render, which left Settings,
            // Refresh and the connection badge unreachable once connected.
            SlideGridView()
                .toolbar {
                    #if os(macOS)
                    // Left to right: what you're looking at, then connection, then tools. Fixed spacers
                    // keep each group in its own glass capsule instead of one crowded strip.
                    statusBadgesItem

                    ToolbarItem(placement: .automatic) {
                        ZoomControl()
                    }

                    MacToolbarGap()
                    #endif

                    ToolbarItem(placement: .automatic) {
                        ConnectionStatusBadge(
                            isConnected: viewModel.isConnected,
                            isHealthy: viewModel.connectionHealthy,
                            host: viewModel.host
                        ) {
                            viewModel.showSettings = true
                        }
                    }

                    #if os(macOS)
                    MacToolbarGap()
                    #endif

                    ToolbarItem(placement: .automatic) {
                        Button {
                            // Offline, the refresh button is also the way to try connecting again.
                            Task {
                                if viewModel.isConnected {
                                    await viewModel.refreshAll()
                                } else {
                                    await viewModel.connect()
                                }
                            }
                        } label: {
                            // A still icon that gives way to the standard spinner while working; the
                            // hidden icon keeps the button the same size either way.
                            Image(systemName: "arrow.clockwise")
                                .opacity(viewModel.isRefreshing || viewModel.isLoading ? 0 : 1)
                                .overlay {
                                    if viewModel.isRefreshing || viewModel.isLoading {
                                        ProgressView().controlSize(.small)
                                    }
                                }
                        }
                        .disabled(viewModel.isRefreshing || viewModel.isLoading)
                        .help("Refresh everything from ProPresenter")
                        .accessibilityLabel("Refresh")
                    }

                    // On a phone the connection badge already opens Settings, and this slot is what
                    // keeps Macros and Remote out of the "..." overflow menu.
                    if sizeClass != .compact {
                        ToolbarItem(placement: .automatic) {
                            Button {
                                viewModel.showSettings = true
                            } label: {
                                Image(systemName: "gear")
                            }
                            .help("Settings")
                            .accessibilityLabel("Settings")
                        }
                    }

                    #if os(macOS)
                    MacToolbarGap()
                    #endif

                    ToolbarItem(placement: .automatic) {
                        Button {
                            // Without a Companion address there is nothing to show; go and set one.
                            if viewModel.companionConfigured {
                                if !focusPoppedOutDeck() { viewModel.openStreamDeck() }
                            } else {
                                viewModel.showSettings = true
                            }
                        } label: {
                            Image(systemName: "square.grid.3x3.fill")
                        }
                        .help("Stream Deck")
                        .accessibilityLabel("Stream Deck")
                    }

                    ToolbarItem(placement: .automatic) {
                        Button {
                            viewModel.showMacros = true
                        } label: {
                            Image(systemName: "bolt.fill")
                        }
                        .help("Macros")
                        .accessibilityLabel("Macros")
                    }

                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            openRemote()
                        } label: {
                            Image(systemName: "rectangle.on.rectangle.angled")
                        }
                        .help("Remote View")
                        .accessibilityLabel("Remote view")
                    }
                }
        }
        .slideKeys {
            if !viewModel.isViewingLivePresentation {
                Task { await viewModel.goToLive() }
            }
        }
    }

    #if os(macOS)
    /// The status capsules bring their own backgrounds, so they opt out of the toolbar's glass.
    /// Before macOS 26 toolbars have no glass to opt out of.
    @ToolbarContentBuilder
    private var statusBadgesItem: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .automatic) { statusBadges }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .automatic) { statusBadges }
        }
    }

    @ViewBuilder
    private var statusBadges: some View {
        if let presentation = viewModel.selectedPresentation {
            PresentationStatusBadges(presentation: presentation)
        }
    }
    #endif
}

#if os(macOS)
/// Splits toolbar buttons into separate glass capsules. Before macOS 26 there are no capsules, and the
/// standard toolbar spacing is used.
private struct MacToolbarGap: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .automatic)
        }
    }
}
#endif

// MARK: - Slide Keys

/// The keys that run slides, shared by the main grid and the Remote view. Only Escape differs.
private struct SlideKeys: ViewModifier {
    @Environment(ProPresenterViewModel.self) private var viewModel
    @FocusState private var focused: Bool
    let onEscape: () -> Void

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .space, .return, .escape]) { press in
                switch press.key {
                case .rightArrow, .space, .return:
                    Task { await viewModel.triggerNext() }
                case .leftArrow:
                    Task { await viewModel.triggerPrevious() }
                case .downArrow:
                    Task { await viewModel.selectNextPresentation() }
                case .upArrow:
                    Task { await viewModel.selectPreviousPresentation() }
                case .escape:
                    onEscape()
                default:
                    return .ignored
                }
                return .handled
            }
            // Keys only arrive while focused, and a view that has just replaced another isn't.
            .task { focused = true }
    }
}

extension View {
    func slideKeys(onEscape: @escaping () -> Void) -> some View {
        modifier(SlideKeys(onEscape: onEscape))
    }
}

// MARK: - Connection Status Badge

private struct ConnectionStatusBadge: View {
    let isConnected: Bool
    let isHealthy: Bool
    var host: String = ""
    var onTap: () -> Void = {}

    @State private var isHovered = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Portrait iPhone has no room for the word next to four other toolbar buttons; without
    /// this the system pushes the Remote button into the overflow menu.
    private var showsLabel: Bool { !(sizeClass == .compact && verticalSizeClass == .regular) }

    private var color: Color {
        if isConnected && isHealthy { return .green }
        if isConnected { return .yellow }
        return .red
    }

    private var label: String {
        if isConnected && isHealthy { return "Connected" }
        if isConnected { return "Reconnecting" }
        return "Offline"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                ZStack {
                    if isConnected && !isHealthy {
                        Circle()
                            .fill(color.opacity(0.4))
                            .frame(width: 14, height: 14)
                            .scaleEffect(isHovered ? 1.1 : 1.0)
                    }
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                }
                if showsLabel {
                    Text(label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(.quaternary.opacity(isHovered ? 0.8 : 0.5))
            )
            .overlay(
                Capsule()
                    .strokeBorder(color.opacity(isHovered ? 0.4 : 0), lineWidth: 1)
            )
            .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .symbolEffect(.pulse, options: .repeating, isActive: isConnected && !isHealthy)
        .animation(.easeInOut(duration: 0.5), value: isConnected)
        .animation(.easeInOut(duration: 0.5), value: isHealthy)
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help(isConnected && !host.isEmpty ? "\(host) — click to open Settings" : "Click to open Settings")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Connection status: \(label)")
        .accessibilityValue(isConnected && !host.isEmpty ? host : "")
        .accessibilityHint("Opens Settings")
    }
}

#Preview {
    ContentView()
        .environment(ProPresenterViewModel())
}
