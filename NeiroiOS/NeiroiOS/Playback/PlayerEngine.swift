import AVFoundation
import Foundation
import Observation
import YTMKit

/// Dual-deck `AVPlayer` audio engine for iOS with smooth crossfade, Opus/AAC streaming, loudness
/// normalization, radio autoplay continuation, sleep timer, playback reporting, and queue persistence.
@MainActor @Observable
final class PlayerEngine {
    enum SleepTimerOption: Hashable, Identifiable {
        case off
        case minutes(Int)
        case endOfTrack

        var id: String {
            switch self {
            case .off: "off"
            case .minutes(let m): "min_\(m)"
            case .endOfTrack: "end"
            }
        }
    }

    private static let queueStorageKey = "neiro.ios.savedQueue"
    private static let indexStorageKey = "neiro.ios.savedIndex"
    private static let crossfadeStorageKey = "neiro.ios.crossfadeSeconds"
    private static let opusStorageKey = "neiro.ios.preferOpus"
    private static let qualityStorageKey = "neiro.ios.audioQuality"
    private static let speedStorageKey = "neiro.ios.playbackSpeed"
    private static let eqPresetStorageKey = "neiro.ios.eqPreset"
    private static let eqGainsStorageKey = "neiro.ios.eqCustomGains"
    private static let loudnessStorageKey = "neiro.ios.normalizeLoudness"
    private static let autoplayStorageKey = "neiro.ios.autoplay"

    static let speedOptions: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    let ytm: YTMClient

    private(set) var queue: [QueueItem] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var isLive = false
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var errorMessage: String?
    private(set) var activeQualityBadge: String?

    var shuffleEnabled = false
    var repeatMode: RepeatMode = .off
    var autoplayEnabled: Bool {
        didSet { UserDefaults.standard.set(autoplayEnabled, forKey: Self.autoplayStorageKey) }
    }
    var crossfadeSeconds: Double {
        didSet {
            let clamped = min(max(crossfadeSeconds, 0), 12)
            if clamped != crossfadeSeconds { crossfadeSeconds = clamped }
            UserDefaults.standard.set(clamped, forKey: Self.crossfadeStorageKey)
        }
    }
    var playbackSpeed: Float {
        didSet {
            let clamped = min(max(playbackSpeed, 0.5), 2.0)
            if clamped != playbackSpeed { playbackSpeed = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Self.speedStorageKey)
            applyPlaybackSpeedToDecks()
            syncNowPlaying()
        }
    }
    var eqPreset: EQPreset {
        didSet {
            guard oldValue != eqPreset else { return }
            UserDefaults.standard.set(eqPreset.rawValue, forKey: Self.eqPresetStorageKey)
            if eqPreset != .custom {
                eqGains = eqPreset.defaultGains
            } else {
                eqDSP.setGains(eqGains)
            }
            handleEQModeTransition(wasActive: oldValue != .flat, isActive: eqPreset != .flat)
        }
    }
    var eqGains: [Double] {
        didSet {
            guard eqGains.count == 5 else { return }
            eqDSP.setGains(eqGains)
            if eqPreset == .custom {
                UserDefaults.standard.set(eqGains, forKey: Self.eqGainsStorageKey)
            }
        }
    }
    var isEQActive: Bool {
        eqPreset != .flat && eqGains.contains { abs($0) > 0.05 }
    }
    var audioQuality: AudioQuality {
        didSet {
            guard oldValue != audioQuality else { return }
            UserDefaults.standard.set(audioQuality.rawValue, forKey: Self.qualityStorageKey)
            preloadedNext = nil
            if let song = current, decks[activeDeck].currentItem != nil {
                let resumeAt = position
                let shouldAutoPlay = isPlaying
                Task { [weak self] in
                    await self?.reloadCurrentAt(resumeAt, song: song, forceDirectFallback: false, shouldPlay: shouldAutoPlay)
                }
            }
            schedulePreloadNext()
        }
    }
    var normalizeLoudness: Bool {
        didSet {
            UserDefaults.standard.set(normalizeLoudness, forKey: Self.loudnessStorageKey)
            applyVolumeToActiveDeck()
        }
    }

    private(set) var sleepTimerOption: SleepTimerOption = .off
    private(set) var sleepTimerRemaining: TimeInterval?

