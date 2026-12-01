// مؤثرات الواجهة الصوتية (أصوات eDEX-UI من تأليف IceWolf، رخصة GPL-3.0) والاهتزاز.
import AVFoundation
import UIKit

enum SoundEffect: String, CaseIterable {
    case alarm, denied, error, expand, folder, granted, info, keyboard, panels, scan, stdin, stdout, theme
}

@MainActor
final class SoundFX {
    static let shared = SoundFX()

    private var players: [SoundEffect: [AVAudioPlayer]] = [:]
    private var lastPlay: [SoundEffect: Date] = [:]
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)

    private init() {
        // لا يوقف التطبيق صوت التطبيقات الأخرى، ويحترم زر الصامت.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for fx in SoundEffect.allCases {
            guard let url = Bundle.main.url(forResource: fx.rawValue, withExtension: "wav") else { continue }
            // نسخ متعددة للأصوات السريعة المتكررة مثل الكتابة
            let copies = (fx == .stdin || fx == .stdout) ? 4 : 1
            var list: [AVAudioPlayer] = []
            for _ in 0..<copies {
                if let p = try? AVAudioPlayer(contentsOf: url) {
                    p.prepareToPlay()
                    list.append(p)
                }
            }
            players[fx] = list
        }
    }

    func play(_ fx: SoundEffect, volume: Float = 1.0, minInterval: TimeInterval = 0) {
        guard AppSettings.shared.sounds else { return }
        let now = Date()
        if minInterval > 0, let last = lastPlay[fx], now.timeIntervalSince(last) < minInterval { return }
        lastPlay[fx] = now
        guard let list = players[fx], !list.isEmpty else { return }
        let p = list.first { !$0.isPlaying } ?? list[0]
        p.volume = volume
        p.currentTime = 0
        p.play()
    }

    func stop(_ fx: SoundEffect) {
        players[fx]?.forEach { $0.stop() }
    }

    func tap() {
        guard AppSettings.shared.haptics else { return }
        light.impactOccurred(intensity: 0.6)
    }

    func thump() {
        guard AppSettings.shared.haptics else { return }
        rigid.impactOccurred()
    }
}
