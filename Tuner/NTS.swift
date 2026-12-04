import Foundation

struct Show: Equatable, Sendable {
    let title: String
    let location: String?
    let start: Date
    let end: Date
    let artwork: URL?
    /// The episode's page on nts.live. Upcoming episodes have one too.
    let page: URL?
    /// Where to look up the episode's real name, when `title` is only the
    /// broadcast title with its capitals softened. Nil when NTS sent the name.
    var nameSource: URL? = nil
}

struct Schedule: Equatable, Sendable {
    let now: Show
    /// Everything NTS lists after `now`, in order: seventeen shows, about a day.
    let upcoming: [Show]

    var next: Show? { upcoming.first }

    /// The schedule with looked-up episode names in place of softened
    /// broadcast titles, wherever a name has arrived.
    /// Episode records in place of what the live endpoint left out: the
    /// show's own name for a softened title, and the place it's from.
    func named(_ episodes: [URL: NTS.Episode]) -> Schedule {
        func fill(_ show: Show) -> Show {
            guard let source = show.nameSource, let episode = episodes[source] else { return show }
            return Show(
                title: episode.name ?? show.title, location: show.location ?? episode.location,
                start: show.start, end: show.end, artwork: show.artwork, page: show.page
            )
        }
        return Schedule(now: fill(now), upcoming: upcoming.map(fill))
    }

    func named(_ names: [URL: String]) -> Schedule {
        func name(_ show: Show) -> Show {
            guard let source = show.nameSource, let name = names[source] else { return show }
            return Show(title: name, location: show.location, start: show.start, end: show.end, artwork: show.artwork, page: show.page)
        }
        return Schedule(now: name(now), upcoming: upcoming.map(name))
    }

    /// Every episode record a name could come from.
    var nameSources: [URL] {
        ([now] + upcoming).compactMap(\.nameSource)
    }

    /// The schedule as it stands at `date`: shows that have ended drop off
    /// and the one on air becomes `now`, without waiting for nts.live.
    func current(at date: Date) -> Schedule {
        let shows = [now] + upcoming
        guard let on = shows.firstIndex(where: { $0.end > date }) else {
            return Schedule(now: shows[shows.count - 1], upcoming: [])
        }
        return Schedule(now: shows[on], upcoming: Array(shows[(on + 1)...]))
    }
}

/// The public endpoint nts.live itself polls for the live channels.
enum NTS {
    static let liveURL = URL(string: "https://www.nts.live/api/v2/live")!

    /// Keyed by channel name, "1" and "2".
    static func live() async throws -> [String: Schedule] {
        var request = URLRequest(url: liveURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: request)
        return try decode(data)
    }

    /// What came back from asking for an episode record.
    enum Lookup: Equatable {
        case found(Episode)
        /// The record is gone or has nothing usable: don't ask again.
        case nothing
        /// The network or the server failed: worth another try later.
        case failed
    }

    static func lookup(data: Data?, status: Int?) -> Lookup {
        .failed
    }

    /// What an episode's API record adds to a broadcast.
    struct Episode: Equatable, Sendable {
        let name: String?
        let location: String?
    }

    /// The episode's name and place from its API record. Nil if it has
    /// neither.
    static func episode(from data: Data) -> Episode? {
        struct Record: Decodable { let locationLong: String? }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let location = (try? decoder.decode(Record.self, from: data))?.locationLong?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let episode = Episode(name: episodeName(from: data), location: location?.isEmpty == false ? location : nil)
        return episode.name == nil && episode.location == nil ? nil : episode
    }

    static func episode(at url: URL) async -> Episode? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return episode(from: data)
    }

    /// The episode's own name from its API record, set the way titles are.
    static func episodeName(from data: Data) -> String? {
        struct Episode: Decodable { let name: String? }
        let name = (try? JSONDecoder().decode(Episode.self, from: data))?.name?
            .decodingHTMLEntities
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name, !name.isEmpty else { return nil }
        return name.keepingConnectorsTogether
    }

    static func episodeName(at url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return episodeName(from: data)
    }

    static func decode(_ data: Data) throws -> [String: Schedule] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let response = try decoder.decode(LiveResponse.self, from: data)

        return Dictionary(uniqueKeysWithValues: response.results.map { channel in
            (channel.channelName, Schedule(now: channel.now.show, upcoming: channel.upcoming.map(\.show)))
        })
    }
}

private struct LiveResponse: Decodable {
    let results: [Channel]

    struct Channel: Decodable {
        let channelName: String
        let now: Broadcast
        /// `next`, then `next2` to `next17`, each its own key.
        let upcoming: [Broadcast]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            channelName = try container.decode(String.self, forKey: Key("channelName"))
            now = try container.decode(Broadcast.self, forKey: Key("now"))
            upcoming = container.allKeys
                .compactMap { key -> (Int, Broadcast)? in
                    guard let place = Self.place(of: key.stringValue),
                          let broadcast = try? container.decode(Broadcast.self, forKey: key) else { return nil }
                    return (place, broadcast)
                }
                .sorted { $0.0 < $1.0 }
                .map(\.1)
        }

        /// 1 for `next`, 2 for `next2` and so on.
        private static func place(of key: String) -> Int? {
            guard key.hasPrefix("next") else { return nil }
            let number = key.dropFirst(4)
            return number.isEmpty ? 1 : Int(number)
        }

        struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(_ stringValue: String) { self.stringValue = stringValue }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
    }

    struct Broadcast: Decodable {
        let broadcastTitle: String
        let startTimestamp: Date
        let endTimestamp: Date
        let embeds: Embeds
        /// Every broadcast links to its episode in the API, even the ones
        /// too far ahead to have details yet.
        let links: [Link]?

        var show: Show {
            // broadcast_title is often shouted in caps; the episode name keeps
            // the show's own casing. Only the next show or two have one.
            let details = embeds.details
            let title = details?.name ?? broadcastTitle.decodingHTMLEntities.softeningCapitals
            return Show(
                title: title.trimmingCharacters(in: .whitespaces).keepingConnectorsTogether,
                location: details?.locationLong,
                start: startTimestamp,
                end: endTimestamp,
                artwork: details?.media?.backgroundMedium,
                page: details.flatMap { details in
                    guard let show = details.showAlias, let episode = details.episodeAlias else { return nil }
                    return URL(string: "https://www.nts.live/shows/\(show)/episodes/\(episode)")
                } ?? linkedPage,
                nameSource: details?.name == nil ? episodeRecord : nil
            )
        }

        /// The episode's record in the API.
        private var episodeRecord: URL? {
            links?.compactMap(\.href).first { $0.contains("/api/v2/shows/") && $0.contains("/episodes/") }
                .flatMap(URL.init(string:))
        }

        /// `…/api/v2/shows/<show>/episodes/<episode>` is the API's copy of
        /// the page at `…/shows/<show>/episodes/<episode>`.
        private var linkedPage: URL? {
            guard let href = links?.compactMap(\.href).first(where: { $0.contains("/api/v2/shows/") && $0.contains("/episodes/") }) else { return nil }
            return URL(string: href.replacingOccurrences(of: "/api/v2/", with: "/"))
        }
    }

    struct Link: Decodable {
        let href: String?
    }

    /// An object when NTS has episode details, an empty array when it doesn't.
    struct Embeds: Decodable {
        let details: Details?

        init(from decoder: Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            details = try? container?.decodeIfPresent(Details.self, forKey: .details)
        }

        enum CodingKeys: String, CodingKey { case details }
    }

    struct Details: Decodable {
        let name: String?
        let locationLong: String?
        let media: Media?
        let showAlias: String?
        let episodeAlias: String?
    }

    struct Media: Decodable {
        let backgroundMedium: URL?
    }
}

extension String {
    /// Stops a line breaking at the hyphen of a short compound, where one
    /// side has three letters or fewer: "lo-fi", "hip-hop", "sophisti-pop".
    /// Longer ones, like "post-punk", can still break.
    var keepingShortCompoundsTogether: String {
        let characters = Array(self)
        var result = ""
        for (i, character) in characters.enumerated() {
            result.append(character)
            guard character == "-" else { continue }
            let left = characters[..<i].reversed().prefix { $0.isLetter }.count
            let right = characters[(i + 1)...].prefix { $0.isLetter }.count
            if left > 0, right > 0, min(left, right) <= 3 {
                result.append("\u{2060}")
            }
        }
        return result
    }

    /// Joins short connecting words to the words they connect, so a line
    /// never ends on one.
    var keepingConnectorsTogether: String {
        let words = split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else { return self }
        var result = words[0]
        for i in 1..<words.count {
            let before = words[i - 1].lowercased()
            let word = words[i].lowercased()
            // "w/" and "&" hold on to the next word; "b2b" to both its neighbours.
            let glued = before == "w/" || before == "&" || before == "b2b" || word == "b2b"
            result += (glued && !words[i].isEmpty ? "\u{00A0}" : " ") + words[i]
        }
        return result
    }
}

private extension String {
    /// broadcast_title arrives HTML-escaped ("Bibio &amp; Dorian Concept").
    var decodingHTMLEntities: String {
        [("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
            .reduce(self) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// "CROSSED WIRES W/ AMANDA SIEGEL (R)" becomes "Crossed Wires w/ Amanda
    /// Siegel (R)". Only words written all in capitals change, so a guest's
    /// own lower-case styling stays, and abbreviations keep their capitals.
    var softeningCapitals: String {
        split(separator: " ", omittingEmptySubsequences: false).map { word in
            if word == "W/" { return "w/" }
            let letters = word.filter(\.isLetter)
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            guard letters.count > 1, letters.allSatisfy(\.isUppercase), !Self.abbreviations.contains(bare) else {
                return String(word)
            }
            var softened = ""
            var startsPart = true
            for character in word {
                if character.isLetter {
                    softened += startsPart ? character.uppercased() : character.lowercased()
                    startsPart = false
                } else {
                    softened.append(character)
                    if character == "-" { startsPart = true }
                }
            }
            return softened
        }
        .joined(separator: " ")
    }

    private static let abbreviations: Set<String> = [
        "DJ", "DJS", "MC", "MCS", "NTS", "B2B", "UK", "US", "USA", "LA", "NYC", "FM", "BBC", "TV",
        "II", "III", "IV", "EP", "LP", "OST", "R&B", "IDM", "EBM", "UKG", "DNB", "BPM", "AI", "XL", "EU",
    ]
}
