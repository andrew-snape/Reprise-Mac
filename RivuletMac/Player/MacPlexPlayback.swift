// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Observation
import SwiftUI

/// A Plex item on the Mac player: timeline reports, skip markers and Up Next.
/// Ported from the iOS app; owned by `MacPlaybackController`.
@MainActor
@Observable
final class MacPlexPlayback {
    /// Off: Up Next waits at the end of an episode instead of counting down.
    static let autoPlayNextKey = "autoPlayNextEpisode"

    let player = AetherPlayer()
    private(set) var request: MacPlexPlaybackRequest
    private(set) var nextEpisode: PlexMetadata?
    private(set) var upNextCountdown: Int?
    private(set) var upNextDismissed = false
    /// Plex stream ids picked on a transcode; subtitle 0 is Off.
    private(set) var chosenAudioID: Int?
    private(set) var chosenSubtitleID: Int?
    /// The pane open above the controls, if any.
    var pane: MacPlayerPane?
    /// The item with its chapters and cast, fetched once the title is up.
    private(set) var detail: PlexMetadata?
    var chapters: [MacChapter] { MacChapter.list(from: detail) }

    private let plex: MacPlexSession
    private var skippedMarkerIDs: Set<String> = []
    private var lastReportBucket = -1
    private var reportedStopped = false
    /// Why the server ended this stream (dashboard Stop, paused too long); shown in place of playback.
    private(set) var serverStopReason: String?
    /// Paused timelines every 10 s, as Plex clients send, so the server can end a paused session.
    private var pausedTimelineTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var nextLookupTask: Task<Void, Never>?
    private var nextTask: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var longStallTask: Task<Void, Never>?
    private var stallTracker = StallTracker()
    private var stuckWatch = StuckPlaybackWatch()
    /// The player-menu pick; nil follows the Home or Away setting, item by item.
    private var sessionQuality: StreamingQuality?
    /// Plex stream ids a fresh load still has to select on the engine; subtitle 0 is Off.
    private var pendingEngineAudio: Int?
    private var pendingEngineSubtitle: Int?
    private var hasPlayed = false
    /// One switch of route per item: the file to a transcode, or a quality transcode to the file.
    private var didFallBack = false
    /// A fallback reload is under way: the failure that started it is not shown over it.
    private(set) var isFallingBack = false
    /// A passing note over the player, such as why a transcode plays instead of the file.
    private(set) var notice: MacPlayerNotice?
    private var noticeTask: Task<Void, Never>?
    /// The last position the stream played at, which a failure may have zeroed on the engine.
    private var lastPlayhead: TimeInterval = 0
    private var observationTasks: [Task<Void, Never>] = []

    init(request: MacPlexPlaybackRequest, plex: MacPlexSession) {
        self.request = request
        self.plex = plex
        observePlayer()
    }

    func begin() async {
        lookUpNextEpisode()
        await load()
    }

    /// The task ends once Plex has the stopped report, any scrobble and the transcoder stop.
    @discardableResult
    func end() -> Task<Void, Never> {
        countdownTask?.cancel()
        nextLookupTask?.cancel()
        nextTask?.cancel()
        reloadTask?.cancel()
        longStallTask?.cancel()
        observationTasks.forEach { $0.cancel() }
        pausedTimelineTask?.cancel()
        noticeTask?.cancel()
        let finish = finishItem(at: player.currentTime)
        let plex = plex
        let request = request
        // Repaint only after the stopped report and scrobble land.
        Task {
            await finish?.value
            await plex.watchStateDidChange()
        }
        let stopTranscode = Task { await plex.stopTranscode(request) }
        return Task {
            await finish?.value
            await stopTranscode.value
        }
    }

    // MARK: - Loading

