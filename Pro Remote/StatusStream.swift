import Foundation

/// ProPresenter's push channel (`POST /v1/status/updates`): one long-lived response that streams the
/// current value of each subscribed endpoint the moment it changes. The app used to learn about slide
/// changes by asking once a second, so a slide run from ProPresenter showed up here up to a second (plus
/// a round trip) late. Here the new slide arrives as it happens, already containing the index.
///
/// The stream also carries `timer/system_time` every second, which doubles as a heartbeat: if nothing
/// at all arrives for a few seconds the connection is treated as dead and re-opened.
@MainActor
final class StatusStream {
    /// The live slide: cue index, presentation uuid (nil when nothing is live), total cue count.
    var onSlideIndex: ((_ index: Int, _ presentationUUID: String?, _ totalCues: Int?) -> Void)?
    /// The live playlist item changed (or was first reported).
    var onPlaylistActive: ((_ itemUUID: String?, _ playlistUUID: String?) -> Void)?
    /// Which layers have content.
    var onLayers: ((_ announcements: Bool) -> Void)?
    /// The live presentation was re-sent: its content may have been edited (slides added, removed,
    /// reordered). Not called for the first copy after connecting.
    var onPresentationChanged: (() -> Void)?

    /// True while data is arriving. Polling slows down while this is true.
    private(set) var isReceiving = false

    private var task: Task<Void, Never>?
    private var lastReceived = ContinuousClock.now
    private let endpoints = ["presentation/slide_index", "playlist/active", "status/layers", "presentation/current"]
    private var seenPresentation = false

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60 * 60 * 24
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func start(host: String, port: Int) {
        stop()
        task = Task { [weak self] in
            var delay = 1.0
            while !Task.isCancelled {
                guard let self else { return }
                let opened = await self.run(host: host, port: port)
                self.isReceiving = false
                if Task.isCancelled { return }
                // Re-open quickly after a stream that was working; back off when it can't connect.
                delay = opened ? 1.0 : min(delay * 2, 8.0)
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isReceiving = false
    }

    /// Runs one stream until it ends, fails or goes quiet. Returns whether any data arrived.
    private func run(host: String, port: Int) async -> Bool {
        guard let url = URL(string: "http://\(host):\(port)/v1/status/updates"),
              let body = try? JSONSerialization.data(withJSONObject: endpoints) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        var gotData = false
        seenPresentation = false
        lastReceived = .now
        // The heartbeat watchdog: a stalled connection never throws on its own.
        let session = self.session
        let streaming = Task { [weak self] in
            do {
                let (bytes, response) = try await session.bytes(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
                var received = false
                for try await line in bytes.lines {
                    guard let self else { break }
                    self.lastReceived = .now
                    received = true
                    self.isReceiving = true
                    self.handle(line)
                }
                return received
            } catch {
                return false
            }
        }
        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                if ContinuousClock.now - self.lastReceived > .seconds(6) {
                    streaming.cancel()
                    return
                }
            }
        }
        gotData = await withTaskCancellationHandler {
            await streaming.value
        } onCancel: {
            streaming.cancel()
        }
        watchdog.cancel()
        return gotData
    }

    private func handle(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = root["url"] as? String else { return }

        switch url {
        case "presentation/slide_index":
            // `presentation_index` is null when nothing is live.
            let payload = (root["data"] as? [String: Any])?["presentation_index"] as? [String: Any]
            let uuid = (payload?["presentation_id"] as? [String: Any])?["uuid"] as? String
            onSlideIndex?(payload?["index"] as? Int ?? 0, uuid, payload?["total_cues"] as? Int)

        case "playlist/active":
            let presentation = (root["data"] as? [String: Any])?["presentation"] as? [String: Any]
            let item = (presentation?["item"] as? [String: Any])?["uuid"] as? String
            let playlist = (presentation?["playlist"] as? [String: Any])?["uuid"] as? String
            onPlaylistActive?(item, playlist)

        case "status/layers":
            if let layers = root["data"] as? [String: Any] {
                onLayers?(layers["announcements"] as? Bool ?? false)
            }

        case "presentation/current":
            // The first copy is the state at connect time; later ones mean something changed.
            if seenPresentation { onPresentationChanged?() }
            seenPresentation = true

        default:
            break
        }
    }
}
