import Foundation

enum AgentAccountQualifier {
    private static let standard = "default"

    static func text(
        for home: AgentAccountHome,
        among twins: [AgentAccountHome],
        besides name: String,
        locale: Locale,
        timeZone: TimeZone
    ) -> String {
        if home.isDefault { return standard }
        let taken = twins
            .filter { $0.id != home.id }
            .flatMap { candidates(for: $0, besides: name, locale: locale, timeZone: timeZone) }
            .map { $0.lowercased() }
        let own = candidates(for: home, besides: name, locale: locale, timeZone: timeZone)
            .first { !taken.contains($0.lowercased()) }
        return own ?? String((twins.firstIndex { $0.id == home.id } ?? 0) + 1)
    }

    private static func candidates(
        for home: AgentAccountHome,
        besides name: String,
        locale: Locale,
        timeZone: TimeZone
    ) -> [String] {
        if home.isDefault { return [standard] }
        let typed = AgentAccountNames.name(of: home)
        let days = home.createdAt.map { created in
            [Date.FormatStyle.TimeStyle.omitted, .shortened].map { time in
                "created " + created.formatted(
                    Date.FormatStyle(date: .abbreviated, time: time, locale: locale, timeZone: timeZone)
                )
            }
        }
        return (typed == name ? [] : [typed]) + (days ?? [])
    }
}
