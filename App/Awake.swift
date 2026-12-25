import AVFoundation

/// Keeps the app running while it is off the screen, by playing silence beside whatever else is playing. Without a paid
/// Apple account nothing outside the phone can wake the app, and iPhone's own turn comes minutes too late.
final class Awake: @unchecked Sendable {
    static let shared = Awake()
    /// The sound service can take a tenth of a second to answer: never on the thread that draws. Everything below is used on this queue only.
    private let queue = DispatchQueue(label: "rbcs.awake", qos: .userInitiated)
    private var player: AVAudioPlayer?
    private var on = false

    private init() {
        // After a phone call, and when iOS restarts its sound service.
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [self] _ in
                queue.async { [self] in
                    if name == AVAudioSession.mediaServicesWereResetNotification { player = nil }
                    play()
                }
            }
        }
    }

    /// Off while the app is on the screen, so voice messages and the scanner have the sound to themselves.
    func set(_ value: Bool) {
        queue.async { [self] in
            on = value
            if value { play() } else if player != nil {
                player?.stop()
                player = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    /// Asked again at every check, so a silence that was stopped starts again.
    func hold() { queue.async { [self] in play() } }

    private func play() {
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
        var wav = Data("RIFF".utf8)
        wav += bytes(36 + size) + Data("WAVEfmt ".utf8)
        wav += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1))
        wav += bytes(rate) + bytes(rate * 2) + bytes(UInt16(2)) + bytes(UInt16(16))
        wav += Data("data".utf8) + bytes(size) + Data(count: Int(size))
        return wav
    }()
}
