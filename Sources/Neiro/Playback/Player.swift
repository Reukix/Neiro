import AVFoundation
import Observation
import YTMKit

// One file, past file_length: the queue and the decks are private(set) to it, and the code that moves them
// stays where it can.
// swiftlint:disable file_length

/// Plays the queue on two decks: one plays, the other holds the next song ready. That gives
/// instant skips, crossfades, and gapless albums (the ready deck starts the moment the other ends).
@MainActor @Observable
final class Player {
    typealias Resolver = @Sendable (String) async throws -> ResolvedStream
    /// Smart crossfade: seconds into a stream where its music ends (`atEnd`) or starts, if it can tell.
    typealias MusicEdge = @Sendable (ResolvedStream, _ atEnd: Bool) async -> Double?
    /// Songs like a video id, it first (its radio), or that radio's next page.
    typealias Radio = @Sendable (RadioFrom) async throws -> RadioSongs
    /// Tells YouTube a song played (its stats URLs, the seconds heard), for the account's History.
    typealias Report = @Sendable (PlaybackTracking, TimeInterval) async -> Void

    /// A crossfade in progress. `to` is the queue index fading in.
    struct Fade: Equatable {
        let to: Int
        let length: Double
        let fromDeck: Int
        let toDeck: Int
    }

    private(set) var queue: [QueueItem] = []
    private(set) var index: Int?
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    /// Seeks not yet done: until they are, the deck's clock still tells the old time, which would pull the
    /// playhead back from where it was let go, then forward again.
    @ObservationIgnored private var seeking = 0
    private(set) var duration: Double = 0
    /// The song playing is a live stream: it has no length and nothing to seek to.
    private(set) var isLive = false {
        didSet { if isLive != oldValue { publishNowPlaying() } }   // known once the stream resolves
    }
    private(set) var fade: Fade?
    private(set) var lastError: String?
    /// What the queue was played from ("Liked Songs", a shelf's title), for "Playing from …".
    private(set) var source: String?
    /// What was played from lately (Home's Recently played).
    let recent = RecentlyPlayed()
    var settings = CrossfadeSettings.saved { didSet { settings.save() } }
    var sound = SoundSettings.saved { didSet { sound.save(); applySound() } }
    var repeatMode: RepeatMode = .off {
        didSet {
            guard repeatMode != oldValue else { return }
            if repeatMode == .off { topUp() }
            if fade == nil, ready?.index != nextIndex() { prepareNext() }
        }
    }
    /// Shuffle reorders what's after the current song; turning it off puts the original order back.
    var isShuffled = false { didSet { if isShuffled != oldValue { reshuffle() } } }
    var volume: Float = 1 { didSet { applyGains() } }
    /// Similar music when the queue ends: near its end, songs like its last one join it.
    var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoplay, forKey: "autoplay")
            if autoplay { topUp() } else { dropAutoplay() }
        }
    }

    var current: QueueItem? { index.map { queue[$0] } }
    var upNext: QueueItem? { nextIndex().map { queue[$0] } }

    @ObservationIgnored private let resolve: Resolver
    @ObservationIgnored private let musicEdge: MusicEdge?
    @ObservationIgnored private let radio: Radio?
    @ObservationIgnored private let report: Report?
    /// Each deck's song's stats URLs, until its play is reported.
    @ObservationIgnored private var tracking: [PlaybackTracking?] = [nil, nil]
    /// Autoplay fetching more songs, and what it fetched them from (so it asks once for each).
    @ObservationIgnored private var toppingUp: Task<Void, Never>?
    @ObservationIgnored private var toppedUpFrom: RadioFrom?
    /// The next page of the radio Autoplay is on, so it goes on rather than starting a new one each time.
    @ObservationIgnored private var station: String?
    /// The queue ran out while Autoplay was still fetching: play on when its songs arrive.
    @ObservationIgnored private var resumeAfterTopUp = false
    /// The two players. Emptying one swaps in a new one (`clear(deck:)`), so don't hold on to them.
    @ObservationIgnored private(set) var decks: [AVPlayer] = []
    /// Each deck's periodic time observer, to take off its player when it's cleared.
    @ObservationIgnored private var tickers: [Any?] = [nil, nil]
    @ObservationIgnored private var active = 0 { didSet { isLive = live[active] } }
    /// Whether each deck's stream is live.
    @ObservationIgnored private var live = [false, false]
    @ObservationIgnored private var gains: [Float] = [1, 0]
    /// Each deck's song's `loudnessDb`, for Match loudness: a loud song is turned down on its own deck.
    @ObservationIgnored private var loudness: [Double?] = [nil, nil]
    /// Each deck's expected duration from metadata (to guard against fragmented MP4 double-duration).
    @ObservationIgnored private var expectedDuration: [Double?] = [nil, nil]
    /// Each deck's signed URL expiry, so Repeat One re-resolves before an expired URL fails.
    @ObservationIgnored private var expiresAt: [Date?] = [nil, nil]
    /// Smart crossfade: where each deck's song really ends, once it's known, and the looks that find out.
    @ObservationIgnored private var musicEnds: [Double?] = [nil, nil]
    @ObservationIgnored private var edgeTasks: [[Task<Void, Never>]] = [[], []]
    /// Each deck's playlist loader, which its asset only holds weakly.
    @ObservationIgnored private var loaders: [PlaylistLoader?] = [nil, nil]
    /// Watches each deck's item for a stream that won't load (a 403, say).
    @ObservationIgnored private var failures: [NSKeyValueObservation?] = [nil, nil]
    /// The idle deck holds this queue index, loaded and ready to start.
    @ObservationIgnored private var ready: (index: Int, deck: Int)?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// Bumped on every jump, so a stream that resolves late for an old song is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var unshuffled: [QueueItem] = []
    /// When the current song was asked for, until it's heard (for the dev log's timings).
    @ObservationIgnored private var askedAt: Date?
    /// Restored from the last launch and not loaded yet: Play loads it, from where it was.
    @ObservationIgnored private var restored = false

    init(resolve: @escaping Resolver, radio: Radio? = nil, report: Report? = nil, musicEdge: MusicEdge? = nil) {
        self.resolve = resolve
        self.musicEdge = musicEdge
        self.radio = radio
        self.report = report
        for n in 0..<2 { install(deck: n) }
        NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let ended = ObjectIdentifier(note.object as AnyObject)
            MainActor.assumeIsolated { self?.itemEnded(ended) }
        }
        registerRemoteCommands()
        OpusServer.shared.refused = { [weak self] deck in self?.streamRefused(on: deck) }
    }

}

