import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@Observable
@MainActor
final class ProPresenterViewModel {
    // MARK: - State

    static let liveColor = Color(red: 0.91, green: 0.41, blue: 0.15)

    var playlists: [Playlist] = []
    var selectedPlaylist: Playlist?
    var playlistItems: [Presentation] = []
    var selectedPresentation: Presentation?
    var liveSlideIndex: Int = 0
    var livePresentationUUID: String = ""
    /// The playlist *item* that is live. A playlist can hold the same presentation twice, so the
    /// presentation's uuid alone can't say which row is live. Empty when ProPresenter doesn't say.
    var liveItemUUID: String = ""
    /// The playlist that item belongs to, so ProPresenter's window can follow when a click moves the
    /// service into a different one.
    private var livePlaylistUUID: String = ""
    /// The start of a different playlist item that is still in progress (see `triggerSlide`).
    private var startTask: Task<Void, Never>?
    private var lastItemCheck: ContinuousClock.Instant?
    /// What is running on the announcement layer (nil when nothing is). Independent of the live slide.
    var announcementLayer: AnnouncementLayer?
    /// True when the live presentation's arrangement pin (from the Sunday Service playlist
    /// item) doesn't match what ProPresenter's engine is actually running, so the app fell
    /// back to Master. Surfaced in the UI so whoever's running ProPresenter knows to
    /// re-select the right arrangement there - the app can't fix this itself, since it never
    /// writes to ProPresenter.
    var liveArrangementMismatch: Bool = false
    private var userOverrodeSelection: Bool = false
    var isConnected: Bool = false
    var isLoading: Bool = false
    var connectionHealthy: Bool = false
    private var pollFailureCount: Int = 0
    /// Bumped after every full refresh so thumbnails already on screen are fetched again.
    var contentGeneration: Int = 0
    var isRefreshing: Bool = false
    /// While the app is catching up with ProPresenter (just opened, or just returned from the home
    /// screen) its idea of the live slide is stale, and a tap or key press could fire the wrong
    /// slide. `resyncing` covers the catch-up; `grace` covers the moment right after it, which is
    /// when the tap that brought the window forward is still arriving.
    private var resyncing = false
    private var grace = false
    private var inputTask: Task<Void, Never>?
    var inputLocked: Bool { resyncing || grace }
    private var lastUserTrigger: ContinuousClock.Instant?
    var connectionError: String?
    var showSettings: Bool = false
    var host: String {
        didSet { UserDefaults.standard.set(host, forKey: "pp_host") }
    }
    var port: String {
        didSet { UserDefaults.standard.set(port, forKey: "pp_port") }
    }
    /// Where Bitfocus Companion is running (often the same machine as ProPresenter); the virtual
    /// Stream Deck connects to it here.
    var companionHost: String {
        didSet { UserDefaults.standard.set(companionHost, forKey: "co_host") }
    }
    /// Companion's Satellite API port (16622 by default) - the channel the virtual deck uses.
    var companionPort: String {
        didSet { UserDefaults.standard.set(companionPort, forKey: "co_sat_port") }
    }
    /// Companion draws each button's location ("1/0/3") across the top of its picture. Off by
    /// default so the virtual deck looks like the real one.
    var companionShowNumbers: Bool {
        didSet { UserDefaults.standard.set(companionShowNumbers, forKey: "co_numbers") }
    }
    var showStreamDeck: Bool = false
    /// macOS: the deck has been popped out into its own window.
    var streamDeckWindowOpen = false

    // MARK: Macros
    var macros: [Macro] = []
    var macrosLoading = false
    var macrosError: String?
    var showMacros = false
    /// Macros can switch lights, audio and cameras mid-service, so a tap asks first by default.
    var confirmMacros: Bool {
        didSet { UserDefaults.standard.set(confirmMacros, forKey: "pp_confirm_macros") }
    }
    /// Settings is itself a sheet, and presenting one cover from inside another is unreliable,
    /// so a request made from Settings waits here until that sheet has finished dismissing.
    var pendingStreamDeck: Bool = false

    // MARK: - Dependencies

    private let api = ProPresenterAPI()
    private let statusStream = StatusStream()
    private var lastSlideStatus: (index: Int, uuid: String?)?
    private var activeFetchTask: Task<Void, Never>?
    private var activeFetchQueued = false
    private var pollTask: Task<Void, Never>?
    private var presentationCache: [String: Presentation] = [:]
    private var statusFetchID: UInt64 = 0

    // MARK: - Computed

    var portInt: Int { Int(port) ?? 1025 }

