// مشغل الصوت والفيديو الداخلي: AVPlayer مع تحليل طيف الصوت عبر MTAudioProcessingTap،
// وقائمة تشغيل من نفس المجلد، والتشغيل في الخلفية، وأزرار شاشة القفل.
import AVFoundation
import Accelerate
import MediaToolbox
import MediaPlayer
import SwiftUI
import UIKit

enum RepeatMode: Int, CaseIterable {
    case off, all, one

    var icon: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

@MainActor
final class MediaPlayer: ObservableObject {
    static let shared = MediaPlayer()

    let player = AVPlayer()

    @Published private(set) var current: URL?
    @Published private(set) var playlist: [URL] = []
    @Published private(set) var isPlaying = false
    @Published private(set) var time: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isVideo = false
    @Published private(set) var failed: String?
    @Published var visible = false
    @Published var minimized = false
    @Published var showPlaylist = false
    @Published var rate: Float = 1 { didSet { if isPlaying { player.rate = rate }; updateNowPlaying() } }
    @Published var volume: Float = 1 { didSet { player.volume = volume } }
    @Published var repeatMode: RepeatMode = .off
    /// قيم أعمدة الطيف من 0 إلى 1.
    @Published private(set) var bands: [Float] = Array(repeating: 0, count: SpectrumAnalyzer.bandCount)

    static let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var analyzer: SpectrumAnalyzer?
    private var loadTask: Task<Void, Never>?

    private init() {
        player.allowsExternalPlayback = false   // لا يخرج التشغيل إلى أجهزة أخرى
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.time = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d }
                if self.player.rate == 0 && self.isPlaying && self.player.timeControlStatus == .paused { self.isPlaying = false; self.updateNowPlaying() }
            }
        }
        setupRemoteCommands()
    }

    static func isMedia(_ url: URL) -> Bool {
        let k = FileKind.of(url: url, isDirectory: false)
        return k == .audio || k == .video
    }

    // MARK: - التحكم

    /// يفتح ملفًا ويبني قائمة التشغيل من ملفات الوسائط في نفس المجلد.
    func open(_ url: URL) {
        let dir = url.deletingLastPathComponent()
        let items = (try? FileStore.shared.list(dir)) ?? []
        let media = items.filter { !$0.isDirectory && Self.isMedia($0.url) }.map(\.url)
        playlist = media.contains(url) ? media : [url]
        visible = true
        minimized = false
        load(url, autoplay: true)
        SoundFX.shared.play(.expand, volume: 0.5)
    }

    func load(_ url: URL, autoplay: Bool) {
        loadTask?.cancel()
        failed = nil
        current = url
        time = 0
        duration = 0
        bands = Array(repeating: 0, count: SpectrumAnalyzer.bandCount)
        isVideo = FileKind.of(url: url, isDirectory: false) == .video
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain   // السرعة لا تغيّر طبقة الصوت
        let analyzer = SpectrumAnalyzer { [weak self] values in
            Task { @MainActor in self?.bands = values }
        }
        self.analyzer = analyzer
        player.replaceCurrentItem(with: item)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        loadTask = Task { [weak self] in
            do {
                let tracks = try await asset.loadTracks(withMediaType: .audio)
                let d = try await asset.load(.duration)
                guard let self, !Task.isCancelled, self.current == url else { return }
                if d.seconds.isFinite { self.duration = d.seconds }
                if let track = tracks.first, let mix = analyzer.audioMix(for: track) {
                    item.audioMix = mix
                }
            } catch {
                guard let self, self.current == url else { return }
                self.failed = error.localizedDescription
                self.pause()
            }
        }
        if autoplay { play() }
        updateNowPlaying()
    }

    func play() {
        guard player.currentItem != nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        if duration > 0, time >= duration - 0.3 { player.seek(to: .zero) }
        player.playImmediately(atRate: rate)
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        bands = Array(repeating: 0, count: SpectrumAnalyzer.bandCount)
        updateNowPlaying()
    }

    func toggle() { isPlaying ? pause() : play() }

    func seek(to seconds: Double) {
        let s = max(0, min(seconds, duration > 0 ? duration : seconds))
        time = s
        player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func skip(_ delta: Double) { seek(to: time + delta) }

    func next() { step(1) }
    func previous() {
        if time > 3 { seek(to: 0) } else { step(-1) }
    }

    private func step(_ d: Int) {
        guard let current, let i = playlist.firstIndex(of: current), !playlist.isEmpty else { return }
        var j = i + d
        if j >= playlist.count { j = 0 }
        if j < 0 { j = playlist.count - 1 }
        load(playlist[j], autoplay: true)
    }

    func cycleRate() {
        let i = Self.rates.firstIndex(of: rate) ?? 2
        rate = Self.rates[(i + 1) % Self.rates.count]
    }

    func cycleRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % RepeatMode.allCases.count) ?? .off
    }

    func close() {
        pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        playlist = []
        visible = false
        loadTask?.cancel()
        analyzer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }

    private func finished() {
        switch repeatMode {
        case .one:
            seek(to: 0); play()
        case .all:
            step(1)
        case .off:
            if let current, let i = playlist.firstIndex(of: current), i + 1 < playlist.count {
                load(playlist[i + 1], autoplay: true)
            } else {
                pause()
                seek(to: 0)
            }
        }
    }

    // MARK: - شاشة القفل

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.play() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let current else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: current.deletingPathExtension().lastPathComponent,
            MPMediaItemPropertyArtist: "Nexus Term",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0,
        ]
    }
}

