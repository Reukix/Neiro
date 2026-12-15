import CoreGraphics
import MediaPlayer
import Testing
@testable import Neiro

struct NowPlayingTests {
    /// MediaPlayer asks for the cover off the main thread; a handler isolated to the main actor traps there.
    @MainActor @Test func artworkGivesItsImageOffTheMainThread() async throws {
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        nonisolated(unsafe) let artwork = Player.nowPlayingArtwork(image)
        #expect(artwork.bounds.size == CGSize(width: 4, height: 4))
        let size = await Task.detached { artwork.image(at: CGSize(width: 2, height: 2))?.size }.value
        #expect(size == CGSize(width: 4, height: 4))
    }

    @Test func albumCoverFitsMinimumWindow() {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 980, height: 544), isVideo: false)

        #expect(layout.topPadding + layout.estimatedColumnHeight + layout.bottomPadding <= 544)
        let totalWidth = layout.leadingPadding + layout.controlsWidth + layout.columnSpacing
            + layout.panelWidth + layout.trailingPadding
        #expect(totalWidth <= 980)
        #expect(layout.coverSize.width == layout.coverSize.height)
        #expect(layout.coverSize.width >= 280)
    }

    @Test func videoCoverFitsMinimumWindow() {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 980, height: 544), isVideo: true)

        #expect(layout.topPadding + layout.estimatedColumnHeight + layout.bottomPadding <= 544)
        let totalWidth = layout.leadingPadding + layout.controlsWidth + layout.columnSpacing
            + layout.panelWidth + layout.trailingPadding
        #expect(totalWidth <= 980)
        #expect(abs(layout.coverSize.height - layout.coverSize.width * 9 / 16) <= 1)
    }

    @Test(arguments: [false, true])
    func spaciousWindowPreservesDesignDimensions(isVideo: Bool) {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 1280, height: 748), isVideo: isVideo)

        #expect(layout.coverSize == (isVideo ? CGSize(width: 600, height: 338) : CGSize(width: 380, height: 380)))
        #expect(layout.panelWidth == 304)
        #expect(layout.leadingPadding == 56)
        #expect(layout.trailingPadding == 16)
        #expect(layout.bottomPadding == 16)
        #expect(layout.columnSpacing == 48)
        #expect(layout.stackSpacing == 16)
        #expect(layout.transportSpacing == 22)
    }
}