    var companionConfigured: Bool {
        !companionHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var companionHostTrimmed: String {
        companionHost.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var companionPortInt: Int { Int(companionPort) ?? 16622 }

    var isViewingLivePresentation: Bool {
        selectedPresentation.map(isLive) ?? false
    }

    /// Whether this playlist row is the one that is live (same presentation *and*, when known,
    /// same playlist item).
    func isLive(_ presentation: Presentation) -> Bool {
        guard !livePresentationUUID.isEmpty, presentation.uuid == livePresentationUUID else { return false }
        // The item only matters to tell apart rows that hold the same presentation. Otherwise an
        // item id that disagrees for any reason must not make the live slide lose its highlight.
        guard !liveItemUUID.isEmpty, let item = presentation.itemUUID,
              playlistItems.filter({ $0.uuid == presentation.uuid }).count > 1 else { return true }
        return item == liveItemUUID
    }

    /// Whether this playlist row is the one running on the announcement layer.
    func isOnAnnouncementLayer(_ presentation: Presentation) -> Bool {
        guard let layer = announcementLayer else { return false }
        if let item = layer.itemUUID, let row = presentation.itemUUID { return item == row }
        return layer.presentationUUID == presentation.uuid
    }

    /// The row in the loaded playlist that is live, preferring the exact item over a duplicate.
    private func liveRow(for uuid: String) -> Presentation? {
        playlistItems.first(where: { $0.uuid == uuid && !liveItemUUID.isEmpty && $0.itemUUID == liveItemUUID })
            ?? playlistItems.first(where: { $0.uuid == uuid })
    }

    var currentSlideIndex: Int {
        isViewingLivePresentation ? liveSlideIndex : 0
    }

    var currentSlide: Slide? {
        guard isViewingLivePresentation else { return nil }
        return selectedPresentation?.slides[safe: liveSlideIndex]
    }

    var nextSlideIndex: Int? {
        guard isViewingLivePresentation,
              let slides = selectedPresentation?.slides,
              liveSlideIndex + 1 < slides.count else { return nil }
        return liveSlideIndex + 1
    }

    var canTriggerNext: Bool {
        guard !inputLocked, let pres = selectedPresentation else { return false }
        let currentIndex = isViewingLivePresentation ? liveSlideIndex : -1
        return pres.slides.contains { $0.index > currentIndex && $0.enabled && (pres.previewOnly ? isPlayable($0) : $0.isTriggerable) }
    }

    var canTriggerPrevious: Bool {
        guard !inputLocked, let pres = selectedPresentation else { return false }
        let currentIndex = isViewingLivePresentation ? liveSlideIndex : pres.slides.count
        return pres.slides.contains { $0.index < currentIndex && $0.enabled && (pres.previewOnly ? isPlayable($0) : $0.isTriggerable) }
    }

    /// Whether Next does anything: there is a slide to play, or the live item has ended and there is
    /// an item after it to move on to.
    var canAdvance: Bool {
        canTriggerNext || (!inputLocked && isViewingLivePresentation && canSelectNextPresentation)
    }

    var canSelectNextPresentation: Bool {
        guard let current = selectedPresentation,
              let idx = playlistItems.firstIndex(where: { $0.listID == current.listID }) else { return false }
        return idx + 1 < playlistItems.count
    }

    var canSelectPreviousPresentation: Bool {
        guard let current = selectedPresentation,
              let idx = playlistItems.firstIndex(where: { $0.listID == current.listID }) else { return false }
        return idx > 0
    }

    // MARK: - Init

    init() {
        host = UserDefaults.standard.string(forKey: "pp_host") ?? ""
        port = UserDefaults.standard.string(forKey: "pp_port") ?? "1025"
        // The old per-button Companion shortcuts are gone; drop what they saved.
        UserDefaults.standard.removeObject(forKey: "pp_companionButtons")
        companionHost = UserDefaults.standard.string(forKey: "co_host") ?? ""
        companionPort = UserDefaults.standard.string(forKey: "co_sat_port") ?? "16622"
        companionShowNumbers = UserDefaults.standard.bool(forKey: "co_numbers")
        confirmMacros = UserDefaults.standard.object(forKey: "pp_confirm_macros") as? Bool ?? true

        // ProPresenter pushes slide and item changes the moment they happen; reacting to those (instead
        // of asking once a second) is what keeps this app in step with a slide run from ProPresenter.
        statusStream.onSlideIndex = { [weak self] index, uuid, _ in
            self?.handleStreamSlide(index: index, uuid: uuid)
        }
        statusStream.onPlaylistActive = { [weak self] item, _ in
            self?.handleStreamPlaylistActive(itemUUID: item)
        }
        statusStream.onPresentationChanged = { [weak self] in
            self?.scheduleContentRefresh()
        }
        statusStream.onLayers = { [weak self] announcements in
            guard let self, announcements != (self.announcementLayer != nil) else { return }
            Task { await self.refreshAnnouncementLayer() }
        }
    }

    // MARK: - Connection

    func connect() async {
        guard !host.isEmpty else {
            connectionError = "Enter a host address"
            return
        }
        guard !isLoading else { return }
        connectionError = nil
        isLoading = true
        beginResync()
        defer { isLoading = false; endResync() }
        do {
            let ok = try await api.testConnection(host: host, port: portInt)
            guard ok else {
                connectionError = "Server returned an error"
                return
            }
            isConnected = true
            connectionHealthy = true
            pollFailureCount = 0
            statusStream.start(host: host, port: portInt)
            await refreshAll()
            startPolling()
        } catch {
            connectionError = error.localizedDescription
            isConnected = false
        }
    }

    // MARK: - Input lock

    /// Holds slide triggers off until the next `endResync()`, or at most 8 seconds if ProPresenter
    /// never answers.
    private func beginResync() {
        resyncing = true
        grace = false
        inputTask?.cancel()
        inputTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.resyncing = false
        }
    }

    private func endResync() {
        resyncing = false
        lockInput(for: 0.7)
    }

    /// Ignores slide triggers for a moment. Used when the window has just come forward, so the
    /// tap or click that activated it can't land on a slide.
    func lockInput(for seconds: Double) {
        grace = true
        inputTask?.cancel()
        inputTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.grace = false
        }
    }

