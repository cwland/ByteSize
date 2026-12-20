import Foundation

// The Home Screen / Lock Screen widgets' data (1.0.0): what the timeline provider shows and the words it uses.

public enum TodayWidgetState: Equatable, Sendable {
    case fresh(TodayStats)
    /// The last good numbers, with when they were fetched ("as of 8:50")
    case stale(TodayStats, asOf: Date)
    case signedOut
}

/// Fetches today's figures. `api` nil (no token or server, or the Keychain unreadable before first unlock) and a failed
/// call both fall back to the saved snapshot, but only one that belongs to the account the group holds now; otherwise
/// the widget asks to sign in, never showing another person's numbers.
public func loadTodayWidget(api: APIClient?, now: Date, defaults: UserDefaults = SharedStore.defaults) async -> TodayWidgetState {
    func saved() -> TodayWidgetState { savedTodayWidget(defaults: defaults) }
    guard let api else { return saved() }
    // Whose numbers these will be: the account in the group when the fetch starts
    guard let account = SharedStore.account(in: defaults) else { return .signedOut }
    do {
        let stats = try await api.send(StatsAPI.today())
        // The app signed out or switched account while the request was out: these aren't that person's numbers.
        guard SharedStore.account(in: defaults) == account else { return .signedOut }
        SharedStore.saveSnapshot(stats, at: now, account: account, in: defaults)
        return .fresh(stats)
    } catch APIError.unauthorized {
        // The login is gone (revoked, expired). The app owns sign-out and the rest of the group; the widget drops this
        // account's snapshot so a later network failure can't show the revoked login's numbers (but never a newer
        // account's, if the app switched while the request was out).
        if SharedStore.account(in: defaults) == account { SharedStore.clearSnapshot(in: defaults) }
        return .signedOut
    } catch {
        return saved()
    }
}

/// The saved snapshot as stale numbers, but only if it belongs to the account the group holds now; otherwise signed out
/// (never another person's numbers). No network: the widget gallery's quick snapshot uses it.
public func savedTodayWidget(defaults: UserDefaults = SharedStore.defaults) -> TodayWidgetState {
    guard let account = SharedStore.account(in: defaults),
          SharedStore.snapshotAccount(in: defaults) == account,
          let (stats, at) = SharedStore.snapshot(in: defaults) else { return .signedOut }
    return .stale(stats, asOf: at)
}

/// The next midnight in the account's time zone, and when to try again after a failure (30 minutes on).
public func nextRefreshDates(now: Date, timeZone: TimeZone) -> (midnight: Date, retry: Date) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let midnight = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime)
        ?? now.addingTimeInterval(24 * 3600)
    return (midnight, now.addingTimeInterval(30 * 60))
}

// MARK: - Words

/// The big number and the small word under it: "260" "to go" / "In range" / "120" "over" / "1,240" "eaten · no plan".
/// Uses the server's status, toGo and over rather than working them out again.
public func caloriesHeadline(_ s: TodayStats) -> (big: String, small: String) {
    let c = s.calories
    if c.min == nil && c.max == nil { return (groupedText(c.eaten), "eaten · no plan") }
    if c.status == .above || (c.status == nil && c.over > 0) { return (groupedText(c.over), "over") }
    if c.status == .within { return ("In range", "") }
    if c.toGo > 0 { return (groupedText(c.toGo), "to go") }
    return ("In range", "")
}

/// "1,240 eaten of 1,500+"; "1,240 eaten" without a plan.
public func eatenOfText(_ s: TodayStats) -> String {
    let eaten = "\(groupedText(s.calories.eaten)) eaten"
    guard let min = s.calories.min else { return eaten }
    return "\(eaten) of \(groupedText(min))+"
}

/// "92 of 110 g"; "92 g" without a goal.
public func gramsOfText(_ g: StatsGauge) -> String {
    guard let min = g.min else { return "\(groupedText(g.value)) g" }
    return "\(groupedText(g.value)) of \(groupedText(min)) g"
}

private func posixFormatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = format
    return f
}

/// "as of 8:50"; "as of Fri 8:50" when `date` isn't `now`'s day in `timeZone` (the account's, never the phone's).
public func asOfText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let time = posixFormatter("h:mm", timeZone).string(from: date)
    guard !cal.isDate(date, inSameDayAs: now) else { return "as of " + time }
    return "as of \(posixFormatter("EEE", timeZone).string(from: date)) " + time
}

/// "8:50", or "Fri" when `date` isn't `now`'s day in `timeZone`: the short "as of" for the Lock Screen gauges.
public func asOfShortText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let format = cal.isDate(date, inSameDayAs: now) ? "h:mm" : "EEE"
    return posixFormatter(format, timeZone).string(from: date)
}

/// "Shot due Mon · 2 days" / "Shot due Tue · 1 day" / "Shot due today" / "Shot overdue"; nil without a next shot.
/// The days are counted from `now`'s day in `timeZone` (the account's) to the shot day, so a timeline entry at
/// midnight counts down without a new fetch; the server's `inDays` is used only if the day can't be read.
public func shotLine(_ shot: TodayStats.NextShot?, now: Date, timeZone: TimeZone) -> String? {
    guard let shot else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let date = posixFormatter("yyyy-MM-dd", timeZone).date(from: shot.day)
    let inDays = date.flatMap { cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: $0)).day }
        ?? shot.inDays
    if inDays < 0 { return "Shot overdue" }
    if inDays == 0 { return "Shot due today" }
    let days = "\(inDays) day" + (inDays == 1 ? "" : "s")
    guard let date else { return "Shot due in \(days)" }
    return "Shot due \(posixFormatter("EEE", timeZone).string(from: date)) · \(days)"
}
