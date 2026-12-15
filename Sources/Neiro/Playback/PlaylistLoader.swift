import AVFoundation

/// Hands AVFoundation a playlist made in memory (`ResolvedStream.playlist`) under a made-up URL
/// scheme; the segments it lists are googlevideo URLs, which AVFoundation fetches itself.
final class PlaylistLoader: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    private static let queue = DispatchQueue(label: "neiro.playlist-loader")
    private let playlist: Data

    /// An asset that plays `playlist`. The asset only holds its loader weakly: keep the loader too.
    static func asset(playing playlist: String) -> (AVURLAsset, PlaylistLoader) {
        let loader = PlaylistLoader(playlist: Data(playlist.utf8))
        let asset = AVURLAsset(url: URL(string: "neiro-playlist://\(UUID().uuidString).m3u8")!)
        asset.resourceLoader.setDelegate(loader, queue: queue)
        return (asset, loader)
    }

    private init(playlist: Data) { self.playlist = playlist }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard request.request.url?.scheme == "neiro-playlist" else { return false }
        request.dataRequest?.respond(with: playlist)
        request.finishLoading()
        return true
    }
}
