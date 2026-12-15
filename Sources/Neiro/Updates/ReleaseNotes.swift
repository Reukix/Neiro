import Foundation

/// One release's notes, as git-cliff writes them (`cliff.toml`): `### Features`-style headings over
/// `- *(scope)* Message` bullets. The scope is dropped; it means something to the code, not to users.
struct ReleaseNotes: Sendable, Equatable, Identifiable {
    struct Section: Sendable, Equatable {
        let title: String
        var items: [String]
    }

    let version: String
    let date: Date?
    let sections: [Section]

    var id: String { version }

    /// Everything but headings and bullets (the `## [0.1.0]` line, the git-cliff comment) is ignored.
    static func parse(version: String, date: Date?, body: String) -> ReleaseNotes {
        var sections: [Section] = []
        for raw in body.split(whereSeparator: \.isNewline) {   // \r\n too, once edited on github.com
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("### ") {
                sections.append(Section(title: String(line.dropFirst(4)), items: []))
            } else if line.hasPrefix("- ") {
                var item = Substring(line.dropFirst(2))
                if item.hasPrefix("*("), let end = item.range(of: ")* ") { item = item[end.upperBound...] }
                if sections.isEmpty { sections.append(Section(title: "", items: [])) }
                sections[sections.count - 1].items.append(String(item))
            }
        }
        return ReleaseNotes(version: version, date: date, sections: sections)
    }
}
