import Foundation

// MARK: - Words for day ideas

// What Today and CarPlay say about a place, built only from the data. Nothing here claims
// opening hours, crowds, conditions or superlatives the data does not hold.

public extension Place {
    /// The small label for a poster: "Short walk", "Day walk", "Waterfall", "Hot spring",
    /// "Lighthouse", "Beach", "Lookout".
    var dayKindLabel: String {
        switch kind {
        case .walk: sight?.walk?.type?.displayName ?? PlaceKind.walk.displayName
        case .viewpoint: "Lookout"
        case .camp: camp?.displayName ?? PlaceKind.camp.displayName
        default: sight?.category ?? kind.displayName
        }
    }

    /// How long a walk takes in plain words, with the way back on a one-way track:
    /// "45 min return", "2 h loop", "1 h 30 min one way, 3 h there and back", "3-4 days".
    /// Nil when DOC gives no time.
    var walkTimeText: String? {
        guard let walk = sight?.walk, let duration = walk.durationSummary else { return nil }
        guard walk.minMinutes != nil || walk.minDays != nil else { return duration }
        switch walk.route {
        case .oneWay?:
            if walk.minDays == nil, let back = walkMinutesThereAndBack {
                return "\(duration) one way, \(Format.span(minutes: back)) there and back"
            }
            return "\(duration) one way"
        case .returnTrip?: return "\(duration) return"
        case .loop?: return "\(duration) loop"
        case nil: return duration
        }
    }

    /// The detail for a plan step: "2 h loop", "Waterfall, 30 m drop", "Hot pools, free
    /// entry", "Lighthouse", "Beach".
    var dayDetail: String {
        switch kind {
        case .walk:
            return walkTimeText ?? sight?.walk?.type?.displayName ?? PlaceKind.walk.displayName
        case .waterfall:
            return sight?.heightMeters.map { "Waterfall, \($0) m drop" } ?? "Waterfall"
        case .camp:
            return campPhrase
        default:
            let label = dayKindLabel
            return sight?.fee == .free ? "\(label), free entry" : label
        }
    }

    /// One warm, true line for a poster. `evening` is today's sunset when the idea is for
    /// this evening, and is added to the line.
    ///
    /// "A 45 min return walk, easy", "A big day out: 7-9 h, intermediate to advanced",
    /// "A 30 m waterfall near Taupō", "Free hot pools near Hanmer Springs", "A lookout near
    /// Queenstown, sunset 8:52 pm".
    ///
    /// `nameLocality` false leaves out "near <locality>", for a remote place whose locality is
    /// the nearest town over a range it has no road across.
    func dayTagline(evening sunset: Date? = nil, nameLocality: Bool = true, calendar: Calendar = .newZealand) -> String {
        let nearText = nameLocality ? self.nearText : ""
        var line: String
        switch kind {
        case .walk:
            line = walkTagline
        case .waterfall:
            line = (sight?.heightMeters.map { Self.withArticle("\($0) m waterfall") } ?? "A waterfall") + nearText
        case .beach:
            line = "A beach" + nearText
        case .viewpoint:
            line = "A lookout" + nearText
        case .swimming:
            line = "A swimming spot" + nearText
        case .hotPool:
            let pools = sight?.category == "Hot pools"
            let free = sight?.fee == .free
            line = (pools ? (free ? "Free hot pools" : "Hot pools") : (free ? "A free hot spring" : "A hot spring")) + nearText
        case .sight:
            if let category = sight?.category {
                line = Self.categoryPhrase(category) + nearText
            } else {
                // Nothing in the data says what it is; a high notability says it is known.
                line = (notability >= 60 ? "Worth a stop" : "A sight") + nearText
            }
            if sight?.fee == .free { line += ", free entry" }
        case .camp:
            line = campPhrase
        case .gym, .supermarket, .fuel, .toilet, .shower, .dumpStation, .water:
            line = subtitle
        }
        if let sunset, isForTheView { line += ", sunset \(Format.time(sunset, calendar: calendar))" }
        return line
    }

    /// What to do there, led by facts from the data and never naming the kind (the poster's
    /// subtitle shows `dayKindLabel`): "Walk there and back in 45 min, easy", "Start early:
    /// 7-9 h, intermediate to expert", "An 11 m drop", "Open until 5 pm, free entry", "Sunset
    /// 8:52 pm". `arriving` is when he would get there, for opening hours; `evening` is
    /// today's sunset for an evening idea. Nil when the data says nothing beyond the kind.
    func dayAction(arriving arrival: Date? = nil, evening sunset: Date? = nil, calendar: Calendar = .newZealand) -> String? {
        var parts: [String] = []
        switch kind {
        case .walk:
            if let walk = walkAction { parts.append(walk) }
        case .waterfall:
            if let height = sight?.heightMeters { parts.append(Self.withArticle("\(height) m drop")) }
        default:
            break
        }
        if let arrival, let window = dayWindow(arriving: arrival, calendar: calendar) {
            if let opens = window.opensAt {
                parts.append("opens \(Format.time(opens, calendar: calendar))")
            } else if let closes = window.closesAt {
                parts.append("open until \(Format.time(closes, calendar: calendar))")
            }
        }
        if kind != .walk, sight?.fee == .free { parts.append("free entry") }
        if let sunset, isForTheView { parts.append("sunset \(Format.time(sunset, calendar: calendar))") }
        guard var line = parts.first else { return nil }
        line = line.prefix(1).uppercased() + line.dropFirst()
        return ([line] + parts.dropFirst()).joined(separator: ", ")
    }

