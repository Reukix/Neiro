import AVFoundation

/// Feeds an in-memory HLS byte-range playlist (`ResolvedStream.playlist`) to `AVURLAsset` so AAC
/// tracks begin playing immediately instead of downloading the full file up front.
final class PlaylistLoader: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    private static let queue = DispatchQueue(label: "dev.neiro.ios.playlist-loader")
    private let playlist: Data

    static func asset(playing playlist: String) -> (AVURLAsset, PlaylistLoader) {
        let loader = PlaylistLoader(playlist: Data(playlist.utf8))
        let asset = AVURLAsset(url: URL(string: "neiro-playlist://\(UUID().uuidString).m3u8")!)
        asset.resourceLoader.setDelegate(loader, queue: queue)
        return (asset, loader)
    }

    private init(playlist: Data) {
        self.playlist = playlist
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard request.request.url?.scheme == "neiro-playlist" else { return false }
        if let info = request.contentInformationRequest {
            info.contentType = "public.m3u-playlist"
            info.contentLength = Int64(playlist.count)
            info.isByteRangeAccessSupported = false
        }
        request.dataRequest?.respond(with: playlist)
        request.finishLoading()
        return true
    }
}