    /// The app is back in front after being in the background: ProPresenter has moved on, the
    /// status stream may be dead, and the grid is showing whatever was open when it left. Re-read
    /// everything and snap back to the live slide. Never triggers anything.
    func resume() async {
        guard !host.isEmpty else { return }
        guard isConnected else {
            await connect()
            return
        }
        beginResync()
        defer { endResync() }
        userOverrodeSelection = false
        statusStream.start(host: host, port: portInt)
        await refreshAll()
        await goToLive()
    }

    func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        statusStream.stop()
        isConnected = false
        connectionHealthy = false
        connectionError = nil
        playlists = []
        selectedPlaylist = nil
        playlistItems = []
        selectedPresentation = nil
        presentationCache.removeAll()
        liveArrangementMismatch = false
        announcementLayer = nil
    }

    func testConnection() async -> Bool {
        connectionError = nil
        do {
            return try await api.testConnection(host: host, port: portInt)
        } catch {
            connectionError = error.localizedDescription
            return false
        }
    }

    // MARK: - Polling

    /// Poll ticks between content re-reads. The live slide index still updates every tick.
    private static let contentRefreshTicks = 3

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                // While the push stream is delivering, polling is only a safety net; if it goes quiet the
                // poll goes back to once a second by itself.
                let streaming = self.statusStream.isReceiving
                if !streaming || tick % 5 == 4 {
                    await self.fetchSlideStatus()
                }
                tick += 1
                if tick % (streaming ? 6 : 2) == 0 {
                    await self.refreshAnnouncementLayer()
                }
                if tick % Self.contentRefreshTicks == 0 {
                    await self.refreshSelectedPresentation()
                }
            }
        }
    }

    private func refreshAnnouncementLayer() async {
        guard isConnected else { return }
        // On a failed read keep what was shown rather than flicker the indicator off.
        guard let layer = try? await api.fetchAnnouncementLayer(host: host, port: portInt) else { return }
        if layer != announcementLayer { announcementLayer = layer }
    }

    private var contentRefreshTask: Task<Void, Never>?

    /// ProPresenter re-sent the live presentation: look for edits shortly, once, however many arrive.
    private func scheduleContentRefresh() {
        contentRefreshTask?.cancel()
        contentRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.refreshSelectedPresentation()
        }
    }

    /// ProPresenter has no event for slide *edits* in a presentation that isn't live, and its push for the
    /// live one is only a hint - so whatever is on screen is re-read every few seconds, and swapped in
    /// only when its slides actually differ, so an untouched presentation doesn't churn the grid. When
    /// they do differ (slides added, removed or changed) the thumbnails are fetched again too: they are
    /// addressed by position, so a cached picture would otherwise sit under the wrong slide.
    private func refreshSelectedPresentation() async {
        guard isConnected, let current = selectedPresentation else { return }

        let fetched: Presentation?
        if isLive(current) {
            fetched = try? await api.fetchActivePresentation(host: host, port: portInt, arrangementUUID: current.arrangementUUID)
        } else {
            fetched = try? await api.fetchPresentation(host: host, port: portInt, uuid: current.uuid, arrangementUUID: current.arrangementUUID)
        }

        // Selection can change while the fetch is in flight; don't clobber it.
        guard var updated = fetched,
              updated.uuid == current.uuid,
              selectedPresentation?.listID == current.listID,
              updated.slides != current.slides else { return }

        updated.itemUUID = current.itemUUID
        updated.playlistUUID = current.playlistUUID
        updated.playlistItemIndex = current.playlistItemIndex
        updated.previewOnly = false
        presentationCache["\(updated.uuid)|\(updated.arrangementUUID ?? "")"] = updated
        selectedPresentation = updated
        ThumbnailImage.clearCache()
        contentGeneration += 1
        remapLiveSlide()
    }

    // MARK: - Data Loading

    /// Fully reloads everything from ProPresenter - the playlist list, the currently
    /// selected playlist's items (arrangement pins included), the live presentation, and
    /// whatever non-live presentation is currently being viewed. Clears the presentation
    /// cache first so nothing already open is skipped as "up to date".
    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        presentationCache.removeAll()
        ThumbnailImage.clearCache()
        await fetchPlaylists()

        if let selected = selectedPlaylist,
           let refreshedItems = try? await api.fetchPlaylistItems(host: host, port: portInt, uuid: selected.uuid) {
            playlistItems = refreshedItems
        }

        await fetchActivePresentation()

        // fetchActivePresentation() already refreshed the live one; if the user is looking
        // at a *different*, non-live presentation, that one needs its own explicit reload.
        if let current = selectedPresentation, current.uuid != livePresentationUUID,
           var refreshed = try? await api.fetchPresentation(host: host, port: portInt, uuid: current.uuid, arrangementUUID: current.arrangementUUID) {
            refreshed.itemUUID = current.itemUUID
            refreshed.playlistUUID = current.playlistUUID
            refreshed.playlistItemIndex = current.playlistItemIndex
            presentationCache["\(refreshed.uuid)|\(refreshed.arrangementUUID ?? "")"] = refreshed
            selectedPresentation = refreshed
        }

        await fetchSlideStatus()
        contentGeneration += 1
    }

    func fetchPlaylists() async {
        guard let fetched = try? await api.fetchPlaylists(host: host, port: portInt) else { return }
        playlists = fetched
    }

    func selectPlaylist(_ playlist: Playlist) async {
        if playlist.uuid == selectedPlaylist?.uuid { return }
        userOverrodeSelection = true
        selectedPlaylist = playlist
        guard let items = try? await api.fetchPlaylistItems(host: host, port: portInt, uuid: playlist.uuid) else {
            playlistItems = []
            return
        }
        playlistItems = items
        if let live = items.first(where: { $0.uuid == livePresentationUUID }) {
            userOverrodeSelection = false
            await selectPresentation(live)
        } else if let first = items.first {
            await loadPresentation(first)
        }
    }

    /// Re-reads what is live and follows it. Several signals can ask for this at once (a slide push, an
    /// item push, a refresh); they share one run, and one more follows if a request came in meanwhile.
    func fetchActivePresentation() async {
        if let running = activeFetchTask {
            activeFetchQueued = true
            await running.value
            return
        }
        let task = Task { @MainActor in
            repeat {
                activeFetchQueued = false
                await performFetchActivePresentation()
            } while activeFetchQueued
        }
        activeFetchTask = task
        await task.value
        activeFetchTask = nil
    }

    private func performFetchActivePresentation() async {
        // Hop 1 (authoritative): ask ProPresenter directly which playlist item is live and
        // what arrangement it pins, instead of guessing by matching the live UUID against
        // whatever playlist happens to be loaded. This stays correct even when the same song
        // sits in more than one playlist with a different arrangement chosen in each - the
        // scenario that used to make the app "pull a mix of incorrect arrangements".
        let authoritativeResult = try? await api.fetchActivePlaylistItem(host: host, port: portInt)
        let authoritative = authoritativeResult?.item.asPresentation()
        var arrangementIsAuthoritative = authoritative != nil

        let knownArrUUID = authoritative?.arrangementUUID
            ?? playlistItems.first(where: { $0.uuid == livePresentationUUID })?.arrangementUUID

        guard var active = try? await api.fetchActivePresentation(host: host, port: portInt, arrangementUUID: knownArrUUID) else {
            await showSomethingWhenNothingIsLive(authoritativeResult)
            return
        }

        // The authoritative lookup and this fetch are two separate requests; if the live
        // slide moved in between and they now name different presentations, the pointer we
        // grabbed no longer applies - don't let the corrections below treat it as trustworthy.
        if let authoritative, authoritative.uuid != active.uuid {
            arrangementIsAuthoritative = false
        }

        // Attach whatever playlist context is already known, so the mismatch check below (and
        // the grid's own thumbnail requests) can use the arrangement-scoped playlist thumbnail
        // endpoint instead of the presentation-scoped one, which can't address a slide that
        // only exists at a given position because a group repeats in the playlist's pin.
        if arrangementIsAuthoritative, let authoritative {
            active.playlistUUID = authoritativeResult?.playlistUUID
            active.playlistItemIndex = authoritative.index
        } else if let matchingItem = playlistItems.first(where: { $0.uuid == active.uuid }) {
            active.playlistUUID = matchingItem.playlistUUID
            active.playlistItemIndex = matchingItem.playlistItemIndex
        }

        // Sanity-check the resolved arrangement against what ProPresenter's engine is actually
        // running, via the arrangement-scoped playlist thumbnail endpoint (the same one the
        // grid uses) rather than the presentation-scoped one - that one respects the
        // presentation's LIBRARY arrangement selection, not the playlist's pin, so it used to
        // report false mismatches for perfectly good pins whenever a group repeated (confirmed
        // live: `/v1/presentation/{uuid}/thumbnail/{n}` 404's for any cue past the document's
        // own raw slide count, even while ProPresenter is genuinely, correctly live on that
        // exact cue). A slide-count comparison against `total_cues` still catches the case
        // where the pin flat-out doesn't match what the engine is running. When either check
        // fails, trust the engine over the pin and fall back to Master. Skipped when the
        // playlist context above is still unknown, since there's nothing more reliable to
        // check against in that case - the resolved pin is trusted as-is.
        var mismatchDetected = false
        if let liveStatus = try? await api.fetchSlideIndex(host: host, port: portInt),
           liveStatus.presentationUUID == active.uuid {
            let countMismatch = liveStatus.totalCues.map { $0 != active.slides.count } ?? false
            // Only the cue count is compared. Fetching every slide's thumbnail to double-check made
            // ProPresenter answer a burst of images each time the live item changed, which delayed the
            // next slide click.
            let thumbnailsOK = !countMismatch

            if !thumbnailsOK,
               let masterFallback = try? await api.fetchActivePresentation(host: host, port: portInt, arrangementUUID: nil) {
                let reason = countMismatch ? "has \(active.slides.count) slides but the live engine reports \(liveStatus.totalCues ?? -1) cues" : "has missing thumbnails for some of its \(active.slides.count) slides despite the live cue count matching"
                print("ProPresenterAPI: resolved arrangement for \(active.name) \(reason) - the pinned arrangement isn't actually usable in ProPresenter right now; falling back to Master so triggering and thumbnails stay in sync.")
                active = masterFallback
                arrangementIsAuthoritative = false
                mismatchDetected = true
            }
        }
        liveArrangementMismatch = mismatchDetected

        livePresentationUUID = active.uuid
        liveItemUUID = arrangementIsAuthoritative ? (authoritative?.itemUUID ?? "") : ""
        if arrangementIsAuthoritative, let playlist = authoritativeResult?.playlistUUID { livePlaylistUUID = playlist }

        // Landing on the item the user was already viewing puts them back on the live link.
        if userOverrodeSelection, let viewed = selectedPresentation, isLive(viewed) {
            userOverrodeSelection = false
        }

        let cacheKey = "\(active.uuid)|\(active.arrangementUUID ?? "")"
        presentationCache[cacheKey] = active

        if !userOverrodeSelection || selectedPresentation == nil {
            if liveRow(for: active.uuid).map({ !liveItemUUID.isEmpty && $0.itemUUID != liveItemUUID }) ?? true || selectedPlaylist == nil {
                await findAndSelectPlaylistContaining(active.uuid, itemUUID: liveItemUUID, preferredPlaylistUUID: authoritativeResult?.playlistUUID)
                // Don't re-apply a pin we just proved doesn't work: mismatchDetected means the
                // live-engine check above already determined the pin isn't usable and switched
                // to Master on purpose - this block's job is only to recover a pin when we
                // genuinely don't have one yet, not to overwrite a verified fallback.
                if !arrangementIsAuthoritative, !mismatchDetected,
                   let arrUUID = liveRow(for: active.uuid)?.arrangementUUID,
                   active.arrangementUUID != arrUUID,
                   let corrected = try? await api.fetchActivePresentation(host: host, port: portInt, arrangementUUID: arrUUID) {
                    active = corrected
                    let correctedKey = "\(active.uuid)|\(active.arrangementUUID ?? "")"
                    presentationCache[correctedKey] = active
                }
            }
            if let matchingItem = liveRow(for: active.uuid) {
                active.itemUUID = matchingItem.itemUUID
                active.playlistUUID = matchingItem.playlistUUID
                active.playlistItemIndex = matchingItem.playlistItemIndex
            }
            selectedPresentation = active
        }
        // Otherwise the user is deliberately on another item: stay there. Go to Active, Escape, or
        // selecting the live item brings the link back.
    }

    /// Finds the playlist holding the live item and shows it. The playlist ProPresenter says is live
    /// is tried first, and an exact item match wins over merely having the same presentation.
    /// ProPresenter has nothing live (before a service starts, or after everything was cleared), so there
    /// is no live item to open. Show the playlist and item ProPresenter last had active (else the first
    /// playlist) so the sidebar and grid are usable, and clicking a slide can still start it. This is not
    /// "browsing away": as soon as something goes live the app follows it.
    private func showSomethingWhenNothingIsLive(_ lastActive: (item: PlaylistItem, playlistUUID: String?)?) async {
        guard selectedPresentation == nil else { return }
        guard let playlist = playlists.first(where: { $0.uuid == lastActive?.playlistUUID }) ?? playlists.first else { return }
        await selectPlaylist(playlist)
        if let itemUUID = lastActive?.item.asPresentation()?.itemUUID,
           let row = playlistItems.first(where: { $0.itemUUID == itemUUID }) {
            await selectPresentation(row)
        }
        userOverrodeSelection = false
    }

    private func findAndSelectPlaylistContaining(_ presentationUUID: String, itemUUID: String = "", preferredPlaylistUUID: String? = nil) async {
        let ordered = playlists.sorted { a, _ in a.uuid == preferredPlaylistUUID }
        for exact in itemUUID.isEmpty ? [false] : [true, false] {
            for playlist in ordered {
                if let items = try? await api.fetchPlaylistItems(host: host, port: portInt, uuid: playlist.uuid),
                   items.contains(where: { $0.uuid == presentationUUID && (!exact || $0.itemUUID == itemUUID) }) {
                    selectedPlaylist = playlist
                    playlistItems = items
                    return
                }
            }
        }
    }

    func fetchSlideStatus() async {
        statusFetchID += 1
        let myFetchID = statusFetchID

        guard let status = try? await api.fetchSlideIndex(host: host, port: portInt) else {
            pollFailureCount += 1
            if pollFailureCount >= 5 {
                connectionHealthy = false
            }
            return
        }

        guard myFetchID == statusFetchID else { return }

        // Observable notifies on every assignment, even of an equal value, and each notification
        // re-renders the views reading it - so only write when something changed.
        if pollFailureCount != 0 { pollFailureCount = 0 }
        if !connectionHealthy { connectionHealthy = true }

        await applySlideStatus(index: status.slideIndex, uuid: status.presentationUUID, viaPoll: true)
    }

    /// A slide change pushed by ProPresenter. It carries the whole status, so nothing is fetched.
    private func handleStreamSlide(index: Int, uuid: String?) {
        statusFetchID += 1   // any poll still in flight is now older than this
        if pollFailureCount != 0 { pollFailureCount = 0 }
        if !connectionHealthy { connectionHealthy = true }
        Task { await applySlideStatus(index: index, uuid: uuid, viaPoll: false) }
    }

    /// ProPresenter's live playlist item changed. If it isn't the one being followed, follow it.
    private func handleStreamPlaylistActive(itemUUID: String?) {
        Task {
            await refreshAnnouncementLayer()
            if let itemUUID, itemUUID != liveItemUUID {
                await fetchActivePresentation()
            }
        }
    }

    private func applySlideStatus(index triggerIdx: Int, uuid statusUUID: String?, viaPoll: Bool) async {
        lastSlideStatus = (triggerIdx, statusUUID)
        let previousUUID = livePresentationUUID
        rejoinLiveIfViewingIt()
        remapLiveSlide()

        guard let uuid = statusUUID else { return }
        livePresentationUUID = uuid
        if uuid != previousUUID {
            // Show the new live item straight away from what is already cached; the real fetch below
            // then confirms it. Skipped when the user is deliberately on another item.
            if !userOverrodeSelection, let row = liveRow(for: uuid),
               var cached = presentationCache["\(row.uuid)|\(row.arrangementUUID ?? "")"],
               selectedPresentation?.listID != row.listID {
                cached.itemUUID = row.itemUUID
                cached.playlistUUID = row.playlistUUID
                cached.playlistItemIndex = row.playlistItemIndex
                selectedPresentation = cached
                remapLiveSlide()
            }
            await fetchActivePresentation()
        } else if viaPoll, !statusStream.isReceiving, await liveItemChanged() {
            // A different row of the same presentation went live (a song that appears twice). Only
            // needed when polling; the stream reports the item change itself.
            await fetchActivePresentation()
        }
    }

    /// Works out which slide of the presentation on screen the last reported cue is, accounting for
    /// arrangements that repeat or skip slides. Re-run whenever the presentation on screen changes, since
    /// a pushed status isn't repeated.
    private func remapLiveSlide() {
        guard let status = lastSlideStatus else { return }
        // Our own click is already shown; a status that was in flight before it must not undo that.
        let recentTrigger = lastUserTrigger.map { ContinuousClock.now - $0 < .milliseconds(500) } ?? false
        guard !recentTrigger else { return }
        if let pres = selectedPresentation,
           pres.uuid == (status.uuid ?? livePresentationUUID),
           let candidates = pres.triggerToDisplayMap[status.index],
           !candidates.isEmpty {
            let mapped = candidates.first(where: { $0 >= liveSlideIndex }) ?? candidates.first!
            if liveSlideIndex != mapped { liveSlideIndex = mapped }
        } else if liveSlideIndex != status.index {
            liveSlideIndex = status.index
        }
    }

    /// Being on the live item *is* following it. Without this, an item opened ahead of time and then
    /// started (from here or from ProPresenter) kept its "browsing" flag, so when ProPresenter moved
    /// on afterwards the view stayed behind with no live slide to outline.
    private func rejoinLiveIfViewingIt() {
        if userOverrodeSelection, isViewingLivePresentation { userOverrodeSelection = false }
    }

    /// Asks ProPresenter which playlist item is live, at most about once a second, and reports whether
    /// it differs from the one the app is following.
    private func liveItemChanged() async -> Bool {
        guard !liveItemUUID.isEmpty else { return false }
        if let last = lastItemCheck, ContinuousClock.now - last < .milliseconds(900) { return false }
        lastItemCheck = .now
        guard let result = try? await api.fetchActivePlaylistItem(host: host, port: portInt),
              let item = result.item.asPresentation()?.itemUUID else { return false }
        return item != liveItemUUID
    }

    // MARK: - Selection (read-only, never pushes state)

    func selectPresentation(_ presentation: Presentation) async {
        // Compare by listID, not uuid: a playlist can hold the same presentation twice
        // (e.g. an announcement loop before and after another item), and those rows are
        // distinct entries. Keying on uuid made the second copy unselectable.
        if presentation.listID == selectedPresentation?.listID { return }
        userOverrodeSelection = !isLive(presentation)
        await loadPresentation(presentation)
    }

    private func loadPresentation(_ presentation: Presentation) async {
        if presentation.uuid == selectedPresentation?.uuid &&
           presentation.listID == selectedPresentation?.listID { return }

        let cacheKey = "\(presentation.uuid)|\(presentation.arrangementUUID ?? "")"

        if var cached = presentationCache[cacheKey] {
            cached.itemUUID = presentation.itemUUID
            cached.playlistUUID = presentation.playlistUUID
            cached.playlistItemIndex = presentation.playlistItemIndex
            selectedPresentation = cached
            // Shown at once, but it may be stale (edited in ProPresenter since it was cached): check.
            Task { await refreshSelectedPresentation() }
            return
        }

        if presentation.uuid == livePresentationUUID {
            do {
                var full = try await api.fetchActivePresentation(host: host, port: portInt, arrangementUUID: presentation.arrangementUUID)
                full.itemUUID = presentation.itemUUID
                full.playlistUUID = presentation.playlistUUID
                full.playlistItemIndex = presentation.playlistItemIndex
                presentationCache[cacheKey] = full
                selectedPresentation = full
                return
            } catch { }
        }

        do {
            var full = try await api.fetchPresentation(host: host, port: portInt, uuid: presentation.uuid, arrangementUUID: presentation.arrangementUUID)
            full.itemUUID = presentation.itemUUID
            full.playlistUUID = presentation.playlistUUID
            full.playlistItemIndex = presentation.playlistItemIndex
            presentationCache[cacheKey] = full
            selectedPresentation = full
        } catch {
            selectedPresentation = await thumbnailOnlyPresentation(for: presentation) ?? presentation
        }
    }

    /// ProPresenter refuses to serve the document for some playlist items (HTTP 404) even though
    /// they play fine and their thumbnails are available. Rather than show an empty grid, build the
    /// slide list from those thumbnails. Not cached, so a later selection retries the real document.
    private func thumbnailOnlyPresentation(for presentation: Presentation) async -> Presentation? {
        guard let playlistUUID = presentation.playlistUUID, let itemIndex = presentation.playlistItemIndex else { return nil }
        let count = await api.countPlaylistThumbnails(host: host, port: portInt, playlistUUID: playlistUUID, itemIndex: itemIndex)
        guard count > 0 else { return nil }
        var preview = presentation
        preview.slides = (0..<count).map {
            Slide(id: $0, text: "", notes: "", enabled: true, groupName: "", thumbnailIndex: $0, triggerIndex: nil)
        }
        preview.previewOnly = true
        return preview
    }

    /// Whether a slide can actually be fired from the current screen. Normal presentations need a
    /// library trigger index; a preview-only one has none, so it only responds once it is live
    /// (when the cue-relative index is what the active-cue endpoint takes).
    func isPlayable(_ slide: Slide) -> Bool {
        guard let pres = selectedPresentation else { return false }
        if pres.previewOnly { return isViewingLivePresentation && slide.thumbnailIndex != nil }
        return slide.triggerIndex != nil
    }

    // MARK: - Actions (only called by explicit user interaction)

    func triggerSlide(at index: Int) async {
        // Starting an item takes ProPresenter a moment; a click that arrives meanwhile waits for it,
        // since a trigger sent too early lands on the previous item or is dropped.
        await startTask?.value

        guard !inputLocked, let pres = selectedPresentation,
              let slide = pres.slides[safe: index] else { return }

        // Two different routes depending on whether this presentation is already the one live:
        // - Already live: the arrangement-scoped active-cue endpoint. It respects whatever arrangement
        //   made this presentation active (the playlist's pin) and can address an individual repeated
        //   slide. `index` is `thumbnailIndex`, the cue-relative position - the same numbering the
        //   grid's thumbnails use.
        // - Starting a different item: through its *playlist item*, never the library presentation.
        //   Triggering the library copy ("the lyrics source") left ProPresenter with no active playlist
        //   item and its window on the wrong entry. Instead the playlist item is focused (without
        //   triggering anything) and its cue is triggered, which starts exactly that playlist row with
        //   its own arrangement - no opening slide flashes first - and leaves ProPresenter's window on
        //   it. Verified against a live ProPresenter: same slide as the active-cue route, correct item.
        //   Only an item with no playlist context falls back to the library route, addressed by
        //   `triggerIndex` (see the comment on `apiTriggerIndex` in `ProPresenterAPI.mapPayload`).
        let isAlreadyLive = isLive(pres)
        let playlistRoute: (playlist: String, item: Int, cue: Int)? = {
            guard !isAlreadyLive, let playlist = pres.playlistUUID, let item = pres.playlistItemIndex,
                  let cue = slide.thumbnailIndex else { return nil }
            return (playlist, item, cue)
        }()
        guard let apiIndex = isAlreadyLive ? slide.thumbnailIndex : (playlistRoute?.cue ?? slide.triggerIndex) else { return }

        let previousLiveSlide = liveSlideIndex
        liveSlideIndex = index
        // Image loads wait out the next moment: the next click is probably coming.
        ThumbnailLoader.shared.noteTrigger()
        livePresentationUUID = pres.uuid
        liveItemUUID = pres.itemUUID ?? ""
        if let playlist = pres.playlistUUID { livePlaylistUUID = playlist }
        rejoinLiveIfViewingIt()
        lastUserTrigger = .now

        if isAlreadyLive {
            // The request goes out first; the haptic (whose engine can take a moment to wake) follows.
            let host = self.host, port = portInt
            let request = Task { [api] in try? await api.triggerActiveCue(host: host, port: port, index: apiIndex) }
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            _ = await request.value
        } else if let route = playlistRoute {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            let host = self.host, port = portInt, uuid = pres.uuid, itemUUID = pres.itemUUID
            let work = Task { [api] in
                let focused = await api.focusPlaylistItem(host: host, port: port, playlistUUID: route.playlist, itemIndex: route.item, itemUUID: itemUUID)
                guard focused else { return false }
                try? await api.triggerFocusedCue(host: host, port: port, index: route.cue)
                await api.waitUntilStarted(host: host, port: port, presentationUUID: uuid, cue: route.cue)
                return true
            }
            startTask = Task { _ = await work.value }
            let started = await work.value
            if !started {
                // ProPresenter's focus didn't land on that playlist item, so nothing was triggered;
                // show what it is actually doing again.
                liveSlideIndex = previousLiveSlide
                lastUserTrigger = nil
                await fetchActivePresentation()
            }
        } else {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            try? await api.triggerSlide(host: host, port: portInt, uuid: pres.uuid, index: apiIndex)
        }
    }

    func triggerNext() async {
        guard let pres = selectedPresentation else { return }
        let currentIndex = isViewingLivePresentation ? liveSlideIndex : -1
        guard let next = pres.slides.first(where: { $0.index > currentIndex && $0.enabled && isPlayable($0) }) else {
            // Past the last slide of the live item: Next brings up the next item in the playlist
            // without playing it, and the following Next plays that item's first slide.
            if isViewingLivePresentation, !inputLocked { await selectNextPresentation() }
            return
        }
        await triggerSlide(at: next.index)
    }

    func triggerPrevious() async {
        guard let pres = selectedPresentation else { return }
        let currentIndex = isViewingLivePresentation ? liveSlideIndex : pres.slides.count
        guard let prev = pres.slides.last(where: { $0.index < currentIndex && $0.enabled && isPlayable($0) }) else { return }
        await triggerSlide(at: prev.index)
    }

    func goToLive() async {
        guard !livePresentationUUID.isEmpty else { return }
        userOverrodeSelection = false
        if let liveItem = liveRow(for: livePresentationUUID) {
            await loadPresentation(liveItem)
        } else {
            await fetchActivePresentation()
        }
    }

    func selectNextPresentation() async {
        guard let current = selectedPresentation,
              let idx = playlistItems.firstIndex(where: { $0.listID == current.listID }),
              idx + 1 < playlistItems.count else { return }
        await selectPresentation(playlistItems[idx + 1])
    }

    func selectPreviousPresentation() async {
        guard let current = selectedPresentation,
              let idx = playlistItems.firstIndex(where: { $0.listID == current.listID }),
              idx > 0 else { return }
        await selectPresentation(playlistItems[idx - 1])
    }

    /// The slide on screen, then the ones Next and Previous lead to, then the one after next - in the
    /// order their pictures are most likely to be needed. On an item that isn't live yet, Next starts
    /// its first slide.
    var slidesToPreload: [Slide] {
        guard let pres = selectedPresentation else { return [] }
        let currentIndex = isViewingLivePresentation ? liveSlideIndex : -1
        let playable = pres.slides.filter { $0.enabled && isPlayable($0) }
        let next = playable.filter { $0.index > currentIndex }.prefix(2)
        let previous = playable.last { $0.index < currentIndex }
        return [currentSlide, next.first, previous, next.dropFirst().first].compactMap { $0 }
    }

    func thumbnailURL(for slide: Slide?, quality: Int? = nil) -> URL? {
        guard let slide, let pres = selectedPresentation else { return nil }
        // Prefer the arrangement-scoped playlist endpoint: it respects the playlist's pinned
        // arrangement (including repeated slides), unlike the presentation-scoped fallback
        // below, which only respects the presentation's library arrangement selection.
        if let playlistUUID = pres.playlistUUID, let itemIndex = pres.playlistItemIndex,
           let cueIndex = slide.thumbnailIndex {
            return api.thumbnailURL(host: host, port: portInt, playlistUUID: playlistUUID, itemIndex: itemIndex, cueIndex: cueIndex, quality: quality)
        }
        guard let index = slide.triggerIndex ?? slide.thumbnailIndex else { return nil }
        return api.thumbnailURL(host: host, port: portInt, uuid: pres.uuid, index: index, quality: quality)
    }

    /// Loads the macro list (read-only).
    func fetchMacros() async {
        guard isConnected, !host.isEmpty else {
            macrosError = "Connect to ProPresenter first."
            return
        }
        macrosLoading = true
        defer { macrosLoading = false }
        do {
            macros = try await api.fetchMacros(host: host, port: portInt)
            macrosError = nil
        } catch {
            macrosError = "Couldn't load macros from ProPresenter."
        }
    }

    /// Runs one macro. The only caller is the confirmation flow in `MacrosView`.
    func runMacro(_ macro: Macro) async -> Bool {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        return (try? await api.triggerMacro(host: host, port: portInt, uuid: macro.uuid)) ?? false
    }

    func openStreamDeck() {
        if showSettings {
            pendingStreamDeck = true
            showSettings = false
        } else {
            showStreamDeck = true
        }
    }

    func testCompanion() async -> Bool {
        await CompanionDeck.probe(host: companionHostTrimmed, port: companionPortInt)
    }
}