// MARK: - Commands

extension Player {
    /// Replaces the queue and starts playing `items[index]`, `seconds` in; `recording` goes into Recently played.
    func play(_ items: [QueueItem], startingAt index: Int = 0, at seconds: Double = 0, from source: String? = nil,
              recording played: ShelfItem? = nil) {
        if let played { recent.add(played) }
        forgetTopUp()
        self.source = source
        queue = items
        unshuffled = items
        guard items.indices.contains(index) else {
            restored = false
            generation += 1
            cancelFade()
            preparing?.cancel()
            ready = nil
            for n in decks.indices { clear(deck: n) }
            self.index = nil
            position = 0
            duration = 0
            seeking = 0
            lastError = nil
            isPlaying = false
            publishNowPlaying()
            return
        }
        start(index, at: seconds)
        if isShuffled { reshuffle() }
    }

    /// Up Next drag-to-reorder. The playing song stays playing wherever it lands.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        editQueue { $0.move(fromOffsets: source, toOffset: destination) }
    }

    /// Removes songs from the queue; the playing one stays.
    func remove(atOffsets offsets: IndexSet) {
        // `index` read in the edit, after a crossfade finishes: mid-fade, the song coming in is the one to keep.
        editQueue { $0.remove(atOffsets: IndexSet(offsets.filter { $0 != index })) }
    }

    /// Applies a queue edit, then finds the playing song again and reloads what's next.
    private func editQueue(_ edit: (inout [QueueItem]) -> Void) {
        if fade != nil { finishFade() }
        let playing = current?.id
        edit(&queue)
        index = queue.firstIndex { $0.id == playing }
        prepareNext()
    }

    private func reshuffle() {
        guard let i = index else { return }
        if isShuffled {
            unshuffled = queue
            editQueue { $0 = Array($0[...i]) + $0[(i + 1)...].shuffled() }
        } else {
            // The original order, minus songs removed since; songs added since keep their place at the end.
            let now = Set(queue.map(\.id)), before = Set(unshuffled.map(\.id))
            editQueue { $0 = unshuffled.filter { now.contains($0.id) } + $0.filter { !before.contains($0.id) } }
        }
    }

    func togglePlay() {
        guard let i = index else { return }
        if restored { return start(i, at: position) }
        if fade != nil { finishFade() }
        isPlaying.toggle()
        if isPlaying { decks[active].play() } else { decks[active].pause() }
        publishNowPlaying()
    }

    func next() {
        if fade != nil { return finishFade() }   // a skip mid-fade lands on the incoming song
        if let ready {
            if isPlaying, let length = Crossfade.length(reason: .skip, settings: fadeSettings, sameAlbum: false) {
                crossfade(to: ready, length: length)
            } else {
                cut(to: ready)
            }
        } else if let n = nextIndex() {
            start(n)
        } else if toppingUp != nil {
            resumeAfterTopUp = true
        }
    }

    func previous() {
        if (position > 3 && !isLive) || (index ?? 0) == 0 { return seek(to: 0) }
        skipBack(to: index! - 1)
    }

    /// Not in a live stream: it has nothing to seek to.
    func seek(to seconds: Double) {
        guard !isLive else { return }
        if fade != nil { finishFade() }
        position = seconds
        if let item = decks[active].currentItem {
            // Exact: by default AVFoundation lands on the playlist segment's start, up to 10 s early.
            let targetItem = ObjectIdentifier(item)
            seeking += 1
            decks[active].seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                               toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.decks[self.active].currentItem.map(ObjectIdentifier.init) == targetItem {
                        self.seeking = max(0, self.seeking - 1)
                    }
                }
            }
        }
        publishNowPlaying()
    }

    /// A time in a comment: the song from there, playing (as YouTube does), even before anything's loaded.
    func play(at seconds: Double) {
        guard let i = index else { return }
        if restored { return start(i, at: seconds) }
        seek(to: seconds)
        if !isPlaying { togglePlay() }
    }

    /// Jumps to a queue index with a straight cut, `seconds` into it.
    func start(_ i: Int, at seconds: Double = 0) {
        guard queue.indices.contains(i) else { return }
        restored = false
        generation += 1
        let gen = generation, deck = active, videoID = queue[i].videoID
        cancelFade()
        preparing?.cancel()
        ready = nil
        seeking = 0
        for n in decks.indices { clear(deck: n) }
        index = i
        position = seconds
        duration = queue[i].duration ?? 0
        lastError = nil
        isPlaying = true
        publishNowPlaying()
        let asked = Date.now
        askedAt = asked
        let song = queue[i].logged
        devLog("start \(song)")
        Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.resolve(videoID)
                guard gen == self.generation else { return }
                devLog(String(format: "resolved in %.2fs: ", Date.now.timeIntervalSince(asked)) + stream.summary)
                self.load(stream, on: deck, fallbackDuration: self.queue.indices.contains(i) ? self.queue[i].duration : nil)
                if seconds > 0, !stream.isLive {   // there before it's heard
                    // Past the mark, it went into History when it got there last time.
                    if seconds >= min(30, self.duration / 2) { self.tracking[deck] = nil }
                    await self.decks[deck].seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                                                toleranceBefore: .zero, toleranceAfter: .zero)
                    guard gen == self.generation else { return }
                }
                self.setGains(deck: deck, to: 1)
                if self.isPlaying { self.decks[deck].play() }
                self.prepareNext()
            } catch {
                guard gen == self.generation else { return }
                devLog("couldn't play \(song): \(error)")
                self.lastError = error.localizedDescription
                self.isPlaying = false
                self.publishNowPlaying()
            }
        }
    }

    // MARK: - Decks

    private func tick(deck n: Int, at time: CMTime) {
        guard n == active, seeking == 0, let item = decks[n].currentItem else { return }
        position = time.seconds
        if let askedAt, position > 0 {
            devLog(String(format: "playing after %.2fs", Date.now.timeIntervalSince(askedAt)))
            self.askedAt = nil
            if let was = OutputBuffer.lengthen() { devLog("audio cycle \(was) → \(OutputBuffer.frames) frames") }
        }
        let end = item.forwardPlaybackEndTime
        let total: Double
        if end.isNumeric {
            total = end.seconds
        } else if !isLive,
                  let expected = expectedDuration[n], expected > 10,
                  item.duration.isNumeric, item.duration.seconds > expected * 1.35 {
            // Guard against fragmented MP4 double-duration (moov + moof) causing minutes of silence at the end.
            item.forwardPlaybackEndTime = CMTime(seconds: expected, preferredTimescale: 1000)
            total = expected
        } else {
            total = item.duration.seconds
        }
        if total.isFinite, total > 0, total != duration {
            duration = total
            publishNowPlaying()
        }
        reportIfDue(deck: n)
        // Smart: the fade ends where the music does, not after a silent outro.
        let musicEnd = settings.start == .smart ? min(duration, musicEnds[n] ?? duration) : duration
        let left = (musicEnd - position) / Double(sound.speed)   // seconds, at this speed
        guard fade == nil, isPlaying, repeatMode != .one, let ready, let i = index, duration > 0 else { return }
        let sameAlbum = sameAlbum(i, ready.index)
        // Whether AirPlay rules the fade out (`fadeSettings` asks each deck) only once one could start.
        guard let length = Crossfade.length(reason: .natural, settings: settings, sameAlbum: sameAlbum),
              left <= length, Crossfade.length(reason: .natural, settings: fadeSettings, sameAlbum: sameAlbum) != nil
        else { return }
        crossfade(to: ready, length: max(0.1, left))
    }

    private func itemEnded(_ item: ObjectIdentifier) {
        guard let current = decks[active].currentItem, ObjectIdentifier(current) == item, fade == nil else { return }
        trackEnded()
    }

    func trackEnded() {
        if repeatMode == .one, let i = index {
            replayCurrent(at: i)
            return
        }
        if let ready {
            cut(to: ready)   // gapless: the next song is already loaded
        } else if let n = nextIndex() {
            start(n)
        } else {
            isPlaying = false
            resumeAfterTopUp = toppingUp != nil
            publishNowPlaying()
        }
    }

    private func replayCurrent(at i: Int) {
        if let expiry = expiresAt[active], expiry < .now.addingTimeInterval(60) {
            return start(i)
        }
        guard let item = decks[active].currentItem, item.status == .readyToPlay else {
            return start(i)
        }
        let targetItem = ObjectIdentifier(item)
        seeking += 1
        position = 0
        decks[active].seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.decks[self.active].currentItem.map(ObjectIdentifier.init) == targetItem {
                    self.seeking = max(0, self.seeking - 1)
                    if self.isPlaying { self.decks[self.active].play() }
                }
            }
        }
        publishNowPlaying()
    }

    /// Loads the next song onto the idle deck, silent and paused.
    private func prepareNext() {
        topUp()
        guard fade == nil else { return }
        preparing?.cancel()
        ready = nil
        guard let n = nextIndex() else { return }
        let deck = 1 - active, gen = generation, videoID = queue[n].videoID
        clear(deck: deck)
        preparing = Task { [weak self] in
            guard let self, let stream = try? await self.resolve(videoID),
                  gen == self.generation, !Task.isCancelled else { return }
            self.load(stream, on: deck, fallbackDuration: self.queue.indices.contains(n) ? self.queue[n].duration : nil)
            self.setGains(deck: deck, to: 0)
            self.ready = (n, deck)
            devLog("next ready: \(self.queue[n].logged) (\(stream.summary))")
            self.skipLeadingSilence(stream, on: deck, index: n)
        }
    }

    private func load(_ stream: ResolvedStream, on deck: Int, fallbackDuration: Double? = nil) {
        let item: AVPlayerItem
        let realDuration = stream.duration ?? fallbackDuration
        if let url = OpusServer.shared.url(for: stream, deck: deck) {
            loaders[deck] = nil
            item = AVPlayerItem(url: url)
        } else if stream.opusInitSegment == nil, let playlist = stream.playlist {
            let (asset, loader) = PlaylistLoader.asset(playing: playlist)
            loaders[deck] = loader
            item = AVPlayerItem(asset: asset)
        } else {
            loaders[deck] = nil
            item = AVPlayerItem(url: stream.url)
            // YouTube's AAC files are fragmented MP4 whose header also states the full length, and
            // AVFoundation counts both: it reports twice the length and plays on past the end without
            // ever posting didPlayToEndTime. Stopping at the real length fixes both.
            if !stream.isHLS, !stream.isLive, let seconds = realDuration, seconds > 0 {
                item.forwardPlaybackEndTime = CMTime(seconds: seconds, preferredTimescale: 1000)
            }
        }
        loudness[deck] = stream.loudnessDb
        expectedDuration[deck] = realDuration
        expiresAt[deck] = stream.expiresAt
        live[deck] = stream.isLive
        if deck == active { isLive = stream.isLive }
        item.audioTimePitchAlgorithm = .spectral   // keeps the pitch at other speeds; the best for music
        tracking[deck] = stream.tracking
        let id = ObjectIdentifier(item)
        failures[deck] = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.itemFailed(id, on: deck) }
        }
        decks[deck].replaceCurrentItem(with: item)
        findMusicEnd(stream, on: deck)
    }

    /// A stream that won't load. The playing song stops and says why, rather than sitting at 0:00;
    /// a next song that won't load is let go, to be fetched again when it's due.
    private func itemFailed(_ item: ObjectIdentifier, on deck: Int) {
        guard let current = decks[deck].currentItem, ObjectIdentifier(current) == item else { return }
        devLog("deck \(deck) couldn't load: \(current.error?.localizedDescription ?? "no reason given")")
        if ready?.deck == deck {
            ready = nil
        } else if deck == active, fade == nil {
            lastError = current.error?.localizedDescription ?? "This stream won't play."
            isPlaying = false
            publishNowPlaying()
        }
    }

    /// googlevideo stopped giving a deck's song partway (`OpusServer`, which has had `YTMClient` find a way round:
    /// a new visitor ID, else HLS). The playing song is fetched again and goes on from where it is, a paused one at
    /// the next Play; a next song is fetched again now.
    private func streamRefused(on deck: Int) {
        if fade != nil { finishFade() }
        if deck == active, let i = index {
            if isPlaying { start(i, at: position) } else { restored = true }
        } else if ready?.deck == deck {
            prepareNext()
        }
    }

    /// Starts the ready deck at once, no fade.
    private func cut(to target: (index: Int, deck: Int)) {
        clear(deck: active)
        active = target.deck
        index = target.index
        ready = nil
        seeking = 0
        position = 0
        duration = expectedDuration[target.deck] ?? queue[target.index].duration ?? 0
        lastError = nil
        setGains(deck: target.deck, to: 1)
        if isPlaying { decks[target.deck].play() }
        publishNowPlaying()
        prepareNext()
    }

    // ponytail: the ramp steps `volume` at 30 Hz from the main actor. Smooth enough to hear as a fade;
    // move to AVAudioMix volume ramps or the tap if it ever stutters under load.
    private func crossfade(to target: (index: Int, deck: Int), length: Double) {
        let from = active
        ready = nil
        devLog(String(format: "crossfade %.1fs into ", length) + queue[target.index].logged)
        fade = Fade(to: target.index, length: length, fromDeck: from, toDeck: target.deck)
        decks[target.deck].play()
        let began = Date.now
        fading = Task { [weak self] in
            while let self, !Task.isCancelled {
                let t = Date.now.timeIntervalSince(began) / length
                let g = Crossfade.gains(at: t, curve: self.settings.curve)
                self.gains[from] = g.out
                self.gains[target.deck] = g.in
                self.applyGains()
                if t >= 0.5, self.active == from {   // Now Playing switches at the midpoint
                    self.active = target.deck
                    self.index = target.index
                    let currentSec = self.decks[target.deck].currentTime().seconds
                    self.position = currentSec.isFinite && currentSec >= 0 ? currentSec : 0
                    self.duration = self.expectedDuration[target.deck] ?? self.queue[target.index].duration ?? 0
                    self.lastError = nil
                    self.publishNowPlaying()
                }
                if t >= 1 { return self.finishFade() }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Completes the fade at once: the incoming song plays at full volume, the other stops.
    private func finishFade() {
        guard let fade else { return }
        fading?.cancel()
        fading = nil
        self.fade = nil
        clear(deck: fade.fromDeck)
        active = fade.toDeck
        index = fade.to
        seeking = 0
        let currentSec = decks[fade.toDeck].currentTime().seconds
        position = currentSec.isFinite && currentSec >= 0 ? currentSec : 0
        if queue.indices.contains(fade.to) {
            duration = expectedDuration[fade.toDeck] ?? queue[fade.to].duration ?? 0
        }
        lastError = nil
        setGains(deck: fade.toDeck, to: 1)
        publishNowPlaying()
        prepareNext()
    }

    private func cancelFade() {
        fading?.cancel()
        fading = nil
        fade = nil
    }

    private func setGains(deck: Int, to gain: Float) {
        gains[deck] = gain
        gains[1 - deck] = 1 - gain
        applyGains()
    }

    private func applyGains() {
        for (n, deck) in decks.enumerated() {
            deck.volume = gains[n] * sound.level(loudnessDb: loudness[n]) * volume
        }
    }

    private func nextIndex() -> Int? {
        guard let i = index else { return nil }
        if i + 1 < queue.count { return i + 1 }
        return repeatMode == .all && !queue.isEmpty ? 0 : nil
    }

    /// Consecutive tracks of one album play gapless instead of crossfading.
    private func sameAlbum(_ a: Int, _ b: Int) -> Bool {
        b == a + 1 && queue[a].albumID != nil && queue[a].albumID == queue[b].albumID
    }
}

// MARK: - Clearing decks

extension Player {
    /// A new, empty player on deck `n`, silent until its gains are set.
    private func install(deck n: Int) {
        let deck = AVPlayer()
        deck.volume = 0
        deck.defaultRate = sound.speed   // what play() starts at
        tickers[n] = deck.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10),
                                                  queue: .main) { [weak self, weak deck] time in
            MainActor.assumeIsolated {
                guard let self, let deck, self.decks[n] === deck else { return }   // not a cleared one's last tick
                self.tick(deck: n, at: time)
            }
        }
        if decks.indices.contains(n) { decks[n] = deck } else { decks.append(deck) }
    }

    /// Stops and empties deck `n`: a new player takes its place at once, and the old one is stopped, emptied
    /// and let go off the main thread. AVFoundation can hold `replaceCurrentItem` and the item's release
    /// until a download that's slow to come lets go, which froze the app while a song was loading.
    private func clear(deck n: Int) {
        live[n] = false
        expectedDuration[n] = nil
        expiresAt[n] = nil
        if n == active { isLive = false }
        let old = ClearedDeck(player: decks[n], ticker: tickers[n], failure: failures[n])
        failures[n] = nil
        install(deck: n)
        DispatchQueue.global(qos: .utility).async { old.empty() }
    }
}