    /// The part of the day the place can be used from `arrival`, by its hours: when it opens
    /// (nil if already open) and when it closes (nil if not today or not known). Nil when it
    /// is shut for the rest of that day, closes within the hour of arriving, or opens later
    /// with under an hour and a half before it shuts. A place without hours is always usable.
    internal func dayWindow(arriving arrival: Date, calendar: Calendar = .newZealand) -> (opensAt: Date?, closesAt: Date?)? {
        func today(_ date: Date?) -> Date? {
            date.flatMap { calendar.isDate($0, inSameDayAs: arrival) ? $0 : nil }
        }
        switch openStatus(at: arrival, calendar: calendar) {
        case .unknown, .alwaysOpen, .open(closesAt: nil):
            return (nil, nil)
        case .open(let closes?):
            if closes.timeIntervalSince(arrival) < 3_600 { return nil }
            return (nil, today(closes))
        case .closed(let opensAt):
            guard let opens = today(opensAt) else { return nil }
            switch openStatus(at: opens, calendar: calendar) {
            case .open(let closes?):
                if closes.timeIntervalSince(opens) < 5_400 { return nil }
                return (opens, today(closes))
            default:
                return (opens, nil)
            }
        }
    }

    /// For a Great Walk or multi-day tramp offered as a day out: "Walk in a little way and
    /// back. The whole track takes 3-4 days".
    var overnightAction: String {
        guard let walk = sight?.walk, let lo = walk.minDays else { return "Walk in a little way and back" }
        let days = walk.maxDays.map { $0 == lo ? "\(lo) day\(lo == 1 ? "" : "s")" : "\(lo)-\($0) days" } ?? "\(lo) days"
        return "Walk in a little way and back. The whole track takes \(days)"
    }

    /// "Walk there and back in 45 min, easy", "Walk the loop in 2 h", "Walk 1 h one way, 2 h
    /// there and back", "Start early: 5-6 h return, easy". Nil without a time or a grade.
    internal var walkAction: String? {
        guard let walk = sight?.walk else { return nil }
        let grade = walk.difficultyText?.lowercased()
        guard let duration = walk.durationSummary, walk.minMinutes != nil else {
            return grade.map { "Walking is \($0)" }
        }
        let phrase: String
        if let minutes = walkMinutesThereAndBack, minutes >= 300 {
            phrase = "Start early: \(walkTimeText ?? duration)"
        } else {
            switch walk.route {
            case .returnTrip?: phrase = "Walk there and back in \(duration)"
            case .loop?: phrase = "Walk the loop in \(duration)"
            case .oneWay?: phrase = "Walk \(walkTimeText ?? duration + " one way")"
            case nil: phrase = "Walk it in \(duration)"
            }
        }
        return grade.map { "\(phrase), \($0)" } ?? phrase
    }

    /// The first sentence of DOC's own summary when it is short enough for a poster:
    /// "Walk through mountain rainforest and past the picturesque Dawson Falls." Nil when
    /// there is none.
    var dayBlurb: String? {
        // DOC writes for walkers; other sources' notes are often for sailors or mappers.
        guard source == .doc, let summary = sight?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty else {
            return nil
        }
        let end = summary.range(of: ". ").map { summary[..<$0.lowerBound] + "." } ?? Substring(summary)
        let sentence = String(end)
        return sentence.count <= 120 && !sentence.hasSuffix("...") ? sentence : nil
    }

    /// Places people go to for the view, where the sunset time helps plan the evening.
    internal var isForTheView: Bool {
        kind == .beach || kind == .viewpoint || sight?.category == "Lighthouse"
    }

    /// The tagline for a Great Walk or multi-day tramp shown as somewhere to walk in a little
    /// way: "A 2-4 day Great Walk. Walk in a little way and back".
    var overnightTagline: String {
        let type = sight?.walk?.type?.displayName ?? "Multi-day tramp"
        let article = type == "Great Walk" ? "Great Walk" : type.lowercased()
        if let walk = sight?.walk, let lo = walk.minDays {
            let days = walk.maxDays.map { $0 == lo ? "\(lo) day" : "\(lo)-\($0) day" } ?? "\(lo) day"
            return "A \(days) \(article). Walk in a little way and back"
        }
        return "\(Self.withArticle(article)). Walk in a little way and back"
    }

