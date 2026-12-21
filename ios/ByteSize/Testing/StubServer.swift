#if DEBUG
import ByteSizeKit
import Foundation

/// A pretend ByteSize server for UI tests (launch argument -UITestStubServer). Debug builds only.
/// Username "alex" with password "pw" signs in. Today has 1138 calories logged (362 to go of 1500–2000)
/// and 500 ml of water; the log can be edited, moved, deleted and restored in memory.
/// Logging (round 3): search finds "Banana" (also barcode 0012345678905; any other barcode is unknown),
/// "2 eggs and toast" is estimated as Egg ×2 and Toast, and a photo is read as that same plate.
final class StubServer: URLProtocol, @unchecked Sendable {
    static let launchArgument = "-UITestStubServer"

    static var isOn: Bool { CommandLine.arguments.contains(launchArgument) }

    /// With -UITestSignedIn too, launch already signed in as "alex" (a saved login), so tests that open a link or a
    /// screen directly skip the sign-in form.
    static var startsSignedIn: Bool { CommandLine.arguments.contains("-UITestSignedIn") }

    /// With -UITestStubOldServer too, the stub is a 0.27.0 server: the chart widgets' routes answer 404 and the
    /// after-injection view comes without the side effects and next shot the Shot cycle card needs. (0.27.0's weekly
    /// trends already had status, so Eating vs the scale works there.)
    static let oldServerArgument = "-UITestStubOldServer"
    static var isOldServer: Bool { CommandLine.arguments.contains(oldServerArgument) }

