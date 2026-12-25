import Foundation

/// Reads the numbers off two pages of the website: the truck yard (/gate, /storekeeper) and today's sacks (/dashboard).
/// Nil when a page does not hold them, so a changed page never becomes a wrong number.
enum Reader {
    struct Truck: Codable, Hashable {
        var entry: String
        var plate: String
        var state: String
        var purpose: String
        var arrived: Date?
    }

    struct Yard: Codable, Hashable {
        var inside, waiting, working, ready, arrivals, departures: Int
        /// Longest in the yard first; visitors left out.
        var trucks: [Truck]
    }

    struct Sacks: Codable, Hashable { var received, released, stock: Int }

    static func yard(_ html: String) -> Yard? {
        guard let section = first(html, #"<section class="panel gate-yard".*?</section>"#, 0),
              let line = first(section, #"class="yard-totals">(.*?)</div>"#) else { return nil }
        let totals = matches(line, #"<strong>(.*?)</strong>"#).compactMap { number($0[1]) }
        var groups: [String: Int] = [:]
        for m in matches(section, #"[?&;]yard=([a-z]+)"[^>]*>.*?<strong>(.*?)</strong>"#) { groups[m[1]] = number(m[2]) }
        guard totals.count >= 3, let waiting = groups["waiting"], let working = groups["working"], let ready = groups["ready"] else { return nil }
        let body = first(section, #"<tbody>(.*?)</tbody>"#) ?? ""
        let trucks = matches(body, #"<tr.*?</tr>"#).compactMap { truck($0[0]) }
            .filter { !["Visit only", "ভিজিট"].contains(where: $0.purpose.contains) }
        return Yard(inside: totals[0], waiting: waiting, working: working, ready: ready, arrivals: totals[1], departures: totals[2],
                    trucks: trucks.sorted { ($0.arrived ?? .distantFuture) < ($1.arrived ?? .distantFuture) })
    }

    static func sacks(_ html: String) -> Sacks? {
        guard let stock = first(html, #"class="dash-kpi-value">(.*?)<small>"#).flatMap(number),
              let received = first(html, #"dash-today-icon is-in">.*?<strong>(.*?)</strong>"#).flatMap(number),
              let released = first(html, #"dash-today-icon is-out">.*?<strong>(.*?)</strong>"#).flatMap(number) else { return nil }
        return Sacks(received: received, released: released, stock: stock)
    }

    private static func truck(_ row: String) -> Truck? {
        func cell(_ name: String) -> (String, String)? {
            guard let html = first(row, #"<td[^>]*data-column="\#(name)"[^>]*>(.*?)</td>"#) else { return nil }
            let small = first(html, #"<span class="cell-secondary">(.*?)</span>"#) ?? ""
            return (plain(html.replacingOccurrences(of: #"<span class="cell-secondary">.*?</span>"#, with: "", options: .regularExpression)), plain(small))
        }
        guard let vehicle = cell("vehicle"), let state = cell("state"), let arrival = cell("arrival") else { return nil }
        let entry = ascii(vehicle.1.components(separatedBy: " · ").first ?? "")
        return entry.isEmpty ? nil : Truck(entry: entry, plate: vehicle.0, state: state.0, purpose: state.1, arrived: date(arrival.0, arrival.1))
    }

    private static func date(_ day: String, _ time: String) -> Date? {
        guard let d = first(ascii(day), #"(\d{4}-\d{2}-\d{2})"#), let t = matches(ascii(time), #"(\d{1,2}):(\d{2})"#).first,
              var hour = Int(t[1]), let minute = Int(t[2]) else { return nil }
        let after = time.contains("PM") || time.contains("অপরাহ্ণ")
        if after || time.contains("AM") || time.contains("পূর্বাহ্ণ") { hour = hour % 12 + (after ? 12 : 0) }
        let parts = d.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Dhaka")!
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute))
    }

    static func number(_ text: String) -> Int? {
        let digits = ascii(plain(text)).replacingOccurrences(of: ",", with: "")
        return Int(digits.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func ascii(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { (0x09E6...0x09EF).contains($0.value) ? Unicode.Scalar($0.value - 0x09E6 + 48)! : $0 }))
    }

    private static func plain(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&quot;", "\""), ("&#039;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func first(_ text: String, _ pattern: String, _ group: Int = 1) -> String? { matches(text, pattern).first.map { $0[group] } }

    private static func matches(_ text: String, _ pattern: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
            (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }
}
