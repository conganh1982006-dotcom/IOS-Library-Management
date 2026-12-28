import AVFoundation

/// Phát lặp lại file library-tune.wav. Nhạc tự soạn nên không vướng bản quyền.
final class MusicPlayer {
    static let shared = MusicPlayer()
    private var player: AVAudioPlayer?

    func play(volume: Double) {
        if player == nil, let url = Bundle.main.url(forResource: "library-tune", withExtension: "wav") {
            // .ambient: im lặng khi máy gạt chế độ im lặng, không cắt nhạc của app khác.
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1
        }
        setVolume(volume)
        player?.play()
    }

    func stop() { player?.pause() }

    func setVolume(_ volume: Double) { player?.volume = Float(volume) }
}