    static var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        return URLSession(configuration: config)
    }

    /// Fresh, throwaway settings for each test run.
    static var defaults: UserDefaults {
        let name = "com.cwland.bytesize.uitests"
        UserDefaults().removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name)!
    }

    private static func user(units: String = "imperial") -> String {
        #"{"id":1,"username":"alex","displayName":"Alex","email":"alex@example.com","isAdmin":true,"theme":"avocado","colorMode":"dark","units":"\#(units)"}"#
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let raw = bodyData()
        let json = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
        let (status, body) = Self.data.answer(request, body: json, raw: String(decoding: raw, as: UTF8.self))
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: status == 204 ? [:] : ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func bodyData() -> Data {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
        }
        return data
    }

    // MARK: - The pretend data

    static let data = StubData()

    final class StubData: @unchecked Sendable {
        struct Entry {
            var id: Int
            var day: String
            var meal: String
            var name: String
            var brand: String?
            var icon: String
            var unit: String
            var quantity: Double
            var fraction: Double
            var serving: String
            var perUnit: [String: Double] // nutrients for 1 × serving (or 1 ml of water)
            var source: String
            var ai = false
            var ref: String? = nil // the food it came from ("cache:50"); nil for AI estimates and water

            var nutrients: [String: Double] { perUnit.mapValues { $0 * quantity * fraction } }

            var json: [String: Any] {
                [
                    "id": id, "day": day, "meal": meal, "name": name, "brand": brand as Any, "icon": icon, "servingIndex": 0,
                    "unit": unit, "quantity": quantity, "fraction": fraction,
                    "servings": [unit == "ml" ? ["label": "1 ml", "ml": 1] : ["label": serving]],
                    "nutrients": nutrients, "aiEstimated": ai, "source": source, "sourceRef": ref as Any,
                ]
            }
        }

        private let lock = NSLock()
        private var entries: [Entry]
        private var trash: [Int: Entry] = [:]
        private var nextId = 100
        private var layout: [String]?
        /// Brands marked as restaurants (long-press › Treat … as a restaurant)
        private var restaurants: Set<String> = []
        /// Profile › Settings: the account's units and /api/settings/me, kept as the phone saves them
        private var units = "imperial"
        private var settings: [String: Any] = [
            "mealWindows": ["breakfast": "10:30", "lunch": "14:30", "snacks": "17:00", "dinner": "21:00"],
            "waterButtonsMl": [237, 473], "weekStart": 0, "dateFormat": "weekday-long-month-short", "glp1On": true, "combineSameFood": true,
        ]
        /// GLP-1 shots, newest first (Today polish: the Log shot sheet), and the current dose.
        private var shotLog: [(day: String, dose: Double, unit: String, site: String, note: String?)] = [("2026-11-13", 5, "mg", "abdomen_left", nil)]
        private var currentDose: Double = 5
        /// Bookmarked foods, newest first ("cache:42").
        private var favoriteRefs: [String] = []
        /// I4: weigh-ins (oldest first), kept as the Goals tab logs and deletes them.
        /// Source: "health", "manual" or nil (unknown). Day −12 is no change from −14; day −9 is a gain.
        private var weighIns: [(day: String, kg: Double, source: String?)] = [
            (StubData.offset(-60), 88.0, nil), (StubData.offset(-30), 86.0, "manual"), (StubData.offset(-21), 85.2, "health"),
            (StubData.offset(-14), 84.4, "health"), (StubData.offset(-12), 84.4, "health"), (StubData.offset(-9), 84.9, "manual"),
            (StubData.offset(-7), 83.5, "health"), (StubData.offset(-1), 82.28, "health"),
        ]

        /// I4: My Foods — (id, name, icon, foodKind, calories per serving, serving label).
        static let seedFoods: [MyFood] = [
            (201, "Oat bars", "🍪", "custom", 190, "1 bar"),
            (202, "Banana (mine)", "🍌", "override", 100, "1 medium"),
            (203, "Chili", "🍲", "recipe", 410, "1 bowl"),
            (204, "Usual breakfast", "🍳", "quick_meal", 229, "1 meal"),
        ]
        /// R2: My Foods as edited and deleted in this run.
        private var myFoods = StubData.seedFoods
        /// Usual breakfast's foods (indexes into breakfastItems): a saved change drops the deleted ones.
        private var breakfastLeft = [0, 1, 2]
        /// Cups of beans in the Chili recipe (203): an edit's amount sticks, and the recipe's calories follow (CR-1).
        private var chiliBeans = 2.0
        private var nextFoodId = 500
        /// Barcodes given to a food saved in the app (Create custom food): code → the food's JSON.
        private var customBarcodes: [String: String] = [:]
        /// The quick meal's items: (name, icon, calories per serving, quantity).
        static let breakfastItems: [(name: String, icon: String, calories: Double, quantity: Double)] = [("Eggs", "🥚", 72, 2), ("Toast", "🍞", 80, 1), ("Coffee", "☕️", 5, 1)]

        typealias MyFood = (id: Int, name: String, icon: String, kind: String, calories: Double, serving: String)

        private static func myFoodJSON(_ f: MyFood) -> String {
            #"{"kind":"user_food","id":\#(f.id),"name":"\#(f.name)","brand":null,"icon":"\#(f.icon)","barcode":null,"servings":[{"label":"\#(f.serving)","grams":100}],"nutrients":{"calories":\#(f.calories)},"aiFields":[],"imageUrl":null,"override":\#(f.kind == "override"),"source":"mine","foodKind":"\#(f.kind)"}"#
        }

        static func offset(_ days: Int) -> String { day(Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()) }

        private func weightJSON() -> String {
            let list = weighIns.map { json(["day": $0.day, "weightKg": $0.kg, "trendKg": $0.kg + 0.3, "note": NSNull(), "source": $0.source.map { $0 as Any } ?? NSNull()]) }
            let first = weighIns.first.map { json(["day": $0.day, "weightKg": $0.kg]) } ?? "null"
            let last = weighIns.last.map { json(["day": $0.day, "weightKg": $0.kg]) } ?? "null"
            // Lost by the scale (first − latest weigh-in) and by the trend (the stub's trend sits 0.3 kg above)
            let lost = (weighIns.first?.kg).flatMap { f in weighIns.last.map { f - $0.kg } }
            let lostTrend = lost.map { $0 - 0.3 }
            return #"{"weighIns":[\#(list.joined(separator: ","))],"start":\#(first),"latest":\#(last),"trendKg":\#(weighIns.last.map { "\($0.kg + 0.3)" } ?? "null"),"goalKg":75,"lostKg":\#(lost.map { "\($0)" } ?? "null"),"lostTrendKg":\#(lostTrend.map { "\($0)" } ?? "null"),"goalDate":{"status":"ok","date":"2027-04-22","earliest":"2027-04-12","latest":"2027-05-03"}}"#
        }

        private static var goalsJSON: String {
            let week = #"{"start":"\#(offset(-2))","end":"\#(offset(4))","value":3,"target":5,"status":"open"}"#
            return #"{"active":[{"id":1,"type":"protein_days","name":"Protein most days","target":5,"period":"week","measure":null,"start":"\#(offset(-20))","end":"\#(offset(15))","progress":{"state":"active","current":\#(week),"hit":2,"done":2,"of":5,"needed":4,"startKg":null}},{"id":2,"type":"weight_by_date","name":"Down to 165","target":75,"period":"stretch","measure":null,"start":"\#(offset(-60))","end":"\#(offset(40))","progress":{"state":"active","current":null,"hit":0,"done":0,"of":1,"needed":1,"startKg":88.3}}],"past":[]}"#
        }

        static let caloriesWeek = #"{"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","compareThrough":"2026-12-04", "range":{"min":1500,"max":2000}, "thisWeek":[ {"day":"2026-11-30","logged":true,"total":1160,"status":"below","byMeal":{"breakfast":320,"lunch":180,"dinner":520,"snacks":140},"rangeMin":1500,"rangeMax":2000}, {"day":"2026-12-01","logged":true,"total":1410,"status":"below","byMeal":{"breakfast":290,"lunch":210,"dinner":820,"snacks":90},"rangeMin":1500,"rangeMax":2000}, {"day":"2026-12-02","logged":true,"total":1740,"status":"in","byMeal":{"breakfast":340,"lunch":460,"dinner":560,"snacks":380},"rangeMin":1500,"rangeMax":2000}, {"day":"2026-12-03","logged":true,"total":2130,"status":"above","byMeal":{"breakfast":300,"lunch":520,"dinner":1060,"snacks":250},"rangeMin":1500,"rangeMax":2000}, {"day":"2026-12-04","logged":true,"total":1680,"status":"in","byMeal":{"breakfast":310,"lunch":640,"dinner":610,"snacks":120},"rangeMin":1500,"rangeMax":2000}, {"day":"2026-12-05","logged":false,"total":0,"status":null,"byMeal":{"breakfast":0,"lunch":0,"dinner":0,"snacks":0},"rangeMin":null,"rangeMax":null}, {"day":"2026-12-06","logged":false,"total":0,"status":null,"byMeal":{"breakfast":0,"lunch":0,"dinner":0,"snacks":0},"rangeMin":null,"rangeMax":null}], "lastWeek":[{"day":"2026-11-23","logged":true,"total":1620},{"day":"2026-11-24","logged":true,"total":1880},{"day":"2026-11-25","logged":true,"total":1950},{"day":"2026-11-26","logged":true,"total":1540},{"day":"2026-11-27","logged":true,"total":2240},{"day":"2026-11-28","logged":true,"total":1720},{"day":"2026-11-29","logged":true,"total":2310}], "summary":{"total":8120,"avgPerLoggedDay":1624,"loggedDays":5,"thisWeekToDate":8120,"lastWeekToDate":9230,"diff":-1110, "daysUnder":2,"daysInRange":2,"daysOver":1,"lastWeekAvg":1846, "meals":[{"meal":"breakfast","total":1560,"avgPerLoggedDay":312,"share":19},{"meal":"lunch","total":2010,"avgPerLoggedDay":402,"share":25}, {"meal":"dinner","total":3570,"avgPerLoggedDay":714,"share":44},{"meal":"snacks","total":980,"avgPerLoggedDay":196,"share":12}]}}"#
        static var today: String { day(Date()) }
        static var yesterday: String { day(Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()) }

        private static func day(_ date: Date) -> String {
            let p = Calendar.current.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
        }

        init() {
            let d = Self.today
            entries = [
                Entry(id: 11, day: d, meal: "breakfast", name: "Greek yogurt", brand: "Fage", icon: "🥣", unit: "serving", quantity: 2, fraction: 1, serving: "1 cup", perUnit: ["calories": 130, "protein_g": 18, "carbs_g": 6, "fat_g": 0], source: "cache"),
                Entry(id: 12, day: d, meal: "lunch", name: "Turkey sandwich", brand: nil, icon: "🥪", unit: "serving", quantity: 1, fraction: 1, serving: "1 sandwich", perUnit: ["calories": 520, "protein_g": 35, "carbs_g": 48, "fat_g": 18, "fiber_g": 6], source: "user_food"),
                Entry(id: 13, day: d, meal: "snacks", name: "Protein bar", brand: "Quest", icon: "🍫", unit: "serving", quantity: 1, fraction: 1, serving: "1 bar", perUnit: ["calories": 358, "protein_g": 30, "carbs_g": 22, "fat_g": 12, "fiber_g": 14], source: "cache"),
                Entry(id: 14, day: d, meal: "supplements", name: "Water", brand: nil, icon: "💧", unit: "ml", quantity: 500, fraction: 1, serving: "1 ml", perUnit: ["water_ml": 1], source: "water"),
                // L2: yesterday's dinner, for Same as yesterday (a food, and an AI estimate with no food behind it)
                Entry(id: 15, day: Self.yesterday, meal: "dinner", name: "Pasta", brand: nil, icon: "🍝", unit: "serving", quantity: 1, fraction: 1, serving: "1 cup", perUnit: ["calories": 220, "carbs_g": 43], source: "cache", ref: "cache:50"),
                Entry(id: 17, day: Self.yesterday, meal: "lunch", name: "Broken bar", brand: nil, icon: "🍫", unit: "serving", quantity: 1, fraction: 1, serving: "1 bar", perUnit: ["calories": 200], source: "ai", ai: true),
                Entry(id: 16, day: Self.yesterday, meal: "dinner", name: "Plate estimate", brand: nil, icon: "🍽️", unit: "serving", quantity: 1, fraction: 1, serving: "1 plate", perUnit: ["calories": 450], source: "ai", ai: true),
            ]
        }

        static let myProteinBar = #"{"kind":"user_food","id":777,"name":"My protein bar","brand":"Acme","icon":"🍫","barcode":"0099900000001","servings":[{"label":"1 bar","grams":60}],"nutrients":{"calories":190},"aiFields":[],"imageUrl":null,"override":false,"source":"mine","foodKind":"custom"}"#
        static let banana = #"{"kind":"cache","id":41,"name":"Banana","brand":null,"icon":"🍌","barcode":"0012345678905","servings":[{"label":"1 medium","grams":118},{"label":"100 g","grams":100}],"nutrients":{"calories":105,"protein_g":1.3,"carbs_g":27,"fiber_g":3.1},"aiFields":[],"imageUrl":null,"override":false,"source":"usda","foodKind":"custom"}"#
        static let cappuccino = #"{"kind":"cache","id":901,"name":"Cappuccino mix","brand":"Hills Bros.","icon":"☕️","barcode":"0018400312944","servings":[{"label":"3 tbsp","grams":18}],"nutrients":{"calories":78},"aiFields":[],"imageUrl":null,"override":false,"source":"usda","foodKind":"custom"}"#
        static let hillsBros = #"{"kind":"cache","id":902,"name":"Hills bros","brand":"Hills Bros.","icon":"☕️","barcode":"0018400312944","servings":[{"label":"100 g","grams":100}],"nutrients":{"calories":417},"aiFields":[],"imageUrl":null,"override":false,"source":"off","foodKind":"custom"}"#
        static let prunes = #"{"kind":"cache","id":42,"name":"Prunes","brand":null,"icon":"🍇","barcode":null,"servings":[{"label":"5 prunes","grams":40},{"label":"1 prune","grams":8,"derived":true}],"nutrients":{"calories":150,"fiber_g":3},"aiFields":[],"imageUrl":null,"override":false,"source":"usda","foodKind":"custom"}"#
        static let pasta = #"{"kind":"cache","id":50,"name":"Pasta","brand":null,"icon":"🍝","barcode":null,"servings":[{"label":"1 cup","grams":140}],"nutrients":{"calories":220,"carbs_g":43},"aiFields":[],"imageUrl":null,"override":false,"source":"usda","foodKind":"custom","last":{"servingIndex":0,"unit":"serving","quantity":1,"fraction":1}}"#
        /// Only in Basic, which is off by default: shows once its chip is turned on.
        static let bananaChips = #"{"kind":"cache","id":43,"name":"Banana chips","brand":null,"icon":"🍌","barcode":null,"servings":[{"label":"1 oz","grams":28}],"nutrients":{"calories":147},"aiFields":[],"imageUrl":null,"override":false,"source":"basic","foodKind":"custom"}"#
        private static func food(_ ref: String) -> String? {
            ["cache:41": banana, "cache:42": prunes, "cache:50": pasta][ref]
        }
        static let egg = #"{"food":{"name":"Egg","brand":null,"category":"eggs","icon":"🥚","barcode":null,"servings":[{"label":"1 large egg","grams":50}],"nutrients":{"calories":72,"protein_g":6.3,"fat_g":4.8},"aiFields":["calories","protein_g","fat_g"],"source":"ai"},"servingIndex":0,"quantity":2}"#
        static let fajita = #"{"food":{"name":"Fajita veggies","brand":null,"category":"vegetables","icon":"🫑","barcode":null,"servings":[{"label":"½ cup","grams":70}],"nutrients":{"calories":20},"aiFields":["calories"],"source":"ai"},"servingIndex":0,"quantity":1}"#
        static let toast = #"{"food":{"name":"Toast","brand":null,"category":"bread","icon":"🍞","barcode":null,"servings":[{"label":"1 slice","grams":30}],"nutrients":{"calories":80,"carbs_g":15,"protein_g":3},"aiFields":["calories","carbs_g","protein_g"],"source":"ai"},"servingIndex":0,"quantity":1}"#

        // MARK: 0.28.0 chart widgets
        // The mockup's week shape, whatever today is: six days up to today (today is the sixth) and one empty day after.

        private static var chartWeek: [String] { (-5...1).map { offset($0) } }
        private static let nutrientTable: [String: (min: Double, max: Double, more: Bool, vals: [Double])] = [
            "calories": (1500, 2000, false, [1680, 1450, 1910, 2120, 1760, 1240]),
            "protein_g": (110, 130, true, [124, 98, 131, 115, 108, 72]),
            "fiber_g": (25, 35, true, [28, 19, 31, 24, 37, 14]),
            "carbs_g": (127, 226, false, [150, 180, 120, 210, 240, 90]),
            "fat_g": (54, 79, false, [60, 70, 50, 85, 66, 40]),
            "saturated_fat_g": (0, 23, false, [18, 20, 25, 22, 19, 9]),
            "added_sugar_g": (0, 51, false, [30, 44, 60, 12, 25, 8]),
            "sodium_mg": (0, 2300, false, [2100, 1900, 2650, 2200, 2480, 1200]),
        ]

        private static func statusWord(_ v: Double, _ min: Double, _ max: Double) -> String { v < min ? "below" : v > max ? "above" : "in" }

        /// Protein: Mon 124, Tue 98, Wed 131, Thu 115, Fri 108, Sat 72 so far; range 110-130; average 108;
        /// 2 in range, 2 under, 1 above (today isn't counted until it's over).
        private func nutrientWeekJSON(_ nutrient: String) -> String {
            let t = Self.nutrientTable[nutrient] ?? Self.nutrientTable["calories"]!
            var rows: [[String: Any]] = []
            var counts = ["below": 0, "in": 0, "above": 0]
            for (i, day) in Self.chartWeek.enumerated() {
                guard i < 6 else {
                    rows.append(["day": day, "logged": false, "total": 0, "rangeMin": NSNull(), "rangeMax": NSNull(), "status": NSNull(), "isToday": false])
                    continue
                }
                let status = Self.statusWord(t.vals[i], t.min, t.max)
                if i < 5 { counts[status, default: 0] += 1 }
                rows.append(["day": day, "logged": true, "total": t.vals[i], "rangeMin": t.min, "rangeMax": t.max, "status": status, "isToday": i == 5, "missing": nutrient == "sodium_mg" && i == 1 ? 2 : 0])
            }
            func avg(_ v: [Double]) -> Double { (v.reduce(0, +) / Double(v.count)).rounded() }
            let available = ["calories", "protein_g", "fiber_g", "carbs_g", "fat_g", "saturated_fat_g", "added_sugar_g", "sodium_mg"].map { n -> [String: Any] in
                let x = Self.nutrientTable[n]!
                let a = avg(x.vals)
                return ["nutrient": n, "avgPerLoggedDay": a, "status": Self.statusWord(a, x.min, x.max)]
            }
            return json([
                "weekStart": Self.chartWeek[0], "weekEnd": Self.chartWeek[6], "today": Self.chartWeek[5], "nutrient": Self.nutrientTable[nutrient] == nil ? "calories" : nutrient,
                "moreIsFine": t.more, "range": ["min": t.min, "max": t.max], "days": rows,
                "summary": ["avgPerLoggedDay": avg(t.vals), "loggedDays": 6, "daysBelow": counts["below"]!, "daysIn": counts["in"]!, "daysAbove": counts["above"]!],
                "available": available,
            ])
        }

        /// The asked month ("2026-12"), up to today: day 1 is over, every 7th day (from the 3rd) under, every 11th not logged,
        /// the rest in range; days after today are in the future.
        private func caloriesMonthJSON(month: String) -> String {
            let parts = month.split(separator: "-").compactMap { Int($0) }
            let (y, m) = parts.count == 2 ? (parts[0], parts[1]) : (2026, 12)
            let count = Calendar(identifier: .gregorian).range(of: .day, in: .month, for: Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: 1)) ?? Date())?.count ?? 30
            let today = Self.today
            var rows: [[String: Any]] = []
            var c = ["in": 0, "below": 0, "above": 0, "none": 0, "soFar": 0]
            for d in 1...count {
                let day = String(format: "%04d-%02d-%02d", y, m, d)
                if day > today {
                    rows.append(["day": day, "logged": false, "total": 0, "status": NSNull(), "future": true])
                    continue
                }
                c["soFar", default: 0] += 1
                if d % 11 == 0 {
                    c["none", default: 0] += 1
                    rows.append(["day": day, "logged": false, "total": 0, "status": NSNull(), "future": false])
                    continue
                }
                let s = d == 1 ? "above" : (d >= 3 && d % 7 == 3) ? "below" : "in"
                c[s, default: 0] += 1
                rows.append(["day": day, "logged": true, "total": s == "below" ? 1400 : s == "above" ? 2150 : 1750, "status": s, "future": false])
            }
            return json(["month": month, "today": today, "days": rows, "summary": ["inRange": c["in"]!, "under": c["below"]!, "over": c["above"]!, "notLogged": c["none"]!, "daysSoFar": c["soFar"]!]])
        }

        /// Today 134 g protein / 127 g carbs / 41 g fat = 38 / 36 / 26 %
        static let macrosJSON = #"{"day":{"calories":1412,"protein_g":134,"carbs_g":127,"fat_g":41,"shares":{"protein":38,"carbs":36,"fat":26},"loggedDays":1},"thisWeek":{"calories":1690,"protein_g":144,"carbs_g":169,"fat_g":49,"shares":{"protein":34,"carbs":40,"fat":26},"loggedDays":6},"lastWeek":{"calories":1812,"protein_g":140,"carbs_g":195,"fat_g":52,"shares":{"protein":31,"carbs":43,"fat":26},"loggedDays":5}}"#

        /// Goal 8,000/day, 3 of 5 full days hit, 3 workouts earning 640 cal
        private func stepsWeekJSON() -> String {
            let steps: [Int?] = [9100, 6500, 10300, 8200, 7720, 4100, nil]
            let workout: [Double] = [0, 210, 0, 280, 0, 150, 0]
            let days = Self.chartWeek.enumerated().map { i, day -> [String: Any] in
                ["day": day, "steps": steps[i].map { $0 as Any } ?? NSNull(), "workoutCalories": workout[i], "workouts": workout[i] > 0 ? 1 : 0, "isToday": i == 5,
                 "hit": (steps[i] ?? 0) >= 8000]
            }
            return json([
                "weekStart": Self.chartWeek[0], "weekEnd": Self.chartWeek[6], "today": Self.chartWeek[5], "goalPerDay": 8000, "days": days,
                "summary": ["avgSteps": 7653, "daysHit": 3, "fullDays": 5, "workouts": 3, "workoutCalories": 640],
            ])
        }

        /// Twelve weeks, newest first, each ending a multiple of 7 days back. A 0.27.0 server answers the same shape
        /// (caloriesInRange and status were already there); it only ignores `day`, as this stub does.
        private func weeklyTrendsJSON() -> String {
            let calories: [Double] = [1560, 1690, 1810, 1745, 2100, 1620, 1480, 1950, 1700, 1580, 1830, 1660]
            let weeks = calories.enumerated().map { i, c -> [String: Any] in
                [
                    "start": Self.offset(-7 * i - 6), "end": Self.offset(-7 * i), "daysLogged": 5,
                    "avg": ["calories": c, "protein_g": 100, "fiber_g": 20, "water_ml": 1500], "weightChangeKg": NSNull(),
                    "caloriesInRange": c >= 1500 && c <= 2000 ? 4 : 1,
                    "status": ["calories": Self.statusWord(c, 1500, 2000), "protein_g": "in", "fiber_g": "in", "water_ml": NSNull()],
                ]
            }
            return json(["weeks": weeks])
        }

        /// Lowest on day +1 (1,290), highest on day +6 (1,910); nausea and fatigue early in the cycle
        private func afterInjectionJSON(old: Bool) -> String {
            let cals: [Double] = [1380, 1290, 1420, 1560, 1720, 1850, 1910]
            var out: [String: Any] = [
                "enough": true,
                "days": cals.enumerated().map { ["offset": $0.offset, "avgCalories": $0.element, "avgProtein": 90, "daysCounted": 8] as [String: Any] },
            ]
            if !old {
                out["sideEffects"] = [[:], ["nausea": 3, "fatigue": 3], ["nausea": 3, "fatigue": 1.5], ["nausea": 1.5], [:], [:], [:]] as [[String: Double]]
                out["nextShot"] = Self.offset(2)
            }
            return json(out)
        }

        func answer(_ req: URLRequest, body: [String: Any], raw: String = "") -> (Int, String) {
            lock.withLock { route(req.httpMethod ?? "GET", req.url?.path() ?? "", req.url?.query() ?? "", body, raw) }
        }

        private func json(_ value: Any) -> String {
            String(data: (try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}"
        }

        private func route(_ method: String, _ path: String, _ query: String, _ body: [String: Any], _ raw: String) -> (Int, String) {
            let parts = path.split(separator: "/").map(String.init) // ["api", …]
            // A 0.27.0 server (-UITestStubOldServer) has none of the chart widgets' routes
            if StubServer.isOldServer, path.hasPrefix("/api/stats/"), path != "/api/stats/calories-week" { return (404, #"{"error":"Not found"}"#) }
            switch (method, path) {
            case ("GET", "/api/health"): return (200, #"{"ok":true,"db":true,"version":"stub"}"#)
            case ("GET", "/changelog.json"):
                return (200, #"{"releases":[{"version":"0.24.0","date":"2026-12-07","title":"Favorites","added":["Star any food."],"changed":["One meal bar."]},{"version":"0.23.3","date":"2026-12-06","title":"Clearer first day","changed":["Clearer wording."]}]}"#)
            case ("GET", "/api/auth/status"): return (200, #"{"setupRequired":false,"passwords":true,"forgotPassword":true,"oauth":{"label":"Authentik"}}"#)
            case ("POST", "/api/auth/login"):
                if body["username"] as? String == "alex", body["password"] as? String == "pw" {
                    return (200, #"{"token":"stub-token","user":\#(StubServer.user(units: units))}"#)
                }
                return (401, #"{"error":"Wrong username or password"}"#)
            case ("GET", "/api/auth/me"): return (200, #"{"user":\#(StubServer.user(units: units))}"#)
            case ("POST", "/api/auth/logout"): return (200, #"{"ok":true}"#)
            case ("GET", "/api/settings/me"): return (200, json(settings))
            case ("PUT", "/api/settings/me"):
                for key in ["mealWindows", "waterButtonsMl", "weekStart", "dateFormat", "combineSameFood"] { if let v = body[key] { settings[key] = v } }
                return (200, json(settings))
            case ("PUT", "/api/restaurant-brands"):
                let brand = body["brand"] as? String ?? ""
                if body["restaurant"] as? Bool == true { restaurants.insert(brand) } else { restaurants.remove(brand) }
                return (200, json(["brand": brand, "key": brand.lowercased(), "restaurant": body["restaurant"] as? Bool ?? false]))
            case ("PATCH", "/api/profile"):
                if let u = body["units"] as? String { units = u }
                return (200, #"{"user":\#(StubServer.user(units: units))}"#)
            case ("GET", "/api/layouts/ios"):
                return (200, layout.map { json(["layout": ["version": 1, "columns": [$0]]]) } ?? #"{"layout":null}"#)
            case ("PUT", "/api/layouts/ios"):
                layout = (body["columns"] as? [[String]])?.first ?? []
                return (200, json(["layout": ["version": 1, "columns": [layout ?? []]]]))
            case ("GET", "/api/stats/calories-week"):
                // The 2026-12-04 mockup week (Mon Nov 30 – Sun Dec 6, "today" Friday Dec 4), whatever day is asked
                return (200, Self.caloriesWeek)
            case ("GET", "/api/stats/nutrient-week"):
                let nutrient = URLComponents(string: "x?\(query)")?.queryItems?.first { $0.name == "nutrient" }?.value ?? "calories"
                return (200, nutrientWeekJSON(nutrient))
            case ("GET", "/api/stats/calories-month"):
                let month = URLComponents(string: "x?\(query)")?.queryItems?.first { $0.name == "month" }?.value ?? String(Self.today.prefix(7))
                return (200, caloriesMonthJSON(month: month))
            case ("GET", "/api/stats/macros"): return (200, Self.macrosJSON)
            case ("GET", "/api/stats/steps-week"): return (200, stepsWeekJSON())
            case ("GET", "/api/trends/weekly"): return (200, weeklyTrendsJSON())
            case ("GET", "/api/glp1/after-injection"): return (200, afterInjectionJSON(old: StubServer.isOldServer))
            case ("GET", "/api/weight"):
                return (200, weightJSON())
            case ("PUT", _) where path.hasPrefix("/api/steps/"):
                return (200, json(["day": String(path.dropFirst("/api/steps/".count)), "steps": body["steps"] as? Int ?? 0, "stepsSource": "health"]))
            case ("POST", "/api/workouts"):
                return (200, #"{"workout":null,"skipped":false}"#)
            case ("GET", "/api/goals"):
                return (200, Self.goalsJSON)
            case ("GET", "/api/targets"):
                return (200, #"{"targets":{"calories":{"min":1500,"max":2000},"protein_g":{"min":110,"max":130},"fiber_g":{"min":25,"max":35},"water_ml":{"min":2000,"max":3000},"carbs_g":{"min":127,"max":226},"fat_g":{"min":54,"max":79},"saturated_fat_g":{"min":0,"max":23},"added_sugar_g":{"min":0,"max":51},"sodium_mg":{"min":0,"max":2300}}}"#)
            case ("PUT", _) where path.hasPrefix("/api/weigh-ins/"):
                let day = String(path.dropFirst("/api/weigh-ins/".count))
                // I5: from Health it only fills an empty day
                if body["source"] as? String == "health", let have = weighIns.first(where: { $0.day == day }) {
                    return (200, json(["weighIn": ["day": day, "weightKg": have.kg, "note": NSNull()], "skipped": true]))
                }
                weighIns.removeAll { $0.day == day }
                weighIns.append((day, body["weightKg"] as? Double ?? 80, body["source"] as? String ?? "manual"))
                weighIns.sort { $0.day < $1.day }
                return (200, json(["weighIn": ["day": day, "weightKg": body["weightKg"] as? Double ?? 80, "note": NSNull()], "skipped": false]))
            case ("DELETE", _) where path.hasPrefix("/api/weigh-ins/"):
                let day = String(path.dropFirst("/api/weigh-ins/".count))
                weighIns.removeAll { $0.day == day }
                return (204, "")
            case ("GET", "/api/glp1"):
                let shots = shotLog.map { json(["day": $0.day, "medication": "Zepbound", "doseMg": $0.dose, "doseUnit": $0.unit, "site": $0.site, "note": $0.note as Any]) }
                let last = shots.first ?? "null"
                return (200, #"{"settings":{"medication":"Zepbound","doseMg":\#(currentDose),"doseUnit":"mg","injectionWeekday":2},"lastShot":\#(last),"nextDue":"2026-11-20","status":"upcoming","overdueDays":0,"suggestedSite":"abdomen_right","shots":[\#(shots.joined(separator: ","))],"medications":[{"name":"Zepbound","ingredient":"tirzepatide","doses":[2.5,5,7.5,10,12.5,15]},{"name":"Wegovy","ingredient":"semaglutide","doses":[0.25,0.5,1,1.7,2.4]}]}"#)
            case ("PUT", _) where path.hasPrefix("/api/glp1/shots/"):
                let day = String(path.dropFirst("/api/glp1/shots/".count))
                let dose = (body["doseMg"] as? Double) ?? currentDose
                shotLog.removeAll { $0.day == day }
                shotLog.append((day, dose, body["doseUnit"] as? String ?? "mg", body["site"] as? String ?? "abdomen_left", body["note"] as? String))
                shotLog.sort { $0.day > $1.day }
                if day == shotLog.first?.day { currentDose = dose }
                return (200, #"{"ok":true}"#)
            case ("GET", "/api/badges"):
                return (200, #"{"badges":[{"id":"first_weigh_in","earnedOn":"2026-11-02"},{"id":"lost_5","earnedOn":"2026-11-15"},{"id":"streak_7","earnedOn":"2026-11-10"}]}"#)
            case ("GET", "/api/days/logged"):
                return (200, json(["days": Array(Set(entries.map(\.day))).sorted()]))
            case ("GET", "/api/foods/search"):
                let q = query.lowercased()
                // USDA has the food; Basic (off by default) has Banana chips for "ban"
                let food = q.contains("ban") ? Self.banana : q.contains("prun") ? Self.prunes : ""
                let basic = q.contains("ban") ? Self.bananaChips : ""
                return (200, #"{"groups":[{"source":"basic","label":"Basic foods","foods":[\#(basic)]},{"source":"usda","label":"USDA","foods":[\#(food)]}],"errors":[],"searched":["mine","basic","usda"]}"#)
            case ("GET", "/api/foods/recent"): return (200, #"{"foods":[\#(Self.banana)]}"#)
            case ("GET", "/api/foods/frequent"): return (200, #"{"foods":[]}"#)
            case ("GET", "/api/foods/same-as-yesterday"):
                return (200, query.contains("meal=dinner") ? #"{"foods":[\#(Self.pasta)]}"# : #"{"foods":[]}"#)
            case ("GET", "/api/foods/favorites"):
                return (200, #"{"foods":[\#(favoriteRefs.compactMap(Self.food).joined(separator: ","))]}"#)
            case ("PUT", "/api/foods/favorites"):
                let food = body["food"] as? [String: Any] ?? [:]
                let ref = "\(food["kind"] as? String ?? ""):\(food["id"] as? Int ?? 0)"
                if !favoriteRefs.contains(ref) { favoriteRefs.insert(ref, at: 0) }
                return (200, json(["refs": favoriteRefs]))
            case ("DELETE", _) where path.hasPrefix("/api/foods/favorites/") && parts.count == 5:
                favoriteRefs.removeAll { $0 == "\(parts[3]):\(parts[4])" }
                return (200, json(["refs": favoriteRefs]))
            case ("POST", "/api/ai/estimate-items") where (body["text"] as? String ?? "").contains("sandwich"):
                // several foods with a name for them together: Describe opens on One meal
                return (200, #"{"items":[\#(Self.egg),\#(Self.toast)],"mealName":"Egg sandwich","assumed":false}"#)
            case ("POST", "/api/ai/estimate-items") where (body["text"] as? String ?? "").contains("cof"):
                Thread.sleep(forTimeInterval: 1) // a real lookup takes a moment
                return (200, #"{"items":[\#(Self.toast)],"assumed":false}"#)
            case ("POST", "/api/ai/estimate-items"):
                return (200, #"{"items":[\#(Self.egg),\#(Self.toast)],"assumed":false}"#)
            case ("POST", "/api/photos/analyze") where raw.contains(PhotoButtons.testBarcodePhoto):
                return (200, #"{"photoIds":["stub-photo"],"barcode":"0012345678905","food":\#(Self.banana),"errors":[],"labelReading":true}"#)
            case ("POST", "/api/photos/analyze") where raw.contains("name=\"mode\"\r\n\r\nlabel"):
                // Create custom food's label photo (2026-12-01): what the AI read off the label
                return (200, #"{"photoIds":["stub-photo"],"draft":{"name":"Protein bar","brand":"Acme","icon":"🍫","category":"bars","barcode":null,"servings":[{"label":"1 bar","grams":60}],"nutrients":{"calories":190,"protein_g":21},"aiFields":["calories","protein_g"],"source":"ai","photoId":"stub-photo"},"errors":[],"labelReading":true}"#)
            case ("POST", "/api/photos/analyze") where raw.lowercased().contains("fajita"):
                // Try again with a note (2026-12-01): the AI now sees the veggies too
                return (200, #"{"photoIds":["stub-photo"],"plate":{"items":[\#(Self.egg),\#(Self.toast),\#(Self.fajita)]},"errors":[],"labelReading":true}"#)
            case ("POST", "/api/photos/analyze"):
                return (200, #"{"photoIds":["stub-photo"],"plate":{"items":[\#(Self.egg),\#(Self.toast)]},"errors":[],"labelReading":true}"#)
            case ("POST", "/api/log/estimates") where body["combine"] != nil:
                // One meal: one entry, its nutrients the sum of the foods' amounts
                let combine = body["combine"] as? [String: Any] ?? [:]
                var calories = 0.0
                for item in body["items"] as? [[String: Any]] ?? [] {
                    calories += ((item["nutrients"] as? [String: Double])?["calories"] ?? 0) * ((item["quantity"] as? Double) ?? 1)
                }
                nextId += 1
                let name = combine["name"] as? String ?? "Meal"
                let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: body["meal"] as? String ?? "snacks", name: name, brand: nil, icon: "🍽️", unit: "serving", quantity: 1, fraction: 1, serving: "1 \(name)", perUnit: ["calories": calories], source: "ai", ai: true)
                entries.append(e)
                return (200, json(["entries": [e.json]]))
            case ("POST", "/api/log/estimates"):
                var out: [[String: Any]] = []
                for item in body["items"] as? [[String: Any]] ?? [] {
                    nextId += 1
                    let per = (item["nutrients"] as? [String: Double]) ?? [:]
                    let serving = ((item["servings"] as? [[String: Any]])?.first?["label"] as? String) ?? "1 serving"
                    let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: body["meal"] as? String ?? "snacks", name: item["name"] as? String ?? "Food", brand: nil, icon: item["icon"] as? String ?? "🍽️", unit: "serving", quantity: (item["quantity"] as? Double) ?? 1, fraction: 1, serving: serving, perUnit: per, source: "ai", ai: true)
                    entries.append(e)
                    out.append(e.json)
                }
                return (200, json(["entries": out]))
            case ("GET", "/api/my-foods"):
                let items = URLComponents(string: "x?\(query)")?.queryItems ?? []
                let q = (items.first { $0.name == "q" }?.value ?? "").lowercased()
                let kind = items.first { $0.name == "kind" }?.value ?? "all"
                let list = myFoods.filter { f in
                    (q.isEmpty || f.name.lowercased().contains(q)) && (kind == "all" || (kind == "foods" && (f.kind == "custom" || f.kind == "override")) || (kind == "recipes" && f.kind == "recipe") || (kind == "meals" && f.kind == "quick_meal"))
                }
                return (200, #"{"foods":[\#(list.map(Self.myFoodJSON).joined(separator: ","))]}"#)
            case ("DELETE", _) where path.hasPrefix("/api/my-foods/") && parts.count == 3:
                let id = Int(parts[2]) ?? 0
                myFoods.removeAll { $0.id == id }
                return (200, json(["archived": id == 204])) // the quick meal has been logged: hidden
            case ("GET", "/api/my-foods/204"):
                let items = breakfastLeft.map { i in
                    let it = Self.breakfastItems[i]
                    return
                    #"{"food":{"kind":"cache","id":\#(300 + i)},"foodKind":"custom","name":"\#(it.name)","brand":null,"icon":"\#(it.icon)","imageUrl":null,"servingIndex":0,"unit":"serving","quantity":\#(it.quantity),"fraction":1,"servings":[{"label":"1 serving","grams":50}],"perServing":{"calories":\#(it.calories)},"nutrients":{"calories":\#(it.calories * it.quantity)},"available":true}"#
                }
                let base = String(Self.myFoodJSON(StubData.seedFoods[3]).dropLast())
                return (200, #"{"food":\#(base),"notes":null,"items":[\#(items.joined(separator: ","))],"recipeServings":null,"servingGrams":null}}"#)
            case ("POST", "/api/log/meal"):
                // no items sent: the whole meal as saved
                let sent = body["items"] as? [[String: Any]] ?? breakfastLeft.map { ["food": ["id": 300 + $0], "quantity": Self.breakfastItems[$0].quantity] }
                var out: [[String: Any]] = []
                for item in sent {
                    let id = ((item["food"] as? [String: Any])?["id"] as? Int ?? 300) - 300
                    guard Self.breakfastItems.indices.contains(id) else { continue }
                    let it = Self.breakfastItems[id]
                    nextId += 1
                    let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: body["meal"] as? String ?? "breakfast", name: it.name, brand: nil, icon: it.icon, unit: "serving", quantity: (item["quantity"] as? Double) ?? 1, fraction: 1, serving: "1 serving", perUnit: ["calories": it.calories], source: "cache", ref: "quick:204")
                    entries.append(e)
                    out.append(e.json)
                }
                return (200, json(["entries": out, "combined": []]))
            case ("POST", "/api/log") where (body["food"] as? [String: Any])?["kind"] as? String == "user_food":
                let id = (body["food"] as? [String: Any])?["id"] as? Int ?? 0
                guard let f = myFoods.first(where: { $0.id == id }) else { return (404, #"{"error":"Food not found"}"#) }
                nextId += 1
                let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: body["meal"] as? String ?? "snacks", name: f.name, brand: nil, icon: f.icon, unit: "serving", quantity: (body["quantity"] as? Double) ?? 1, fraction: 1, serving: f.serving, perUnit: ["calories": f.calories], source: "user_food", ref: "user_food:\(id)")
                entries.append(e)
                return (200, json(["entry": e.json]))
            case ("POST", "/api/my-foods"), ("POST", "/api/my-foods/recipes"), ("POST", "/api/my-foods/meals"):
                // R2: a new food, recipe or quick meal joins My Foods
                nextFoodId += 1
                let kind = path.hasSuffix("recipes") ? "recipe" : path.hasSuffix("meals") ? "quick_meal" : "custom"
                let serving = ((body["servings"] as? [[String: Any]])?.first?["label"] as? String) ?? (kind == "custom" ? "1 serving" : "1 serving")
                let calories = (body["nutrients"] as? [String: Any])?["calories"] as? Double ?? 0
                let f = (id: nextFoodId, name: body["name"] as? String ?? "Food", icon: "🍽️", kind: kind, calories: calories, serving: serving)
                myFoods.insert(f, at: 0)
                // A food saved with a barcode (Create custom food) comes first the next time that barcode is scanned
                if let code = body["barcode"] as? String, !code.isEmpty { customBarcodes[code] = Self.myFoodJSON(f) }
                return (200, #"{"food":\#(Self.myFoodJSON(f))}"#)
            case ("PATCH", _) where path.hasPrefix("/api/my-foods/") && parts.count == 3,
                 ("PUT", _) where path.hasPrefix("/api/my-foods/recipes/") || path.hasPrefix("/api/my-foods/meals/"):
                let id = Int(parts.last ?? "") ?? 0
                guard let i = myFoods.firstIndex(where: { $0.id == id }) else { return (404, #"{"error":"Food not found"}"#) }
                if let name = body["name"] as? String { myFoods[i].name = name }
                if id == 203, let beans = (body["items"] as? [[String: Any]])?.first?["quantity"] as? Double {
                    chiliBeans = beans
                    myFoods[i].calories = 205 * beans
                }
                if id == 204, let items = body["items"] as? [[String: Any]] {
                    breakfastLeft = items.compactMap { ($0["food"] as? [String: Any])?["id"] as? Int }.map { $0 - 300 }.filter(Self.breakfastItems.indices.contains)
                }
                return (200, #"{"food":\#(Self.myFoodJSON(myFoods[i]))}"#)
            case ("GET", "/api/my-foods/203"):
                let item = #"{"food":{"kind":"cache","id":310},"foodKind":"custom","name":"Beans","brand":null,"icon":"🫘","imageUrl":null,"servingIndex":0,"unit":"serving","quantity":\#(chiliBeans),"fraction":1,"servings":[{"label":"1 cup","grams":170}],"perServing":{"calories":205},"nutrients":{"calories":\#(205 * chiliBeans)},"available":true}"#
                let base = String(Self.myFoodJSON(myFoods.first { $0.id == 203 } ?? StubData.seedFoods[2]).dropLast())
                return (200, #"{"food":\#(base),"notes":"Freezes well","items":[\#(item)],"recipeServings":1,"servingGrams":null}}"#)
            case ("POST", "/api/log") where body["food"] != nil:
                nextId += 1
                // Banana (41) or Prunes (42; "1 prune" is a fifth of "5 prunes"), in the serving chosen
                let isPrunes = (body["food"] as? [String: Any])?["id"] as? Int == 42
                let idx = body["servingIndex"] as? Int ?? 0
                let (name, icon, serving, per): (String, String, String, [String: Double]) = isPrunes
                    ? ("Prunes", "🍇", idx == 1 ? "1 prune" : "5 prunes", ["calories": idx == 1 ? 30 : 150, "fiber_g": idx == 1 ? 0.6 : 3])
                    : ("Banana", "🍌", "1 medium", ["calories": 105, "protein_g": 1.3, "carbs_g": 27, "fiber_g": 3.1])
                let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: body["meal"] as? String ?? "snacks", name: name, brand: nil, icon: icon, unit: "serving", quantity: (body["quantity"] as? Double) ?? 1, fraction: (body["fraction"] as? Double) ?? 1, serving: serving, perUnit: per, source: "cache")
                entries.append(e)
                return (200, json(["entry": e.json]))
            case ("POST", "/api/log"):
                let ml = (body["water_ml"] as? Double) ?? Double(body["water_ml"] as? Int ?? 0)
                nextId += 1
                let e = Entry(id: nextId, day: body["day"] as? String ?? Self.today, meal: "supplements", name: "Water", brand: nil, icon: "💧", unit: "ml", quantity: ml, fraction: 1, serving: "1 ml", perUnit: ["water_ml": 1], source: "water")
                entries.append(e)
                return (200, json(["entry": e.json]))
            case ("POST", "/api/log/move") where (body["ids"] as? [Int] ?? []).contains(17):
                return (400, #"{"error":"That entry can't be copied"}"#) // L2: a + that fails
            case ("POST", "/api/log/move"):
                let ids = body["ids"] as? [Int] ?? []
                let copy = body["copy"] as? Bool ?? false
                var out: [[String: Any]] = []
                for id in ids {
                    guard let i = entries.firstIndex(where: { $0.id == id }) else { return (404, #"{"error":"Entry not found"}"#) }
                    var e = entries[i]
                    e.day = body["day"] as? String ?? e.day
                    e.meal = body["meal"] as? String ?? e.meal
                    if copy {
                        nextId += 1
                        e.id = nextId
                        entries.append(e)
                    } else {
                        entries[i] = e
                    }
                    out.append(e.json)
                }
                return (200, json(["entries": out, "combined": []]))
            default: break
            }
            // /api/day/:d
            // Today polish: a day three days back that fails to load (the Food Log says so, with Retry)
            if method == "GET", parts.count == 3, parts[1] == "day", parts[2] == Self.day(Calendar.current.date(byAdding: .day, value: -3, to: Date()) ?? Date()) {
                return (500, #"{"error":"ByteSize didn't answer"}"#)
            }
            if method == "GET", parts.count == 3, parts[1] == "day" { return (200, json(dayView(parts[2]))) }
            // /api/log/:id and /api/log/:id/restore
            if parts.count >= 3, parts[1] == "log", let id = Int(parts[2]) {
                if method == "PATCH", let i = entries.firstIndex(where: { $0.id == id }) {
                    if let q = body["quantity"] as? Double { entries[i].quantity = q }
                    if let f = body["fraction"] as? Double { entries[i].fraction = f }
                    return (200, json(["entry": entries[i].json]))
                }
                if method == "DELETE", let i = entries.firstIndex(where: { $0.id == id }) {
                    trash[id] = entries.remove(at: i)
                    return (204, "")
                }
                if method == "POST", parts.count == 4, parts[3] == "restore" {
                    guard let e = trash.removeValue(forKey: id) else { return (404, #"{"error":"That's too late to undo"}"#) }
                    entries.append(e)
                    entries.sort { $0.id < $1.id }
                    return (200, json(["entry": e.json]))
                }
                return (404, #"{"error":"Entry not found"}"#)
            }
            // /api/foods/barcode/:code
            if method == "GET", parts.count == 4, parts[1] == "foods", parts[2] == "barcode", parts[3] == "0018400312944" {
                // the sources disagree on this one: a short list to pick from
                return (200, #"{"code":"0018400312944","food":\#(Self.cappuccino),"errors":[],"choices":[\#(Self.cappuccino),\#(Self.hillsBros)]}"#)
            }
            if method == "POST", parts.count == 5, parts[1] == "foods", parts[2] == "barcode", parts[4] == "pick" { return (204, "") }
            // 0099900000001: the person's own food for it, with what the sources found under it (2026-12-01)
            if method == "GET", parts.count == 4, parts[1] == "foods", parts[2] == "barcode", parts[3] == "0099900000001" {
                return (200, #"{"code":"0099900000001","from":"mine","food":\#(Self.myProteinBar),"errors":[],"choices":[],"alsoFound":[\#(Self.banana)]}"#)
            }
            if method == "GET", parts.count == 4, parts[1] == "foods", parts[2] == "barcode", let mine = customBarcodes[parts[3]] {
                return (200, #"{"code":"\#(parts[3])","from":"mine","food":\#(mine),"errors":[],"choices":[],"alsoFound":[]}"#)
            }
            if method == "GET", parts.count == 4, parts[1] == "foods", parts[2] == "barcode" {
                let food = parts[3] == "0012345678905" ? Self.banana : "null"
                return (200, #"{"code":"\#(parts[3])","food":\#(food),"errors":[]}"#)
            }
            if method == "PUT", path.hasPrefix("/api/weigh-ins/") || path.hasPrefix("/api/glp1/shots/") { return (200, #"{"ok":true}"#) }
            return (404, #"{"error":"Not found"}"#)
        }

        private func dayView(_ day: String) -> [String: Any] {
            let mine = entries.filter { $0.day == day }
            func sum(_ list: [Entry]) -> [String: Double] {
                list.reduce(into: [:]) { acc, e in for (k, v) in e.nutrients { acc[k, default: 0] += v } }
            }
            let meals = ["breakfast", "lunch", "dinner", "snacks", "supplements"].reduce(into: [String: Any]()) { acc, m in
                let s = sum(mine.filter { $0.meal == m })
                acc[m] = ["calories": s["calories"] ?? 0, "protein_g": s["protein_g"] ?? 0, "carbs_g": s["carbs_g"] ?? 0, "fat_g": s["fat_g"] ?? 0, "fiber_g": s["fiber_g"] ?? 0]
            }
            return [
                "day": day, "entries": mine.map { e -> [String: Any] in
                    var j = e.json
                    j["restaurant"] = e.brand.map { restaurants.contains($0) } ?? false
                    return j
                }, "totals": sum(mine), "meals": meals,
                "targets": ["calories": ["min": 1500, "max": 2000], "protein_g": ["min": 110, "max": 130], "fiber_g": ["min": 25, "max": 35], "water_ml": ["min": 2000, "max": 3000],
                            "carbs_g": ["min": 127, "max": 226], "fat_g": ["min": 54, "max": 79], "saturated_fat_g": ["min": 0, "max": 23],
                            "added_sugar_g": ["min": 0, "max": 51], "sodium_mg": ["min": 0, "max": 2300]],
                "streak": 12,
            ]
        }
    }
}
#endif