// MARK: - Sound and skipping back

extension Player {
    /// Settings › Sound changed: both decks follow, the one fading in too.
    private func applySound() {
        applyGains()
        for deck in decks {
            deck.defaultRate = sound.speed
            if deck.rate != 0 { deck.rate = sound.speed }
        }
        publishNowPlaying()
    }

    /// Previous, onto the song before. With Quick fade on, that song loads on the idle deck while this
    /// one plays on, then fades in over 0.8 s; otherwise (or mid-fade) a straight cut.
    private func skipBack(to i: Int) {
        guard isPlaying, fade == nil,
              let length = Crossfade.length(reason: .skip, settings: fadeSettings, sameAlbum: false) else {
            return start(i)
        }
        generation += 1
        let gen = generation, deck = 1 - active, videoID = queue[i].videoID
        preparing?.cancel()
        ready = nil
        clear(deck: deck)
        preparing = Task { [weak self] in
            let stream = try? await self?.resolve(videoID)
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            guard let stream else { return self.start(i) }   // start says why it won't play
            self.load(stream, on: deck, fallbackDuration: self.queue.indices.contains(i) ? self.queue[i].duration : nil)
            self.setGains(deck: deck, to: 0)
            if self.isPlaying { self.crossfade(to: (i, deck), length: length) } else { self.cut(to: (i, deck)) }
        }
    }
}

