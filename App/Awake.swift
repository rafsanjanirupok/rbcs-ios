import AVFoundation

/// Keeps the app running while it is off the screen, by playing silence beside whatever else is playing. Without a paid
/// Apple account nothing outside the phone can wake the app, and iPhone's own turn comes minutes too late.
@MainActor final class Awake {
    static let shared = Awake()
    private var player: AVAudioPlayer?
    private(set) var on = false

    private init() {
        let centre = NotificationCenter.default
        // After a phone call, and when iOS restarts its sound service.
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification] {
            centre.addObserver(forName: name, object: nil, queue: .main) { note in
                let reset = note.name == AVAudioSession.mediaServicesWereResetNotification
                MainActor.assumeIsolated {
                    if reset { Awake.shared.player = nil }
                    Awake.shared.hold()
                }
            }
        }
    }

    /// Off while the app is on the screen, so voice messages and the scanner have the sound to themselves.
    func set(_ value: Bool) {
        on = value
        if value { hold() } else if player != nil {
            player?.stop()
            player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Asked again at every check, so a silence that was stopped starts again.
    func hold() {
        guard on, player?.isPlaying != true else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: .mixWithOthers)
        try? session.setActive(true)
        if player == nil {
            player = try? AVAudioPlayer(data: Self.silence)
            player?.numberOfLoops = -1
        }
        player?.play()
    }

    /// Ten seconds of nothing as a WAV file.
    private static let silence: Data = {
        let rate: UInt32 = 8000, size = rate * 2 * 10
        func bytes<T: FixedWidthInteger>(_ n: T) -> Data { withUnsafeBytes(of: n.littleEndian) { Data($0) } }
        return Data("RIFF".utf8) + bytes(36 + size) + Data("WAVEfmt ".utf8) + bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1))
            + bytes(rate) + bytes(rate * 2) + bytes(UInt16(2)) + bytes(UInt16(16)) + Data("data".utf8) + bytes(size) + Data(count: Int(size))
    }()
}
