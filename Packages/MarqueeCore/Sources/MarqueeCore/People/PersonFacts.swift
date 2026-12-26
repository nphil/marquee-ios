import Foundation

/// The fixed wording of a person page, the same on every platform.
public enum PersonWording {
    public static let biographySource = "Biography from TMDB"
    public static let libraryHeading = "In your libraries"
    public static let otherHeading = "Other titles"
}

/// The plain facts under a name, and the biography as paragraphs of plain text.
enum PersonFacts {
    /// Role, age (or the years lived) and birthplace, each left out when TMDB does not know it.
    static func facts(_ person: SeerrPerson, today: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> [String] {
        [role(person.department), age(person, today: today, calendar: calendar), birthplace(person.birthplace)]
            .compactMap { $0 }
    }

    static func role(_ department: String?) -> String? {
        switch department {
        case nil: nil
        case "Acting": "Actor"
        case "Directing": "Director"
        case "Writing": "Writer"
        case "Production": "Producer"
        case "Creator": "Creator"
        case "Camera": "Cinematographer"
        case "Editing": "Editor"
        case "Sound": "Sound and music"
        case "Art": "Art department"
        case let other?: other
        }
    }

    private static func age(_ person: SeerrPerson, today: Date, calendar: Calendar) -> String? {
        let born = person.birthday.flatMap(PersonDate.init)
        if let died = person.deathday.flatMap(PersonDate.init) {
            return born.map { "\($0.year)–\(died.year)" } ?? "Died \(died.year)"
        }
        guard let born, let month = born.month, let day = born.day else { return nil }
        let now = calendar.dateComponents([.year, .month, .day], from: today)
        guard let year = now.year, let thisMonth = now.month, let thisDay = now.day else { return nil }
        let age = year - born.year - ((thisMonth, thisDay) < (month, day) ? 1 : 0)
        guard age > 0 else { return nil }
        return age == 1 ? "1 year" : "\(age) years"
    }

    /// TMDB ends American birthplaces with the country, which adds nothing.
    static func birthplace(_ text: String?) -> String? {
        guard var place = text?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty else { return nil }
        for country in [", USA", ", U.S.A.", ", U.S.", ", United States of America", ", United States"]
        where place.hasSuffix(country) {
            place.removeLast(country.count)
            break
        }
        return place
    }

    /// Markup and footnote marks such as `[17]` removed; line breaks separate paragraphs.
    static func paragraphs(_ biography: String?) -> [String] {
        guard var text = biography else { return [] }
        func replace(_ pattern: String, _ with: String) {
            text = text.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        replace("<br\\s*/?>|</p\\s*>", "\n")
        replace("</?[a-z][^<>]*>", "")
        for (entity, character) in [
            ("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&ndash;", "–"), ("&mdash;", "—"),
            ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"),
        ] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        replace("[ \\t]*\\[(?:\\d{1,3}|[a-z]|(?:note|nb) ?\\d{1,3}|citation needed|clarification needed)\\]", "")
        replace("[ \\t\\u00a0]+", " ")
        return text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// A date as TMDB and the photo service write it: `YYYY`, `YYYY-MM` or `YYYY-MM-DD`.
struct PersonDate {
    var year: Int
    var month: Int?
    var day: Int?

    init?(_ text: String) {
        let parts = text.prefix(10).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard let year = parts.first ?? nil, year > 0 else { return nil }
        self.year = year
        if parts.count > 1, let month = parts[1], (1...12).contains(month) {
            self.month = month
            if parts.count > 2, let day = parts[2], (1...31).contains(day) { self.day = day }
        }
    }

    private static let months = [
        "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
        "November", "December",
    ]

    /// "April 20, 2020", or as much of it as the date holds.
    var words: String {
        guard let month else { return String(year) }
        let name = Self.months[month - 1]
        return day.map { "\(name) \($0), \(year)" } ?? "\(name) \(year)"
    }
}