// MARK: - Radio and Autoplay

extension Player {
    /// Plays songs like `seed`, it first: its radio, which Autoplay then keeps going. The song
    /// that's playing keeps playing, with its radio after it, rather than starting over.
    func playRadio(from seed: QueueItem) async {
        guard let radio else { return }
        let songs: RadioSongs
        do {
            songs = try await radio(.song(seed.videoID))
        } catch {
            lastError = "Couldn't start \(seed.title) Radio. \(error.localizedDescription)"
            return
        }
        guard !songs.items.isEmpty else { return }
        if current?.videoID == seed.videoID {
            playAfterCurrent(songs.items, from: "\(seed.title) Radio")
        } else {
            play(songs.items, from: "\(seed.title) Radio")
        }
        station = songs.more   // Autoplay carries on with this radio
    }

    /// Keeps the current song, with `items` after it in place of what was coming (a radio started
    /// mid-song); with no song, `items` start now. `recording` goes into Recently played.
    func playAfterCurrent(_ items: [QueueItem], from source: String, recording played: ShelfItem? = nil) {
        guard let current else { return play(items, from: source, recording: played) }
        if let played { recent.add(played) }
        forgetTopUp()
        self.source = source
        editQueue { $0 = [current] + items.filter { $0.videoID != current.videoID } }
        unshuffled = queue
        if isShuffled { reshuffle() }
    }