    private func load(keepingTransport: Bool = false) async {
        hasPlayed = false
        stallTracker.noteSeekOrLoad(at: .now)
        // A transcode's text subtitle arrives as a WebVTT rendition nothing selects; the file
        // opens on its default tracks, so picks made on a transcode carry back.
        pendingEngineAudio = isTranscoding ? nil : chosenAudioID
        pendingEngineSubtitle = isTranscoding ? selectedSubtitleID : chosenSubtitleID
        // Away from home the server may refuse the file (a remote limit): its transcode plays instead.
        if await plex.openPlaySession(request), let step = fallBackToTranscode() {
            show(MacPlayerNotice(
                title: "Server Is Converting",
                detail: "The server won't play this file directly. It's sending \(step.label.replacingOccurrences(of: " ", with: "\u{00A0}")).",
                symbol: "server.rack"))
            return
        }
        try? await player.load(
            url: request.url,
            headers: request.headers,
            startTime: request.startTime,
            externalSubtitles: request.sidecarSubtitles,
            audioStreamIndex: openingAudioStreamIndex,
            maxAudioChannels: isTranscoding ? nil : widestAudioChannels,
            keepingTransport: keepingTransport
        )
    }

    /// The most channels any audio track of the file has; nil unless Plex gives every track's count.
    private var widestAudioChannels: Int? {
        let counts = plexStreams.filter(\.isAudio).map(\.channels)
        guard !counts.isEmpty, !counts.contains(nil) else { return nil }
        return counts.compactMap { $0 }.max()
    }

    /// The container stream a direct-play file opens on: the pick carried in, else Plex's
    /// selected audio (the account's language, or a pick made in any Plex app). Switching once
    /// the engine lists its tracks would rebuild the load and serve Dolby Vision as HDR10.
    private var openingAudioStreamIndex: Int? {
        guard !isTranscoding else { return nil }
        guard let id = chosenAudioID ?? request.selectedPlexStreamID(streamType: 2) else { return nil }
        return plexStreams.first { $0.isAudio && $0.id == id }?.index
    }

    func retry() {
        Task { await player.retry() }
    }

    /// Fetches the playing item's full metadata. The item changes with Up Next.
    func loadDetail() async {
        let item = request.item
        detail = nil
        let full = try? await plex.metadata(for: item)
        guard !Task.isCancelled, item.ratingKey == request.item.ratingKey else { return }
        detail = full
    }

    // MARK: - Quality

    var qualityLabel: String {
        let playing = request.plan.step?.label ?? "Original"
        return request.quality == .auto ? "Auto · \(playing)" : playing
    }

    func switchQuality(_ quality: StreamingQuality) {
        guard quality != request.quality else { return }
        sessionQuality = quality
        reload(quality: quality)
    }

    /// Swaps the stream in place, keeping the player on screen.
    /// `plan` skips the decision. A transcode starts on `streams`, else on the file's playing tracks.
    private func reload(
        quality: StreamingQuality,
        plan: StreamPlan? = nil,
        at time: TimeInterval? = nil,
        streams: (audio: Int?, subtitle: Int?)? = nil,
        isFallback: Bool = false
    ) {
        reloadTask?.cancel()
        isFallingBack = isFallback
        longStallTask?.cancel()
        let previous = request
        let time = time ?? player.pendingSeekTarget ?? player.currentTime
        let plex = plex
        // A file that never listed its tracks (a failed start) has no picks to carry.
        let picks = streams ?? (previous.plan == .original && !player.audioTracks.isEmpty ? enginePicksAsPlexIDs() : nil)
        reloadTask = Task { [weak self] in
            defer { if isFallback, !Task.isCancelled { self?.isFallingBack = false } }
            guard let next = try? await plex.playback(reloading: previous, quality: quality, plan: plan, at: time),
                  let self, !Task.isCancelled else { return }
            // Same plan from a menu change: only the choice moves.
            if plan == nil, streams == nil, next.plan == previous.plan {
                var kept = previous
                kept.quality = next.quality
                kept.measuredKbps = next.measuredKbps
                kept.measuredAt = next.measuredAt
                request = kept
                return
            }
            // Plex reads the part's selection when the session starts, which is the first fetch.
            if next.plan != .original, let picks {
                await plex.selectStream(audioID: picks.audio, subtitleID: picks.subtitle, in: previous)
                guard !Task.isCancelled else { return }
                if let audio = picks.audio { chosenAudioID = audio }
                if let subtitle = picks.subtitle { chosenSubtitleID = subtitle }
            }
            Task { await plex.stopTranscode(previous) }
            request = next
            await load(keepingTransport: true)
        }
    }

