import Testing
@testable import YTMKit

struct DownloadFormatTests {
    @Test func chunksCoverTheFileInOrder() {
        #expect(YTMClient.chunks(length: 10, size: 4) == [0...3, 4...7, 8...9])
        #expect(YTMClient.chunks(length: 8, size: 4) == [0...3, 4...7])
        #expect(YTMClient.chunks(length: 3, size: 4) == [0...2])
        #expect(YTMClient.chunks(length: 0, size: 4).isEmpty)

        let length: Int64 = 5_729_313   // a 6 min song at 128 kbps
        let chunks = YTMClient.chunks(length: length)
        #expect(chunks.count == 2)
        #expect(chunks.first?.lowerBound == 0 && chunks.last?.upperBound == length - 1)
        #expect(zip(chunks, chunks.dropFirst()).allSatisfy { $0.upperBound + 1 == $1.lowerBound })
    }
}