    /// With Autoplay on and the queue down to its last song or two, adds songs not queued already, marked
    /// as Autoplay's: the next page of the radio it's on, or else the radio of the last song. A thin page
    /// (a DJ set's radio can start with three songs) brings the next ones too, as YouTube Music's does.
    func topUp() {
        guard autoplay, repeatMode == .off, toppingUp == nil, let radio, let i = index, queue.count - i <= 2,
              let last = queue.last?.videoID else { return }
        let from = station.map(RadioFrom.more) ?? .song(last)
        guard from != toppedUpFrom else { return }
        toppedUpFrom = from
        toppingUp = Task { [weak self] in
            var page: RadioSongs
            do {
                page = try await radio(from)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.toppingUp = nil
                self.toppedUpFrom = nil
                self.resumeAfterTopUp = false
                return
            }
            guard let self, !Task.isCancelled else { return }
            var queued = Set(self.queue.map(\.videoID))
            var more: [QueueItem] = []
            for _ in 0..<3 {
                more += page.items.filter { queued.insert($0.videoID).inserted }.map { item in
                    var item = item
                    item.isAutoplay = true
                    return item
                }
                guard more.count < 10, let next = page.more, let nextPage = try? await radio(.more(next)) else { break }
                page = nextPage
            }
            guard !Task.isCancelled else { return }
            self.toppingUp = nil
            self.station = page.more
            devLog("autoplay: \(more.count) songs from " + {
                switch from {
                case .song(let id): "the radio of " + loggedSong(nil, id)
                case .more: "the radio's next page"
                }
            }())
            guard !more.isEmpty else {
                self.resumeAfterTopUp = false
                return
            }
            self.queue.append(contentsOf: more)
            if self.resumeAfterTopUp, let i = self.index {
                self.resumeAfterTopUp = false
                self.start(i + 1)
            } else if self.fade == nil, self.ready?.index != self.nextIndex() {
                self.prepareNext()
            }
        }
    }