// MARK: - تحليل الطيف

/// يقرأ عينات الصوت أثناء التشغيل (MTAudioProcessingTap) ويحسب طاقة نطاقات التردد بتحويل فورييه.
final class SpectrumAnalyzer {
    static let bandCount = 32
    private static let n = 1024
    private static let log2n = vDSP_Length(10)

    private let onBands: ([Float]) -> Void
    private let fft: FFTSetup?
    private var window = [Float](repeating: 0, count: SpectrumAnalyzer.n)
    private var samples = [Float]()
    private var smoothed = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var lastEmit = CFAbsoluteTimeGetCurrent()
    private var isFloat = true

    init(onBands: @escaping ([Float]) -> Void) {
        self.onBands = onBands
        fft = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        vDSP_hann_window(&window, vDSP_Length(Self.n), Int32(vDSP_HANN_NORM))
        samples.reserveCapacity(Self.n * 2)
    }

    deinit {
        if let fft { vDSP_destroy_fftsetup(fft) }
    }

    func audioMix(for track: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(self).toOpaque()),
            init: { _, clientInfo, storageOut in
                storageOut.pointee = clientInfo
            },
            finalize: { tap in
                Unmanaged<SpectrumAnalyzer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let a = Unmanaged<SpectrumAnalyzer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                a.isFloat = (format.pointee.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            },
            unprepare: { _ in },
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut)
                guard status == noErr else { return }
                let a = Unmanaged<SpectrumAnalyzer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                a.consume(UnsafeMutableAudioBufferListPointer(bufferList), frames: Int(framesOut.pointee))
            })
        var tap: MTAudioProcessingTap?
        let err = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard err == noErr, let tap else {
            Unmanaged<SpectrumAnalyzer>.fromOpaque(callbacks.clientInfo!).release()
            return nil
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    /// يعمل على خيط الصوت.
    private func consume(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard isFloat, let first = buffers.first, let data = first.mData, frames > 0 else { return }
        let channels = max(Int(first.mNumberChannels), 1)
        let ptr = data.assumingMemoryBound(to: Float.self)
        let count = min(frames, Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels)
        for i in 0..<count { samples.append(ptr[i * channels]) }
        guard samples.count >= Self.n else { return }
        let block = Array(samples.suffix(Self.n))
        samples.removeAll(keepingCapacity: true)
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastEmit > 1.0 / 30 else { return }
        lastEmit = now
        onBands(analyze(block))
    }

    private func analyze(_ block: [Float]) -> [Float] {
        guard let fft else { return smoothed }
        let half = Self.n / 2
        var windowed = [Float](repeating: 0, count: Self.n)
        vDSP_vmul(block, 1, window, 1, &windowed, 1, vDSP_Length(Self.n))
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var mags = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { cp in
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(half))
            }
        }
        // نطاقات لوغاريتمية من البين 1 حتى نهاية الطيف
        var out = [Float](repeating: 0, count: Self.bandCount)
        let maxBin = Float(half - 1)
        for b in 0..<Self.bandCount {
            let lo = Int(pow(maxBin, Float(b) / Float(Self.bandCount)))
            let hi = max(lo + 1, Int(pow(maxBin, Float(b + 1) / Float(Self.bandCount))))
            var sum: Float = 0
            for k in max(lo, 1)..<min(hi, half) { sum += mags[k] }
            let avg = sum / Float(max(hi - lo, 1))
            // vDSP_fft_zrip لا يطبّع النتيجة: القيمة مضروبة في (2·n)² تقريبًا، فبدون القسمة كانت كل الأعمدة مشبعة
            let norm = avg / Float(4 * Self.n * Self.n)
            let db = 10 * log10(norm + 1e-12)          // 0 dBFS للإشارة الكاملة
            let v = max(0, min(1, (db + 75) / 65))
            smoothed[b] = max(v, smoothed[b] * 0.85)  // صعود سريع وهبوط ناعم
            out[b] = smoothed[b]
        }
        return out
    }
}