    /// What a camp is and costs, in the data's own terms, for a sleep step: "Free,
    /// self-contained only", "DOC campsite, $15 a night", "Holiday park, paid", "NZMCA park,
    /// members only", "Freedom camping". Never says camping is permitted.
    var campPhrase: String {
        guard let camp else { return PlaceKind.camp.displayName }
        var parts: [String] = []
        switch camp.type {
        case .nzmca:
            parts.append("NZMCA park, members only")
        case .freedom:
            if camp.fee == .free {
                parts.append("Free")
            } else {
                parts.append(camp.venue?.displayName ?? CampType.freedom.displayName)
            }
        case .doc, .holidayPark, .other:
            parts.append(camp.displayName)
        }
        if camp.type != .nzmca && !(camp.type == .freedom && camp.fee == .free) {
            switch camp.fee {
            case .free: parts.append("free")
            case .paid: parts.append(camp.nightlyPrice.map { "\($0) a night" } ?? "paid")
            case .unknown: break
            }
        }
        if camp.selfContainedOnly == true { parts.append("self-contained only") }
        return parts.joined(separator: ", ")
    }

    /// A camp's line under its poster title, where the kind label already says what it is:
    /// "Free, toilets and drinking water", "$15 a night, showers", "Members only",
    /// "Free, self-contained only". Falls back to `campPhrase`.
    var tonightTagline: String {
        guard let camp else { return campPhrase }
        var parts: [String] = []
        if camp.type == .nzmca {
            parts.append("Members only")
        } else {
            switch camp.fee {
            case .free: parts.append("Free")
            case .paid: parts.append(camp.nightlyPrice.map { "\($0) a night" } ?? "Paid")
            case .unknown: break
            }
        }
        if camp.selfContainedOnly == true { parts.append("self-contained only") }
        let amenities: [(Facility, String)] = [
            (.toilets, "toilets"), (.drinkingWater, "drinking water"), (.hotShowers, "hot showers"), (.showers, "showers"),
        ]
        var listed: [String] = []
        for (facility, word) in amenities where facilities.contains(facility) && listed.count < 2 {
            if word == "showers" && listed.contains("hot showers") { continue }
            listed.append(word)
        }
        if !listed.isEmpty { parts.append(listed.joined(separator: " and ")) }
        guard let first = parts.first else { return campPhrase }
        parts[0] = first.prefix(1).uppercased() + first.dropFirst()
        return parts.joined(separator: ", ")
    }

    // MARK: Pieces

    /// " near Taupō", or nothing when the place has no locality or its name already says it.
    internal var nearText: String {
        guard let locality, !locality.isEmpty else { return "" }
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        if fold(name).contains(fold(locality)) { return "" }
        return " near \(locality)"
    }

    internal var walkTagline: String {
        guard let walk = sight?.walk else { return "A walk" }
        let grade = walk.difficultyText.map { ", \($0.lowercased())" } ?? ""
        guard let duration = walk.durationSummary, walk.minMinutes != nil else {
            return "A walk" + grade
        }
        if let minutes = walkMinutesThereAndBack, minutes >= 300 {
            return "A big day out: \(walkTimeText ?? duration)" + grade
        }
        let phrase: String = switch walk.route {
        case .oneWay?: "\(duration) walk one way"
        case .returnTrip?: "\(duration) return walk"
        case .loop?: "\(duration) loop walk"
        case nil: "\(duration) walk"
        }
        return Self.withArticle(phrase) + grade
    }

    /// A category as a phrase: "A museum", "An arts centre", "Glowworms", "Wildlife".
    internal static func categoryPhrase(_ category: String) -> String {
        switch category {
        case "Glowworms": "Glowworms"
        case "Wildlife": "Wildlife"
        case "Hot pools": "Hot pools"
        default: withArticle(lowercasedCategory(category))
        }
    }

    /// Categories that start with a proper noun keep their capital.
    internal static func lowercasedCategory(_ category: String) -> String {
        if category.hasPrefix("Māori") { return category }
        return category.prefix(1).lowercased() + category.dropFirst()
    }

    /// "A museum", "An 8 min walk", "An old ...": the indefinite article by sound.
    internal static func withArticle(_ phrase: String) -> String {
        let lower = phrase.lowercased()
        let vowelSound = lower.first.map { "aeiou".contains($0) } ?? false
        let eightish = lower.hasPrefix("8") || lower.hasPrefix("11 ") || lower.hasPrefix("18 ")
            || lower.hasPrefix("11-") || lower.hasPrefix("18-")
        return (vowelSound || eightish ? "An " : "A ") + phrase
    }
}