    /// Autoplay off: the songs it added and that haven't played go.
    func dropAutoplay() {
        forgetTopUp()
        let now = index ?? -1
        editQueue { queue in
            queue = queue.enumerated().filter { !$0.element.isAutoplay || $0.offset <= now }.map(\.element)
        }
    }

    /// A new queue: whatever Autoplay was fetching, or had fetched for, was for the old one.
    private func forgetTopUp() {
        toppingUp?.cancel()
        toppingUp = nil
        toppedUpFrom = nil
        station = nil
        resumeAfterTopUp = false
    }

    /// A song heard for 30 s, or half of a short one, is reported once: as on YouTube Music, it
    /// goes into the account's History.
    private func reportIfDue(deck n: Int) {
        guard let report, let tracking = tracking[n], duration > 0, position >= min(30, duration / 2) else { return }
        self.tracking[n] = nil
        let played = position
        Task { await report(tracking, played) }
    }
}

// MARK: - Between launches

extension Player {
    /// What's playing, to save at quit.
    var saved: SavedQueue? {
        index.map { i in
            var items = queue
            items[i].isLive = isLive ? true : nil
            return SavedQueue(items: items, index: i, position: position, source: source)
        }
    }

    /// Opens on what was playing at the last quit, paused; nothing loads until Play.
    func restore(_ saved: SavedQueue) {
        guard index == nil, saved.items.indices.contains(saved.index) else { return }
        queue = saved.items
        unshuffled = saved.items
        index = saved.index
        position = saved.position
        duration = saved.items[saved.index].duration ?? 0
        isLive = saved.items[saved.index].isLive == true
        source = saved.source
        restored = true
        publishNowPlaying()
    }
}

