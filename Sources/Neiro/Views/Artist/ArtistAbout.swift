import SwiftUI
import YTMKit

/// The hero's "More about" popover: an artist's whole bio, then their monthly audience, subscribers
/// and views, each only when YouTube Music gives it.
struct ArtistAbout: View {
    let artist: ArtistPage
    let bio: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About \(artist.name)").font(.headline)
            ScrollView {
                Text(bio)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 260)   // as tall as a short bio, scrolling past that
            VStack(spacing: 4) {
                ForEach(facts, id: \.label) { fact in
                    HStack {
                        Text(fact.label).foregroundStyle(.secondary)
                        Spacer()
                        Text(fact.value)
                    }
                }
            }
            .monospacedDigit()
        }
        .padding(16)
        .frame(width: 330)
    }

    /// "1.39M", "113K", "11,628,404,989": the numbers alone, as the label says what they count.
    private var facts: [(label: String, value: String)] {
        [("Monthly audience", artist.audience?.replacing(" monthly audience", with: "")),
         ("Subscribers", artist.subscribers),
         ("Views", artist.views?.replacing(" views", with: ""))]
            .compactMap { label, value in value.map { (label, $0) } }
    }
}