    /// A clock the user wants moving that stops: nudged at 20 s, then the other route, or a
    /// reload, 20 s later. The engine's own retries can leave it paused for good.
    private func watchForStuckPlayback() {
        let watching = serverStopReason == nil && !isFallingBack && hasPlayed
            && player.userIntendsToPlay && !player.isStarting
            && (player.state == .playing || player.state == .paused)
        switch stuckWatch.tick(now: .now, position: player.currentTime, watching: watching) {
        case .kick:
            let time = player.currentTime
            print("[Playback] Stuck at \(Int(time))s, nudging")
            Task {
                await player.seek(to: time + 0.1)
                // The viewer may have paused while the seek ran.
                if player.userIntendsToPlay { player.play() }
            }
        case .giveUp:
            print("[Playback] Still stuck at \(Int(player.currentTime))s, changing route")
            if fallBackToTranscode() == nil, !fallBackToOriginal() { retry() }
        case .moving, .waiting:
            break
        }
    }

    /// Auto only: two stalls in a minute, or one that lasts, drops a step.
    private func stallChanged(_ stalled: Bool) {
        longStallTask?.cancel()
        guard stalled, request.quality == .auto else { return }
        switch stallTracker.bufferingStarted(at: .now) {
        case .ignored:
            break
        case .stepDown:
            stepDown()
        case .counted:
            longStallTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(StallTracker.longStall))
                guard !Task.isCancelled else { return }
                self?.stepDown()
            }
        }
    }

    private func stepDown() {
        // The file took over from a failed transcode: stepping down would only fail again.
        guard !(didFallBack && request.plan == .original),
              let step = QualityDecision.stepDown(from: request.plan, sourceKbps: request.sourceKbps) else { return }
        stallTracker.noteStepDown()
        print("[Quality] Stalling, stepping down to \(step.label)")
        reload(quality: .auto, plan: .transcode(step))
    }

    /// The server lists the playing version but its file is gone (`checkFiles`): nothing will play it.
    var fileIsMissing: Bool { request.item.Media?.first?.isMissing == true }

    /// Where a failed stream resumes: the last playhead it reached, or the start it never left.
    private var resumeAfterFailure: TimeInterval {
        hasPlayed ? lastPlayhead : request.startTime ?? 0
    }

    /// The file failing, at start or mid-play, or refused, gets one retry as a transcode at the
    /// quality setting's step (Original takes the top step).
    @discardableResult
    private func fallBackToTranscode() -> QualityStep? {
        guard request.plan == .original, !didFallBack, !fileIsMissing else { return nil }
        didFallBack = true
        let step = QualityDecision.fallbackStep(setting: request.quality, measuredKbps: request.measuredKbps)
        reload(quality: request.quality, plan: .transcode(step), at: resumeAfterFailure, isFallback: true)
        return step
    }

    /// A transcode chosen by quality (Auto's step, a set step) failing, at start or mid-play, gives
    /// way to the file at the playhead, and Auto steps down no more for this item. A relay has no file route.
    @discardableResult
    private func fallBackToOriginal() -> Bool {
        guard request.plan.step != nil, !didFallBack, !fileIsMissing,
              !PlexRelay.isRelayURL(request.serverURL) else { return false }
        didFallBack = true
        reload(quality: request.quality, plan: .original, at: resumeAfterFailure, isFallback: true)
        return true
    }

    private func show(_ notice: MacPlayerNotice) {
        self.notice = notice
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: - Tracks

    private var isTranscoding: Bool { request.plan != .original }

    /// A transcode lists the part's Plex streams; the file's own tracks otherwise.
    var audioTracks: [AetherPlayer.Track] {
        isTranscoding ? request.plexTracks(streamType: 2) : player.audioTracks
    }

    var selectedAudioID: Int? {
        isTranscoding ? chosenAudioID ?? request.selectedPlexStreamID(streamType: 2) : player.currentAudioTrackId
    }

    var subtitleTracks: [AetherPlayer.Track] {
        isTranscoding ? request.plexTracks(streamType: 3) : player.subtitleTracks
    }

    var selectedSubtitleID: Int? {
        guard isTranscoding else { return player.currentSubtitleTrackId }
        guard let chosenSubtitleID else { return request.selectedPlexStreamID(streamType: 3) }
        return chosenSubtitleID == 0 ? nil : chosenSubtitleID
    }

    /// On a transcode the server renders the tracks, so a change restarts it at the playhead.
    func selectAudio(_ id: Int) {
        guard isTranscoding else { return player.selectAudioTrack(id: id) }
        chosenAudioID = id
        reload(quality: request.quality, plan: request.plan, streams: (id, nil))
    }

    func selectSubtitle(_ id: Int?) {
        guard isTranscoding else { return player.selectSubtitleTrack(id: id) }
        chosenSubtitleID = id ?? 0
        reload(quality: request.quality, plan: request.plan, streams: (nil, id ?? 0))
    }

    private var plexStreams: [PlexStream] { request.item.Media?.first?.Part?.first?.Stream ?? [] }

    /// The engine's playing tracks as Plex stream ids. Embedded tracks join on the container
    /// stream index, sidecars on language. Subtitle 0 is Off.
    private func enginePicksAsPlexIDs() -> (audio: Int?, subtitle: Int?) {
        let streams = plexStreams
        let audio = player.currentAudioTrackId.flatMap { id in streams.first { $0.isAudio && $0.index == id }?.id }
        guard let subtitleID = player.currentSubtitleTrackId else { return (audio, 0) }
        let embedded = streams.first { $0.isSubtitle && $0.key == nil && $0.index == subtitleID }
        let language = player.subtitleTracks.first { $0.id == subtitleID }?.language
        let sidecar = streams.first {
            $0.isSubtitle && $0.key != nil && Self.sameLanguage($0.languageCode ?? $0.language, language)
        }
        return (audio, (embedded ?? sidecar)?.id)
    }

    /// Selects the pending Plex picks once the engine lists tracks they can map to.
    private func applyPendingEngineTracks() {
        let streams = plexStreams
        if let id = pendingEngineAudio, let index = streams.first(where: { $0.id == id })?.index,
           player.audioTracks.contains(where: { $0.id == index }) {
            pendingEngineAudio = nil
            // Usually already opened on it (`openingAudioStreamIndex`); a switch rebuilds the session.
            if player.currentAudioTrackId != index { player.selectAudioTrack(id: index) }
        }
        guard let id = pendingEngineSubtitle, !player.subtitleTracks.isEmpty else { return }
        guard id != 0, let stream = streams.first(where: { $0.id == id }) else {
            pendingEngineSubtitle = nil
            if id == 0 { player.selectSubtitleTrack(id: nil) }
            return
        }
        let tracks = player.subtitleTracks
        let language = stream.languageCode ?? stream.language
        let match: AetherPlayer.Track? = if isTranscoding || stream.key != nil {
            tracks.first { Self.sameLanguage($0.language, language) } ?? (tracks.count == 1 ? tracks.first : nil)
        } else {
            tracks.first { $0.id == stream.index }
        }
        guard let match else { return }
        pendingEngineSubtitle = nil
        player.selectSubtitleTrack(id: match.id)
    }

    /// "eng" and "en" are the same language.
    private static func sameLanguage(_ a: String?, _ b: String?) -> Bool {
        func key(_ code: String?) -> String? {
            guard let code, !code.isEmpty else { return nil }
            return Locale.Language(identifier: code).languageCode?.identifier(.alpha2) ?? code.lowercased()
        }
        guard let a = key(a), let b = key(b) else { return false }
        return a == b
    }

    // MARK: - Plex reporting

    /// Reports on every transport change and after seeks land, plus every
    /// 10 s of playback; `.ended` reports stopped and scrobbles.
    private func observePlayer() {
        watch({ [player] in player.state }) { [weak self] state in self?.stateChanged(state) }
        watch({ [player] in player.currentTime }, removingDuplicates: false) { [weak self] time in self?.tick(time) }
        watch({ [player] in player.audioTracks }) { [weak self] _ in self?.applyPendingEngineTracks() }
        watch({ [player] in player.subtitleTracks }) { [weak self] _ in self?.applyPendingEngineTracks() }
        watch({ [player] in player.isStalled }) { [weak self] in self?.stallChanged($0) }

        observationTasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.watchForStuckPlayback()
            }
        })

        // A seek buffers by design; the grace runs from its start and from its landing.
        var firstSeekValue = true
        watch({ [player] in player.pendingSeekTarget }) { [weak self] target in
            self?.stallTracker.noteSeekOrLoad(at: .now)
            defer { firstSeekValue = false }
            guard let self, !firstSeekValue, target == nil else { return }
            self.report(self.player.state == .playing ? "playing" : "paused")
        }
    }

    /// Runs `handle` with `read`'s value now and after each change; `end()` stops it.
    private func watch<Value: Equatable & Sendable>(
        _ read: @escaping @MainActor @Sendable () -> Value,
        removingDuplicates: Bool = true,
        _ handle: @escaping @MainActor (Value) -> Void
    ) {
        observationTasks.append(Task {
            var last: Value?
            for await value in Observations(read) {
                if removingDuplicates, value == last { continue }
                last = value
                handle(value)
            }
        })
    }

    private func stateChanged(_ state: AetherPlayer.State) {
        switch state {
        case .playing:
            hasPlayed = true
            reportedStopped = false
            pausedTimelineTask?.cancel()
            report("playing")
        case .paused:
            report("paused")
            startPausedTimeline()
        case .ended:
            finishItem(at: max(player.duration, player.currentTime))
            startUpNextCountdown()
        case .failed:
            if fallBackToTranscode() == nil { fallBackToOriginal() }
        default:
            break
        }
    }

    private func tick(_ time: TimeInterval) {
        // A load's clock reads 0 until it starts; an intro at 0 must not fire mid-reload.
        if !player.isStarting { evaluateAutoSkip(at: time) }
        guard player.state == .playing else { return }
        if time > 0, !player.isStarting { lastPlayhead = time }
        let bucket = Int(time) / 10
        if bucket != lastReportBucket {
            lastReportBucket = bucket
            report("playing")
        }
    }

    private func report(_ state: String) {
        // A session must open with "playing": the engine holds paused while loading, and a
        // "paused" first makes Plex fire media.pause and never media.play (#433).
        guard !reportedStopped, state != "paused" || hasPlayed else { return }
        let request = request
        let time = player.currentTime
        let plex = plex
        Task { [weak self] in
            guard let reason = await plex.reportProgress(for: request, time: time, state: state),
                  let self, self.request.id == request.id, !self.reportedStopped else { return }
            self.endForServerTermination(reason)
        }
    }

    private func startPausedTimeline() {
        pausedTimelineTask?.cancel()
        pausedTimelineTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.report("paused")
            }
        }
    }

    /// The server stopped this stream: stop here and show its reason, with nothing to retry.
    private func endForServerTermination(_ reason: String) {
        reportedStopped = true
        pausedTimelineTask?.cancel()
        player.stop()
        serverStopReason = reason
    }

    /// Stopped, then a scrobble when the viewer got past the watched ceiling.
    @discardableResult
    private func finishItem(at time: TimeInterval) -> Task<Void, Never>? {
        guard !reportedStopped else { return nil }
        reportedStopped = true
        let request = request
        let plex = plex
        let runtime = player.duration > 0 ? player.duration : request.item.durationSeconds
        let watched = (WatchProgressPolicy.progress(offsetSeconds: time, runtimeSeconds: runtime) ?? 0)
            >= WatchProgressPolicy.completionThreshold
        return Task {
            await plex.reportProgress(for: request, time: time, state: "stopped")
            if watched { await plex.markWatched(request) }
        }
    }

    // MARK: - Markers

    var activeMarker: PlexMarker? {
        let time = player.currentTime
        return request.markers.first {
            !skippedMarkerIDs.contains($0.stableID) && time >= $0.start && time < $0.end
        }
    }

    private func evaluateAutoSkip(at time: TimeInterval) {
        guard let marker = activeMarker else { return }
        let key: String? = switch marker.type {
        case "intro": "autoSkipIntro"
        case "recap": "autoSkipRecap"
        case "commercial": "autoSkipAds"
        case "credits": "autoSkipCredits"
        default: nil
        }
        if let key, UserDefaults.standard.bool(forKey: key) { skip(marker) }
    }

    func skip(_ marker: PlexMarker) {
        skippedMarkerIDs.insert(marker.stableID)
        Task { await player.seek(to: marker.end) }
    }

    // MARK: - Up Next

    /// Near the end: inside the credits marker, or the last 30 s.
    var isNearEnd: Bool {
        if activeMarker?.type == "credits" { return true }
        let duration = player.duration
        return duration > 60 && player.currentTime >= duration - 30
    }

    private func lookUpNextEpisode() {
        nextLookupTask?.cancel()
        let episode = request.item
        let request = request
        let plex = plex
        nextLookupTask = Task { [weak self] in
            let next = await plex.nextEpisode(after: episode, in: request)
            guard !Task.isCancelled else { return }
            self?.nextEpisode = next
        }
    }

    private func startUpNextCountdown() {
        guard nextEpisode != nil, !upNextDismissed,
              UserDefaults.standard.object(forKey: Self.autoPlayNextKey) as? Bool ?? true else { return }
        countdownTask?.cancel()
        upNextCountdown = 5
        countdownTask = Task { [weak self] in
            while let remaining = self?.upNextCountdown, remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.upNextCountdown = remaining - 1
            }
            guard !Task.isCancelled else { return }
            self?.playNext()
        }
    }

    func cancelUpNext() {
        countdownTask?.cancel()
        upNextCountdown = nil
        upNextDismissed = true
    }

    func playNext() {
        guard let next = nextEpisode else { return }
        countdownTask?.cancel()
        upNextCountdown = nil
        finishItem(at: player.currentTime)
        nextTask?.cancel()
        reloadTask?.cancel()
        longStallTask?.cancel()
        let previous = request
        nextTask = Task { [weak self] in
            // Up Next keeps the player-menu pick, else decides Home or Away again; a fresh reading is reused.
            guard let self,
                  let nextRequest = try? await self.plex.playback(for: next, quality: self.sessionQuality, previous: previous),
                  !Task.isCancelled else { return }
            let plex = plex
            Task { await plex.stopTranscode(previous) }
            request = nextRequest
            chosenAudioID = nil
            chosenSubtitleID = nil
            didFallBack = false
            lastPlayhead = 0
            notice = nil
            stallTracker = StallTracker()
            nextEpisode = nil
            upNextDismissed = false
            skippedMarkerIDs = []
            lastReportBucket = -1
            reportedStopped = false
            lookUpNextEpisode()
            await load()
        }
    }
}

/// A passing note over the player: a title, a line of detail and an SF Symbol.
struct MacPlayerNotice: Equatable {
    let title: String
    var detail: String?
    var symbol = "info.circle"
}