// MARK: - Adding to the queue

extension Player {
    /// Clears all upcoming songs after the currently playing one (read after a crossfade finishes, as `remove`).
    func clearUpcoming() {
        editQueue { $0.removeSubrange(min((index ?? -1) + 1, $0.count)...) }
    }

    /// Inserts a song at `offset`, never before the playing one: a crossfade finishing moves that on a place.
    func insert(_ item: QueueItem, at offset: Int) {
        editQueue { $0.insert(item, at: min(max(offset, (index ?? -1) + 1), $0.count)) }
    }

    /// Inserts songs right after the current one.
    func playNext(_ items: [QueueItem]) {
        guard !items.isEmpty else { return }
        if fade != nil { finishFade() }
        queue.insert(contentsOf: items, at: index.map { $0 + 1 } ?? 0)
        if index == nil { start(0) } else { prepareNext() }
    }

    /// Adds songs after the queued ones, ahead of any Autoplay added.
    func addToQueue(_ items: [QueueItem]) {
        guard !items.isEmpty else { return }
        if fade != nil { finishFade() }
        let after = (index ?? -1) + 1
        let at = queue[after...].firstIndex(where: \.isAutoplay) ?? queue.endIndex
        queue.insert(contentsOf: items, at: at)
        if index == nil {
            start(0)
        } else if ready?.index != nextIndex() || (ready.map { at <= $0.index } ?? true) {
            prepareNext()   // the ready song moved, wrapped differently, or there wasn't one
        }
    }
}

