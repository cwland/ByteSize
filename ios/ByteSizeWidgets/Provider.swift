import ByteSizeKit
import Foundation
import WidgetKit

/// One moment of every ByteSize widget: today's figures (fresh, the saved ones, or signed out) in the account's zone.
struct TodayEntry: TimelineEntry {
    let date: Date
    let state: TodayWidgetState
    let timeZone: TimeZone
}

/// Loads `/api/stats/today` through the shared login (Task 3's `loadTodayWidget`): an entry now and one at the next
/// midnight in the account's time zone, and a fresh load 30 minutes on or at that midnight, whichever is first, so a
/// new day loads promptly.
struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { WidgetSamples.entry() }

    /// The gallery (`isPreview`) shows the mockup's numbers; anywhere else, the current account's saved numbers (as
    /// stale) or the sign-in text, never the sample and never another person's figures.
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        if context.isPreview { return completion(WidgetSamples.entry()) }
        completion(TodayEntry(date: Date(), state: savedTodayWidget(), timeZone: SharedStore.accountTimeZone()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let done = Completion(completion)
        Task {
            let now = Date()
            let zone = SharedStore.accountTimeZone()
            let state = await loadTodayWidget(api: SharedStore.widgetAPI(), now: now)
            done.call(Self.timeline(state: state, now: now, timeZone: zone))
        }
    }

    static func timeline(state: TodayWidgetState, now: Date, timeZone: TimeZone) -> Timeline<TodayEntry> {
        let (midnight, retry) = nextRefreshDates(now: now, timeZone: timeZone)
        // A safety net if the system delays the reload: at midnight today's figures become yesterday's, so show them as
        // the saved ones ("as of Fri 8:50"), never as the new day's.
        let atMidnight: TodayWidgetState = if case .fresh(let s) = state { .stale(s, asOf: now) } else { state }
        return Timeline(entries: [TodayEntry(date: now, state: state, timeZone: timeZone),
                                  TodayEntry(date: midnight, state: atMidnight, timeZone: timeZone)],
                        policy: .after(min(midnight, retry)))
    }
}

/// WidgetKit's completion handler isn't Sendable; it is called once, from the load's task.
private struct Completion<T>: @unchecked Sendable {
    let call: (T) -> Void
    init(_ call: @escaping (T) -> Void) { self.call = call }
}

/// The mockup's numbers (today: 1,240 eaten of 1,500–2,000, protein 92 of 110 g, fiber 18 of 30 g, water 48 of
/// 80 oz, shot in 2 days) and the other states, for the gallery, placeholder and previews.
enum WidgetSamples {
    static let zone = TimeZone.current

    static func stats(eaten: Double = 1240, min: Double? = 1500, max: Double? = 2000, status: String? = "below",
                      toGo: Double = 260, over: Double = 0, protein: Double = 92, shot: Bool = true) -> TodayStats {
        func num(_ v: Double?) -> String { v.map { "\($0)" } ?? "null" }
        let json = """
        {"day":"\(day(0))","asOf":"2026-12-19T15:50:00.000Z","units":"imperial",
         "calories":{"eaten":\(eaten),"min":\(num(min)),"max":\(num(max)),"status":\(status.map { "\"\($0)\"" } ?? "null"),
                     "toGo":\(toGo),"over":\(over)},
         "protein_g":{"value":\(protein),"min":110,"max":null},"fiber_g":{"value":18,"min":30,"max":null},
         "water_ml":{"value":1420,"min":2366,"max":null},
         "nextShot":\(shot ? "{\"day\":\"\(day(2))\",\"inDays\":2}" : "null")}
        """
        // The JSON above is fixed and always decodes.
        return try! JSONDecoder().decode(TodayStats.self, from: Data(json.utf8))
    }

    /// Today (plus `offset` days) in `zone`, so the sample's day and its shot two days on stay current
    static func day(_ offset: Int) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let d = cal.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static let mockup = stats()
    static let inRange = stats(eaten: 1640, status: "in", toGo: 0, protein: 116)
    static let over = stats(eaten: 2120, status: "above", toGo: 0, over: 120)
    static let noPlan = stats(min: nil, max: nil, status: nil, toGo: 0, shot: false)

    /// 8:50 this morning (the "as of 8:50" sample)
    static var eightFifty: Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.date(bySettingHour: 8, minute: 50, second: 0, of: Date()) ?? Date()
    }

    static func entry(_ state: TodayWidgetState = .fresh(mockup), at date: Date = Date()) -> TodayEntry {
        TodayEntry(date: date, state: state, timeZone: zone)
    }

    /// mockup, in range, over, no plan, stale ("as of 8:50"), signed out
    static var all: [(name: String, entry: TodayEntry)] {
        let later = eightFifty.addingTimeInterval(3 * 3600)
        return [("mockup", entry(.fresh(mockup))), ("in-range", entry(.fresh(inRange))), ("over", entry(.fresh(over))),
                ("no-plan", entry(.fresh(noPlan))), ("stale", entry(.stale(mockup, asOf: eightFifty), at: later)),
                ("signed-out", entry(.signedOut))]
    }
}