    var current: QueueItem? {
        guard let currentIndex, queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    var upNext: QueueItem? {
        guard let next = nextIndex(automatic: true), queue.indices.contains(next) else { return nil }
        return queue[next]
    }

    var upcomingItems: [QueueItem] {
        guard let currentIndex, currentIndex + 1 < queue.count else { return [] }
        return Array(queue[(currentIndex + 1)...])
    }

    // MARK: - Internal playback state

    @ObservationIgnored private let audioSession = AudioSessionManager()
    @ObservationIgnored private let nowPlaying = NowPlayingBridge()
    @ObservationIgnored private let opusServer: OpusServer
    @ObservationIgnored private let eqDSP = EQDSPState()
    @ObservationIgnored private var decks: [AVPlayer] = [AVPlayer(), AVPlayer()]
    @ObservationIgnored private var activeDeck = 0
    @ObservationIgnored private var deckLoaders: [PlaylistLoader?] = [nil, nil]
    @ObservationIgnored private var deckStreams: [ResolvedStream?] = [nil, nil]
    @ObservationIgnored private var deckGains: [Float] = [1, 1]
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observedDeck: Int?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failedEndObserver: NSObjectProtocol?
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var recoveryAttemptsForCurrent = 0
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var preloadTask: Task<Void, Never>?
    @ObservationIgnored private var preloadedNext: (videoID: String, stream: ResolvedStream)?
    @ObservationIgnored private var crossfadeTask: Task<Void, Never>?
    @ObservationIgnored private var isCrossfading = false
    @ObservationIgnored private var radioContinuation: String?
    @ObservationIgnored private var radioSeedVideoID: String?
    @ObservationIgnored private var radioTask: Task<Void, Never>?
    @ObservationIgnored private var reportedCurrentTrack = false
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var isLikedProvider: () -> Bool = { false }
    @ObservationIgnored private var onToggleLike: () -> Void = {}
    @ObservationIgnored private var liveLyricProvider: ((TimeInterval) -> String?)?
    @ObservationIgnored private var onTrackChanged: ((QueueItem?, QueueItem?, TimeInterval?) -> Void)?
    @ObservationIgnored private var localStreamProvider: ((String) -> ResolvedStream?)?
    @ObservationIgnored private var onNowPlayingSync: ((QueueItem?, Bool, TimeInterval, TimeInterval, String?) -> Void)?
    @ObservationIgnored private var lastPublishedLyric: String?

    init(ytm: YTMClient) {
        self.ytm = ytm
        self.opusServer = OpusServer(ytm: ytm)

        let defaults = UserDefaults.standard
        self.crossfadeSeconds = defaults.object(forKey: Self.crossfadeStorageKey) as? Double ?? 4.0
        let savedSpeed = defaults.object(forKey: Self.speedStorageKey) as? Float ?? 1.0
        self.playbackSpeed = min(max(savedSpeed, 0.5), 2.0)
        let savedEQ = defaults.string(forKey: Self.eqPresetStorageKey).flatMap(EQPreset.init) ?? .flat
        self.eqPreset = savedEQ
        let initialGains: [Double]
        if savedEQ == .custom,
           let savedGains = defaults.array(forKey: Self.eqGainsStorageKey) as? [Double],
           savedGains.count == 5 {
            initialGains = savedGains
        } else {
            initialGains = savedEQ.defaultGains
        }
        self.eqGains = initialGains
        self.eqDSP.setGains(initialGains)
        if let savedQuality = defaults.string(forKey: Self.qualityStorageKey).flatMap(AudioQuality.init) {
            self.audioQuality = savedQuality
        } else if defaults.object(forKey: Self.opusStorageKey) as? Bool == false {
            self.audioQuality = .standard
        } else {
            self.audioQuality = .highest
        }
        self.normalizeLoudness = defaults.object(forKey: Self.loudnessStorageKey) as? Bool ?? true
        self.autoplayEnabled = defaults.object(forKey: Self.autoplayStorageKey) as? Bool ?? true

        for deck in decks {
            deck.automaticallyWaitsToMinimizeStalling = true
            deck.defaultRate = self.playbackSpeed
            // Audio-only player: disable AirPlay URL handoff so iPhone decodes locally and streams over
            // AirPlay 2 instead of asking the AirPlay receiver to fetch loopback / custom-scheme URLs.
            deck.allowsExternalPlayback = false
        }

        opusServer.onDeckRefused = { [weak self] deckIndex in
            guard let self, deckIndex == self.activeDeck, let song = self.current else { return }
            let resumeAt = self.position
            Task { await self.reloadCurrentAt(resumeAt, song: song, forceDirectFallback: true) }
        }

        audioSession.configure(
            isPlaying: { [weak self] in self?.isPlaying ?? false },
            pause: { [weak self] in self?.pause() },
            resume: { [weak self] in self?.resume() },
            onRouteChanged: { [weak self] in self?.handleAudioRouteChanged() }
        )

        nowPlaying.installCommands(.init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.togglePlayPause() },
            next: { [weak self] in self?.next() },
            previous: { [weak self] in self?.previous() },
            seek: { [weak self] time in self?.seek(to: time) },
            toggleLike: { [weak self] in self?.onToggleLike() }
        ))