// MARK: - Smart crossfade

extension Player {
    /// Learns where this deck's song really ends, so the fade can end with its music.
    private func findMusicEnd(_ stream: ResolvedStream, on deck: Int) {
        musicEnds[deck] = nil
        edgeTasks[deck].forEach { $0.cancel() }   // the song they were about has gone
        edgeTasks[deck] = []
        guard settings.start == .smart, let musicEdge, let item = decks[deck].currentItem else { return }
        let id = ObjectIdentifier(item)
        edgeTasks[deck].append(Task { [weak self] in
            guard let end = await musicEdge(stream, true), let self, self.holds(id, on: deck) else { return }
            self.musicEnds[deck] = end
            devLog(String(format: "smart: the music ends at %.1fs of %.1fs", end, stream.duration ?? 0))
        })
    }

    /// The next song starts where its music does, unless it carries straight on from this one (an album
    /// played gapless).
    private func skipLeadingSilence(_ stream: ResolvedStream, on deck: Int, index n: Int) {
        guard settings.start == .smart, let musicEdge, let i = index, let item = decks[deck].currentItem,
              !(settings.gaplessAlbums && sameAlbum(i, n)) else { return }
        let id = ObjectIdentifier(item)
        edgeTasks[deck].append(Task { [weak self] in
            guard let start = await musicEdge(stream, false), start > 0.25, let self, self.holds(id, on: deck),
                  self.ready?.deck == deck, self.decks[deck].rate == 0 else { return }
            await self.decks[deck].seek(to: CMTime(seconds: start, preferredTimescale: 600),
                                        toleranceBefore: .zero, toleranceAfter: .zero)
            devLog(String(format: "smart: the next song's music starts at %.1fs", start))
        })
    }

    private func holds(_ item: ObjectIdentifier, on deck: Int) -> Bool {
        decks[deck].currentItem.map(ObjectIdentifier.init) == item
    }
}

/// A deck's old player, handed whole to a background queue to stop and let go of: nothing on the main actor
/// keeps it, so it's only ever touched there, one thread at a time.
private struct ClearedDeck: @unchecked Sendable {
    let player: AVPlayer
    let ticker: Any?
    let failure: NSKeyValueObservation?

    func empty() {
        player.pause()
        if let ticker { player.removeTimeObserver(ticker) }
        failure?.invalidate()
        player.replaceCurrentItem(with: nil)
    }
}
