import Testing
@testable import YTMKit

/// Links as people paste them: from the share sheet, the address bar, Copy Link, with and without `https://`.
@Suite struct YouTubeLinks {
    @Test func songsAndVideos() {
        let id = "lY3-5sbSnB4"
        for text in ["https://music.youtube.com/watch?v=\(id)&si=Qd7abc", "music.youtube.com/watch?v=\(id)",
                     "https://www.youtube.com/watch?feature=share&v=\(id)", "https://m.youtube.com/watch?v=\(id)",
                     "https://youtu.be/\(id)?si=abc", "https://youtube.com/shorts/\(id)", "https://www.youtube.com/live/\(id)",
                     "https://www.youtube.com/embed/\(id)", "  https://youtu.be/\(id)\n"] {
            #expect(YouTubeLink(text) == .video(id, start: nil, list: nil), "\(text)")
        }
    }

    @Test func aTimeIn() {
        #expect(YouTubeLink("https://youtu.be/yr8bWnnkoDA?t=2832") == .video("yr8bWnnkoDA", start: 2832, list: nil))
        #expect(YouTubeLink("https://www.youtube.com/watch?v=yr8bWnnkoDA&t=47m12s")
            == .video("yr8bWnnkoDA", start: 2832, list: nil))
        #expect(YouTubeLink("https://youtu.be/yr8bWnnkoDA?t=1h2m3s") == .video("yr8bWnnkoDA", start: 3723, list: nil))
        #expect(YouTubeLink("https://youtu.be/yr8bWnnkoDA?t=90s") == .video("yr8bWnnkoDA", start: 90, list: nil))
        #expect(YouTubeLink("https://youtu.be/yr8bWnnkoDA?t=0") == .video("yr8bWnnkoDA", start: nil, list: nil))
        #expect(YouTubeLink("https://youtu.be/yr8bWnnkoDA?t=soon") == .video("yr8bWnnkoDA", start: nil, list: nil))
    }

    @Test func aSongInAList() {
        #expect(YouTubeLink("https://music.youtube.com/watch?v=lY3-5sbSnB4&list=PLabc123")
            == .video("lY3-5sbSnB4", start: nil, list: "PLabc123"))
        #expect(YouTubeLink("https://music.youtube.com/watch?list=RDAMVMlY3-5sbSnB4") == .playlist("RDAMVMlY3-5sbSnB4"))
    }

    @Test func pages() {
        #expect(YouTubeLink("https://music.youtube.com/playlist?list=PLabc123&si=x") == .playlist("PLabc123"))
        #expect(YouTubeLink("https://youtube.com/playlist?list=OLAK5uy_kR9abc") == .playlist("OLAK5uy_kR9abc"))
        #expect(YouTubeLink("https://music.youtube.com/browse/MPREb_abc123") == .album("MPREb_abc123"))
        #expect(YouTubeLink("https://music.youtube.com/browse/VLPLabc123") == .playlist("PLabc123"))
        #expect(YouTubeLink("https://music.youtube.com/channel/UCabc123") == .artist("UCabc123"))
        #expect(YouTubeLink("https://www.youtube.com/@anjunadeep") == .handle("anjunadeep"))
        #expect(YouTubeLink("https://www.youtube.com/@anjunadeep/videos") == .handle("anjunadeep"))
    }

    @Test func notLinksItCanOpen() {
        for text in ["marsh endless", "https://example.com/watch?v=lY3-5sbSnB4", "https://youtu.be/short",
                     "https://www.youtube.com/watch?v=lY3-5sbSnB4x", "https://www.youtube.com/feed/library",
                     "https://music.youtube.com/playlist", "https://www.youtube.com/@", "https://notyoutube.com/watch?v=lY3-5sbSnB4"] {
            #expect(YouTubeLink(text) == nil, "\(text)")
        }
    }
}