        restoreQueue()
    }

    func bindLikeActions(isLiked: @escaping () -> Bool, toggle: @escaping () -> Void) {
        isLikedProvider = isLiked
        onToggleLike = toggle
        syncNowPlaying()
    }

    /// Connects live lyrics lookup and background track-change notifications so Dynamic Island & Lock
    /// Screen lyrics stay synced even while the device is locked or the app is in the background.
    func bindLyrics(
        liveLine: @escaping (TimeInterval) -> String?,
        onTrackChanged: @escaping (QueueItem?, QueueItem?, TimeInterval?) -> Void
    ) {
        liveLyricProvider = liveLine
        self.onTrackChanged = onTrackChanged
        syncNowPlaying()
    }

    func bindLocalDownloads(_ provider: @escaping (String) -> ResolvedStream?) {
        localStreamProvider = provider
    }

    func bindLiveActivitySync(_ handler: @escaping (QueueItem?, Bool, TimeInterval, TimeInterval, String?) -> Void) {
        onNowPlayingSync = handler
        syncNowPlaying()
    }

    func setEQBand(_ index: Int, gainDB: Double) {
        guard eqGains.indices.contains(index) else { return }
        let wasActive = isEQActive
        var updated = eqGains
        updated[index] = min(max(gainDB, -12), 12)
        if eqPreset != .custom {
            eqPreset = .custom
        }
        eqGains = updated
        let nowActive = isEQActive
        if !wasActive && nowActive {
            handleEQModeTransition(wasActive: false, isActive: true)
        }
    }

    private func applyPlaybackSpeedToDecks() {
        for deck in decks {
            deck.defaultRate = playbackSpeed
        }
        if isPlaying && !isLive {
            decks[activeDeck].rate = playbackSpeed
        }
    }

    private func handleEQModeTransition(wasActive: Bool, isActive: Bool) {
        guard wasActive != isActive, let song = current, decks[activeDeck].currentItem != nil else { return }
        // Only reload when switching into EQ while playing an HLS/Opus stream (MTAudioProcessingTap requires file assets).
        let currentStream = deckStreams[activeDeck]
        let needsReload = isActive && (currentStream?.isHLS == true || currentStream?.opusInitSegment != nil || currentStream?.playlist != nil)
        if needsReload {
            let resumeAt = position
            let shouldAutoPlay = isPlaying
            Task { [weak self] in
                await self?.reloadCurrentAt(resumeAt, song: song, forceDirectFallback: true, shouldPlay: shouldAutoPlay)
            }
        } else if isActive, let item = decks[activeDeck].currentItem, item.audioMix == nil {
            let dsp = eqDSP
            Task {
                if let mix = await AudioEQTapBuilder.makeAudioMix(for: item, dsp: dsp) {
                    item.audioMix = mix
                }
            }
        }
    }

    // MARK: - Queue Commands

    func play(_ items: [QueueItem], startingAt index: Int = 0) {
        guard !items.isEmpty else { return }
        let safeIndex = min(max(0, index), items.count - 1)
        cancelCrossfade()
        queue = items
        currentIndex = safeIndex
        radioContinuation = nil
        radioSeedVideoID = nil
        preloadedNext = nil
        persistQueue()
        loadAndPlayCurrent()
        topUpRadioIfNeeded()
    }

    func play(_ track: Track) {
        play([QueueItem(track)], startingAt: 0)
    }

    func play(_ tracks: [Track], startingAt index: Int = 0) {
        play(tracks.map(QueueItem.init), startingAt: index)
    }

    func playShuffled(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        shuffleEnabled = true
        play(tracks.shuffled().map(QueueItem.init), startingAt: 0)
    }

    func startRadio(from track: Track) {
        let seed = QueueItem(track)
        cancelCrossfade()
        queue = [seed]
        currentIndex = 0
        radioContinuation = nil
        radioSeedVideoID = track.videoID
        preloadedNext = nil
        persistQueue()
        loadAndPlayCurrent()

        radioTask?.cancel()
        radioTask = Task { [weak self] in
            guard let self else { return }
            guard let page = try? await ytm.radio(videoID: track.videoID), !Task.isCancelled else { return }
            let additions = page.tracks.filter { $0.videoID != track.videoID }.map(QueueItem.init)
            if !additions.isEmpty {
                queue.append(contentsOf: additions)
                radioContinuation = page.continuation
                persistQueue()
                schedulePreloadNext()
            }
        }
    }

    func playNext(_ track: Track) {
        let item = QueueItem(track)
        guard let currentIndex else {
            play([item])
            return
        }
        queue.insert(item, at: currentIndex + 1)
        preloadedNext = nil
        persistQueue()
        schedulePreloadNext()
    }

    func addToQueue(_ track: Track) {
        let item = QueueItem(track)
        if queue.isEmpty {
            play([item])
            return
        }
        queue.append(item)
        persistQueue()
        schedulePreloadNext()
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        cancelCrossfade()
        currentIndex = index
        persistQueue()
        loadAndPlayCurrent()
        topUpRadioIfNeeded()
    }

    func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        guard let currentIndex else { return }
        let base = currentIndex + 1
        var upcoming = Array(queue[base...])
        upcoming.move(fromOffsets: offsets, toOffset: destination)
        queue.replaceSubrange(base..., with: upcoming)
        preloadedNext = nil
        persistQueue()
        schedulePreloadNext()
    }

    func removeUpcoming(at offsets: IndexSet) {
        guard let currentIndex else { return }
        let base = currentIndex + 1
        var upcoming = Array(queue[base...])
        upcoming.remove(atOffsets: offsets)
        queue.replaceSubrange(base..., with: upcoming)
        preloadedNext = nil
        persistQueue()
        schedulePreloadNext()
    }

    func clearUpcoming() {
        guard let currentIndex, currentIndex + 1 < queue.count else { return }
        queue.removeSubrange((currentIndex + 1)...)
        preloadedNext = nil
        persistQueue()
    }

    // MARK: - Transport Controls

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        cancelCrossfade()
        decks[activeDeck].pause()
        isPlaying = false
        syncNowPlaying()
    }

    func resume() {
        guard current != nil else { return }
        audioSession.activate()
        if decks[activeDeck].currentItem == nil {
            loadAndPlayCurrent()
            return
        }
        decks[activeDeck].defaultRate = isLive ? 1.0 : playbackSpeed
        decks[activeDeck].play()
        if !isLive && playbackSpeed != 1.0 {
            decks[activeDeck].rate = playbackSpeed
        }
        isPlaying = true
        syncNowPlaying()
    }

    func seek(to seconds: TimeInterval) {
        guard !isLive else { return }
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        position = clamped
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        decks[activeDeck].seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        syncNowPlaying()
    }

    func next(automatic: Bool = false) {
        cancelCrossfade()
        if automatic && sleepTimerOption == .endOfTrack {
            setSleepTimer(.off)
            pause()
            return
        }
        guard let nextIdx = nextIndex(automatic: automatic) else {
            pause()
            return
        }
        currentIndex = nextIdx
        persistQueue()
        loadAndPlayCurrent()
        topUpRadioIfNeeded()
    }

    func previous() {
        cancelCrossfade()
        if position > 3 && !isLive {
            seek(to: 0)
            return
        }
        guard let currentIndex else { return }
        if currentIndex > 0 {
            self.currentIndex = currentIndex - 1
            persistQueue()
            loadAndPlayCurrent()
        } else if repeatMode == .all, !queue.isEmpty {
            self.currentIndex = queue.count - 1
            persistQueue()
            loadAndPlayCurrent()
        } else {
            seek(to: 0)
        }
    }

    func setSleepTimer(_ option: SleepTimerOption) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerOption = option

        switch option {
        case .off:
            sleepTimerRemaining = nil
        case .endOfTrack:
            sleepTimerRemaining = nil
        case .minutes(let mins):
            let end = Date().addingTimeInterval(TimeInterval(mins * 60))
            sleepTimerRemaining = TimeInterval(mins * 60)
            sleepTask = Task { [weak self] in
                while !Task.isCancelled {
                    let left = end.timeIntervalSinceNow
                    guard let self else { return }
                    if left <= 0 {
                        self.sleepTimerOption = .off
                        self.sleepTimerRemaining = nil
                        self.pause()
                        return
                    }
                    self.sleepTimerRemaining = left
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    // MARK: - Stream Loading & Dual-Deck Crossfade

    private func loadAndPlayCurrent() {
        playTask?.cancel()
        preloadTask?.cancel()
        guard let song = current else { return }

        errorMessage = nil
        isLoading = true
        position = 0
        duration = song.duration ?? 0
        isLive = false
        reportedCurrentTrack = false
        recoveryAttemptsForCurrent = 0
        lastPublishedLyric = nil
        audioSession.activate()
        onTrackChanged?(song, upNext, song.duration)

        let deckIndex = activeDeck
        let cached = preloadedNext?.videoID == song.videoID ? preloadedNext?.stream : nil
        preloadedNext = nil

        playTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream: ResolvedStream
                if let cached, cached.expiresAt.map({ $0 > Date().addingTimeInterval(60) }) ?? true {
                    stream = cached
                } else {
                    stream = try await resolveStream(for: song.videoID, forceAAC: false)
                }
                guard !Task.isCancelled, self.current?.id == song.id else { return }
                try await startStream(stream, on: deckIndex, seekTo: nil, preferDirectURL: false)
                isLoading = false
                isPlaying = true
                syncNowPlaying()
                schedulePreloadNext()
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                isPlaying = false
                errorMessage = error.localizedDescription
                syncNowPlaying()
            }
        }
    }

    private func reloadCurrentAt(
        _ time: TimeInterval,
        song: QueueItem,
        forceDirectFallback: Bool,
        shouldPlay: Bool = true
    ) async {
        do {
            let stream = try await resolveStream(for: song.videoID, forceAAC: forceDirectFallback)
            guard current?.id == song.id else { return }
            try await startStream(stream, on: activeDeck, seekTo: time, preferDirectURL: forceDirectFallback, autoPlay: shouldPlay)
            errorMessage = nil
            isLoading = false
            isPlaying = shouldPlay
            syncNowPlaying()
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    private func handleAudioRouteChanged() {
        guard isPlaying, let song = current else { return }
        let player = decks[activeDeck]
        if player.currentItem?.status == .failed || player.status == .failed {
            recoverFromItemFailure(song: song)
            return
        }
        // Some AirPlay 2 route transitions momentarily stall or pause AVPlayer; resume smoothly.
        if player.timeControlStatus == .paused {
            player.play()
        }
        let trackID = song.id
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, self.isPlaying, self.current?.id == trackID else { return }
            let activePlayer = self.decks[self.activeDeck]
            if activePlayer.currentItem?.status == .failed || activePlayer.status == .failed {
                self.recoverFromItemFailure(song: song)
            } else if activePlayer.timeControlStatus == .paused {
                activePlayer.play()
            }
        }
        syncNowPlaying()
    }

    private func recoverFromItemFailure(song: QueueItem) {
        guard recoveryAttemptsForCurrent < 2 else {
            isPlaying = false
            errorMessage = decks[activeDeck].currentItem?.error?.localizedDescription
            syncNowPlaying()
            return
        }
        recoveryAttemptsForCurrent += 1
        let resumeAt = position
        Task { [weak self] in
            await self?.reloadCurrentAt(resumeAt, song: song, forceDirectFallback: true)
        }
    }

    private func resolveStream(for videoID: String, forceAAC: Bool) async throws -> ResolvedStream {
        if let local = localStreamProvider?(videoID) {
            return local
        }
        let needFileForEQ = isEQActive
        let effectiveQuality: AudioQuality = (forceAAC || needFileForEQ) && (audioQuality == .highest || audioQuality == .high)
            ? .standard
            : audioQuality
        let wantOpus = !forceAAC && !needFileForEQ && (effectiveQuality == .highest || effectiveQuality == .high || effectiveQuality == .low)
        let opusReady = wantOpus ? await opusServer.start() : false
        return try await ytm.stream(videoID: videoID, quality: effectiveQuality, allowOpus: opusReady)
    }

    private func makePlayerItem(for stream: ResolvedStream, deck: Int, preferDirectURL: Bool = false) -> AVPlayerItem {
        deckLoaders[deck] = nil
        let item: AVPlayerItem
        if stream.url.isFileURL {
            item = AVPlayerItem(url: stream.url)
        } else if preferDirectURL || isEQActive {
            item = AVPlayerItem(url: isEQActive ? stream.url : (stream.hlsURL ?? stream.url))
        } else if stream.opusInitSegment != nil, let opusURL = opusServer.url(for: stream, deck: deck) {
            item = AVPlayerItem(url: opusURL)
        } else if let playlist = stream.playlist, !stream.isHLS {
            let (asset, loader) = PlaylistLoader.asset(playing: playlist)
            deckLoaders[deck] = loader
            item = AVPlayerItem(asset: asset)
        } else {
            item = AVPlayerItem(url: stream.url)
        }
        item.audioTimePitchAlgorithm = .timeDomain
        return item
    }

    private func startStream(
        _ stream: ResolvedStream,
        on deck: Int,
        seekTo: TimeInterval?,
        preferDirectURL: Bool = false,
        autoPlay: Bool = true
    ) async throws {
        let player = decks[deck]
        let item = makePlayerItem(for: stream, deck: deck, preferDirectURL: preferDirectURL)
        if isEQActive && !stream.isHLS && stream.opusInitSegment == nil {
            if let mix = await AudioEQTapBuilder.makeAudioMix(for: item, dsp: eqDSP) {
                item.audioMix = mix
            }
        }
        deckStreams[deck] = stream
        deckGains[deck] = gain(for: stream.loudnessDb)
        isLive = stream.isLive
        activeQualityBadge = Self.qualityBadge(for: stream, preferDirectURL: preferDirectURL)
        if let streamDuration = stream.duration, streamDuration > 0 {
            duration = streamDuration
        }

        player.replaceCurrentItem(with: item)
        player.volume = deckGains[deck]
        player.defaultRate = stream.isLive ? 1.0 : playbackSpeed
        attachObservers(to: deck)

        if let seekTo, seekTo > 0, !stream.isLive {
            await player.seek(to: CMTime(seconds: seekTo, preferredTimescale: 600))
        }
        if autoPlay {
            player.play()
            if !stream.isLive && playbackSpeed != 1.0 {
                player.rate = playbackSpeed
            }
        } else {
            player.pause()
        }
    }

    private static func qualityBadge(for stream: ResolvedStream, preferDirectURL: Bool) -> String {
        if stream.url.isFileURL { return String(localized: "Offline") }
        if stream.isLive { return "LIVE" }
        if stream.isHLS || (preferDirectURL && stream.hlsURL != nil) { return "HLS" }
        let isOpus = stream.opusInitSegment != nil
            || stream.mimeType.localizedCaseInsensitiveContains("opus")
            || stream.itag == 251 || stream.itag == 250 || stream.itag == 249
        let codec = isOpus ? "Opus" : "AAC"
        if let bps = stream.bitrate, bps > 0 {
            let kbps = Int((Double(bps) / 1000.0).rounded())
            return "\(codec) \(kbps)k"
        }
        switch stream.itag {
        case 141: return "AAC 256k"
        case 251: return "Opus 160k"
        case 140: return "AAC 128k"
        case 250: return "Opus 70k"
        case 249: return "Opus 50k"
        case 139: return "AAC 48k"
        default: return codec
        }
    }

    private func attachObservers(to deck: Int) {
        if let timeObserver, let observedDeck {
            decks[observedDeck].removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failedEndObserver {
            NotificationCenter.default.removeObserver(failedEndObserver)
            self.failedEndObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil

        observedDeck = deck
        let player = decks[deck]
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            let secs = cmTime.seconds
            MainActor.assumeIsolated {
                guard let self, self.activeDeck == deck, secs.isFinite else { return }
                self.position = max(0, secs)
                if let itemDur = player.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
                self.reportHistoryIfReady()
                self.checkCrossfadeTrigger()
                let liveLyric = self.isPlaying ? self.liveLyricProvider?(self.position) : nil
                if liveLyric != self.lastPublishedLyric {
                    self.syncNowPlaying()
                }
            }
        }

        if let currentItem = player.currentItem {
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: currentItem,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.activeDeck == deck, !self.isCrossfading else { return }
                    self.next(automatic: true)
                }
            }

            failedEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: currentItem,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.activeDeck == deck, let song = self.current else { return }
                    self.recoverFromItemFailure(song: song)
                }
            }

            itemStatusObservation = Self.observeItemFailure(currentItem) { [weak self] in
                guard let self, self.activeDeck == deck, let song = self.current else { return }
                self.recoverFromItemFailure(song: song)
            }
        }
    }

    /// Installs KVO outside `@MainActor` isolation so AVFoundation delivering status updates on a
    /// CoreMedia background queue never trips Swift 6's MainActor runtime assertion.
    nonisolated private static func observeItemFailure(
        _ item: AVPlayerItem,
        onFailed: @escaping @MainActor @Sendable () -> Void
    ) -> NSKeyValueObservation {
        item.observe(\.status, options: [.new]) { observedItem, _ in
            guard observedItem.status == .failed else { return }
            Task { @MainActor in
                onFailed()
            }
        }
    }

    private func schedulePreloadNext() {
        preloadTask?.cancel()
        guard let upcoming = upNext else { return }
        let artworkURL = upcoming.artworkURL
        preloadTask = Task(priority: .utility) { [weak self] in
            // Warm next cover + fluid ambient backdrop palette immediately for 0ms track transitions.
            async let warmArt: Void = ArtworkImageCache.shared.preload(url: artworkURL, pixels: 1080)
            async let warmPalette = AmbientPaletteCache.shared.palette(for: artworkURL)
            _ = await (warmArt, warmPalette)

            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            if self.preloadedNext?.videoID == upcoming.videoID { return }
            if let stream = try? await resolveStream(for: upcoming.videoID, forceAAC: false) {
                preloadedNext = (upcoming.videoID, stream)
            }
        }
    }

    private func checkCrossfadeTrigger() {
        guard crossfadeSeconds >= 0.5,
              !isCrossfading,
              !isLive,
              isPlaying,
              repeatMode != .one,
              sleepTimerOption != .endOfTrack,
              duration > crossfadeSeconds + 4,
              let nextIdx = nextIndex(automatic: true),
              queue.indices.contains(nextIdx) else { return }

        let remaining = duration - position
        guard remaining > 0.25 && remaining <= crossfadeSeconds else { return }
        beginCrossfade(to: nextIdx, duration: min(crossfadeSeconds, remaining))
    }

    private func beginCrossfade(to nextIdx: Int, duration fadeDuration: TimeInterval) {
        let nextSong = queue[nextIdx]
        guard let nextStream = preloadedNext?.videoID == nextSong.videoID ? preloadedNext?.stream : nil else {
            return
        }
        preloadedNext = nil
        isCrossfading = true

        let outgoingDeck = activeDeck
        let incomingDeck = 1 - activeDeck
        let incomingPlayer = decks[incomingDeck]
        let outgoingPlayer = decks[outgoingDeck]

        let item = makePlayerItem(for: nextStream, deck: incomingDeck)
        deckStreams[incomingDeck] = nextStream
        let incomingGain = gain(for: nextStream.loudnessDb)
        let outgoingGain = deckGains[outgoingDeck]
        deckGains[incomingDeck] = incomingGain

        incomingPlayer.replaceCurrentItem(with: item)
        incomingPlayer.volume = 0
        incomingPlayer.play()

        activeDeck = incomingDeck
        currentIndex = nextIdx
        position = 0
        duration = nextStream.duration ?? nextSong.duration ?? 0
        isLive = nextStream.isLive
        activeQualityBadge = Self.qualityBadge(for: nextStream, preferDirectURL: false)
        reportedCurrentTrack = false
        lastPublishedLyric = nil
        attachObservers(to: incomingDeck)
        persistQueue()
        onTrackChanged?(nextSong, upNext, duration)
        syncNowPlaying()
        schedulePreloadNext()
        topUpRadioIfNeeded()

        crossfadeTask?.cancel()
        crossfadeTask = Task { [weak self] in
            let steps = max(12, Int(fadeDuration * 20))
            let stepNs = UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard self != nil, !Task.isCancelled else { return }
                let progress = Float(step) / Float(steps)
                // Equal-power crossfade curve for perceptually constant loudness.
                let outFactor = cos(progress * .pi * 0.5)
                let inFactor = sin(progress * .pi * 0.5)
                outgoingPlayer.volume = outgoingGain * outFactor
                incomingPlayer.volume = incomingGain * inFactor
            }
            guard let self, !Task.isCancelled else { return }
            outgoingPlayer.pause()
            outgoingPlayer.replaceCurrentItem(with: nil)
            deckLoaders[outgoingDeck] = nil
            incomingPlayer.volume = incomingGain
            isCrossfading = false
        }
    }

    private func cancelCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        if isCrossfading {
            let otherDeck = 1 - activeDeck
            decks[otherDeck].pause()
            decks[otherDeck].replaceCurrentItem(with: nil)
            deckLoaders[otherDeck] = nil
            decks[activeDeck].volume = deckGains[activeDeck]
            isCrossfading = false
        }
    }

    private func applyVolumeToActiveDeck() {
        let gainValue = gain(for: deckStreams[activeDeck]?.loudnessDb)
        deckGains[activeDeck] = gainValue
        if !isCrossfading {
            decks[activeDeck].volume = gainValue
        }
    }

    private func gain(for loudnessDb: Double?) -> Float {
        guard normalizeLoudness, let loudnessDb, loudnessDb > 0 else { return 1.0 }
        let linear = pow(10.0, -loudnessDb / 20.0)
        return Float(min(max(linear, 0.25), 1.0))
    }

    private func nextIndex(automatic: Bool) -> Int? {
        guard let currentIndex, !queue.isEmpty else { return nil }
        if automatic && repeatMode == .one {
            return currentIndex
        }
        if shuffleEnabled && queue.count > 1 {
            let candidates = queue.indices.filter { $0 != currentIndex }
            return candidates.randomElement()
        }
        if currentIndex + 1 < queue.count {
            return currentIndex + 1
        }
        if repeatMode == .all {
            return 0
        }
        return nil
    }

    private func topUpRadioIfNeeded() {
        guard autoplayEnabled, let currentIndex, let song = current else { return }
        let remaining = queue.count - 1 - currentIndex
        guard remaining <= 2 else { return }

        radioTask?.cancel()
        radioTask = Task { [weak self] in
            guard let self else { return }
            let existingIDs = Set(queue.map(\.videoID))
            let page: RadioPage?
            if let continuation = radioContinuation {
                page = try? await ytm.radio(continuation: continuation)
            } else if radioSeedVideoID != song.videoID {
                radioSeedVideoID = song.videoID
                page = try? await ytm.radio(videoID: song.videoID)
            } else {
                page = nil
            }
            guard !Task.isCancelled, let page else { return }
            let additions = page.tracks.filter { !existingIDs.contains($0.videoID) }.map(QueueItem.init)
            if !additions.isEmpty {
                queue.append(contentsOf: additions)
                radioContinuation = page.continuation
                persistQueue()
                schedulePreloadNext()
            }
        }
    }

    private func reportHistoryIfReady() {
        guard !reportedCurrentTrack,
              let tracking = deckStreams[activeDeck]?.tracking else { return }
        let threshold = duration > 0 ? min(25.0, duration * 0.5) : 25.0
        guard position >= threshold else { return }
        reportedCurrentTrack = true
        let played = position
        Task { try? await ytm.reportPlayback(tracking, played: played) }
    }

    func syncNowPlaying() {
        let liveLyric = isPlaying ? liveLyricProvider?(position) : nil
        lastPublishedLyric = liveLyric
        nowPlaying.update(
            item: current,
            isPlaying: isPlaying,
            isLive: isLive,
            position: position,
            duration: duration,
            playbackSpeed: playbackSpeed,
            isLiked: isLikedProvider(),
            artistOverride: liveLyric
        )
        onNowPlayingSync?(current, isPlaying, position, duration, liveLyric)
    }

    // MARK: - Persistence

    private func persistQueue() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(Array(queue.prefix(200))) {
            defaults.set(data, forKey: Self.queueStorageKey)
        }
        if let currentIndex {
            defaults.set(currentIndex, forKey: Self.indexStorageKey)
        } else {
            defaults.removeObject(forKey: Self.indexStorageKey)
        }
    }

    private func restoreQueue() {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: Self.queueStorageKey),
              let saved = try? JSONDecoder().decode([QueueItem].self, from: data),
              !saved.isEmpty else { return }
        queue = saved
        let savedIdx = defaults.integer(forKey: Self.indexStorageKey)
        currentIndex = saved.indices.contains(savedIdx) ? savedIdx : 0
        if let item = current {
            duration = item.duration ?? 0
        }
    }
}

extension AudioQuality {
    var displayName: String {
        switch self {
        case .highest: String(localized: "Highest (256k / Opus)")
        case .high: String(localized: "High (Opus ~160k)")
        case .standard: String(localized: "Standard (AAC 128k)")
        case .low: String(localized: "Data Saver (48–70k)")
        }
    }

    var shortBadge: String {
        switch self {
        case .highest: "256k+"
        case .high: "Opus 160k"
        case .standard: "AAC 128k"
        case .low: "48k"
        }
    }

    var detailDescription: String {
        switch self {
        case .highest: String(localized: "AudioQuality.highest.desc")
        case .high: String(localized: "AudioQuality.high.desc")
        case .standard: String(localized: "AudioQuality.standard.desc")
        case .low: String(localized: "AudioQuality.low.desc")
        }
    }
}
