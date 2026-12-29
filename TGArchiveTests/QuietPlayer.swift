import AVFoundation

/// A player that keeps its item to itself, so iOS opens no audio output for it. A simulator can wait minutes for the Mac's
/// audio device. Each real item then holds a thread, until none is left to load the next file.
class QuietPlayer: AVPlayer, @unchecked Sendable {
    private var item: AVPlayerItem?

    override init() { super.init() }
    override init(playerItem item: AVPlayerItem?) {
        super.init()
        self.item = item
    }

    override var currentItem: AVPlayerItem? { item }
    override func replaceCurrentItem(with item: AVPlayerItem?) { self.item = item }
    override func play() {}
}
