import XCTest

/// Runs the app against its built-in stub server (launch argument -UITestStubServer): no real server needed.
/// Set TEST_RUNNER_SHOTS_DIR to a folder to also save screenshots there.
final class SmokeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestStubServer"]
        app.launch()
    }

    func testSignInTabsMenuProfileSignOut() {
        shot("1-sign-in")
        signIn(password: "pw")
        XCTAssertTrue(app.buttons["Dashboard"].waitForExistence(timeout: 5))
        dismissSavePassword(timeout: 6)

        for tab in ["Dashboard", "Food Log", "Goals", "My Foods", "Quick add"] {
            XCTAssertTrue(app.buttons[tab].waitForExistence(timeout: 5), "missing \(tab)")
        }
        shot("2-dashboard")

        // Closed: the quick actions aren't on screen (or read by VoiceOver)
        XCTAssertFalse(app.buttons["Track Food"].exists)
        app.buttons["Quick add"].tap()
        if !app.buttons["Track Food"].waitForExistence(timeout: 3) {
            // the Save Password prompt can show up late and take the tap
            dismissSavePassword(timeout: 2)
            app.buttons["Quick add"].tap()
        }
        for action in ["Track Food", "Scan Food", "Photo", "Describe Food"] {
            XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 3), "missing \(action)")
            XCTAssertTrue(app.buttons[action].isHittable, "\(action) can't be tapped")
        }
        sleep(1)
        shot("3-quick-add")
        app.buttons["Close"].firstMatch.tap()

        app.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollTo(app.staticTexts["Goals are set up in the ByteSize web app."]).exists)
        shot("4-profile")
        scrollTo(app.buttons["Sign out"].firstMatch).tap()
        let confirm = app.sheets.buttons["Sign out"].exists ? app.sheets.buttons["Sign out"] : app.buttons.matching(identifier: "Sign out").element(boundBy: 1)
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()

        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5), "back on sign-in")
    }

    /// I6: a passkey and the server's OAuth provider are offered beside the password (the sheets themselves need a
    /// real phone and a real Authentik; the model is tested with fakes).
    func testSignInOffersAPasskeyAndAuthentik() {
        let server = app.textFields["serverField"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        server.typeText("stub.test")
        let username = app.textFields["usernameField"]
        for _ in 0..<3 where !username.exists {
            app.buttons["Continue"].firstMatch.tap()
            _ = username.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.buttons["passkeySignIn"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["oauthSignIn"].label, "Sign in with Authentik")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "coming to the app soon")).firstMatch.exists)
        shot("i6-sign-in")
    }

    func testWrongPassword() {
        signIn(password: "wrong")
        let error = app.staticTexts["signInError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(error.label, "Wrong username or password")
    }

    private func signIn(password: String) {
        let server = app.textFields["serverField"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        server.typeText("stub.test")
        // A freshly booted simulator can show the keyboard's own first-run tip, which has a Continue too: tap until
        // the sign-in form moves on
        let username = app.textFields["usernameField"]
        for _ in 0..<3 where !username.exists {
            app.buttons["Continue"].firstMatch.tap()
            _ = username.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        username.tap()
        username.typeText("alex")
        // UI-test runs use a plain field for the password (no Save Password prompt)
        let pass = app.textFields["passwordField"].exists ? app.textFields["passwordField"] : app.secureTextFields["passwordField"]
        pass.tap()
        pass.typeText(password)
        app.buttons["Sign in"].tap()
    }

    /// iOS offers to save the password after signing in; say Not Now so it doesn't swallow the next tap.
    private func dismissSavePassword(timeout: TimeInterval) {
        let sources = [app!, XCUIApplication(bundleIdentifier: "com.apple.springboard")]
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for source in sources where source.buttons["Not Now"].exists {
                source.buttons["Not Now"].tap()
                return
            }
            usleep(250_000)
        } while Date() < deadline
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    // MARK: - Round 2: Dashboard and Food Log (stub day: 1138 cal of 1500–2000, 500 ml water)

    /// Polls `condition` for up to `timeout` seconds.
    /// An element's label and value together (a picker row shows its choice as the value).
    private func text(_ e: XCUIElement) -> String { e.label + " " + ((e.value as? String) ?? "") }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    private func signedIn() {
        signIn(password: "pw")
        XCTAssertTrue(app.buttons["Dashboard"].waitForExistence(timeout: 5))
        dismissSavePassword(timeout: 6)
    }

    func testDashboardShowsToday() {
        signedIn()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        let water = app.staticTexts["waterTotal"]
        XCTAssertTrue(water.waitForExistence(timeout: 3))
        XCTAssertEqual(water.label, "17 fl oz")
        shot("5-dashboard")
        app.buttons["Add 8 fl oz of water"].tap()
        XCTAssertTrue(waitUntil { water.label == "25 fl oz" }, "water went up by 8 fl oz")
        app.swipeUp()
        shot("6-dashboard-lower")
    }

    /// Profile › Settings: the week start is saved to the account and shows again next time Profile opens.
    func testProfileSettingsWeekStart() {
        signedIn()
        app.buttons["Profile"].firstMatch.tap()
        let weekStart = app.buttons["settingsWeekStart"]
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        for row in ["settingsUnits", "settingsWeekStart", "settingsDateFormat", "settingsMealTimes"] {
            XCTAssertTrue(scrollTo(app.buttons[row]).exists, "missing \(row)")
        }
        XCTAssertTrue(waitUntil { weekStart.isEnabled }, "enabled once the settings load")
        weekStart.tap()
        app.buttons["Monday"].firstMatch.tap()
        let showsMonday = waitUntil { self.text(weekStart).contains("Monday") }
        if !showsMonday { try? app.debugDescription.write(toFile: "/tmp/bs-weekstart-tree.txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(showsMonday, "shows the new week start")
        shot("7-profile-settings")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollTo(app.buttons["settingsWeekStart"]).exists)
        XCTAssertTrue(waitUntil { self.text(self.app.buttons["settingsWeekStart"]).contains("Monday") }, "saved to the account")

        // Meal times opens with the four times and Reset
        scrollTo(app.buttons["settingsMealTimes"]).tap()
        XCTAssertTrue(app.navigationBars["Meal times"].waitForExistence(timeout: 5))
        for name in ["Breakfast until", "Lunch until", "Snacks until", "Dinner until"] {
            XCTAssertTrue(label(name).exists, "missing \(name)")
        }
        XCTAssertTrue(app.buttons["Reset to defaults"].exists)
        shot("8-meal-times")
    }

    /// 2026-12-07: Profile › Recent changes: the newest version open, earlier ones folded, and the version numbers.
    func testProfileRecentChanges() {
        signedIn()
        app.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        scrollTo(app.buttons["recentChanges"]).tap()
        XCTAssertTrue(app.navigationBars["Recent changes"].waitForExistence(timeout: 5))
        XCTAssertTrue(label("Star any food.").waitForExistence(timeout: 5), "the newest version is open")
        XCTAssertTrue(waitUntil { self.text(self.app.staticTexts["changeVersions"]).contains("Server stub") })
        XCTAssertFalse(label("Clearer wording.").exists, "earlier versions are folded")
        app.buttons["release-0.23.3"].tap()
        XCTAssertTrue(label("Clearer wording.").waitForExistence(timeout: 5))
        shot("36-recent-changes")
    }

    /// Profile › Settings › Units: metric is saved to the account; Profile stays open and the Dashboard shows ml.
    func testProfileUnitsToMetric() {
        signedIn()
        let water = app.staticTexts["waterTotal"]
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        XCTAssertEqual(water.label, "17 fl oz")
        app.buttons["Profile"].firstMatch.tap()
        let units = app.buttons["settingsUnits"]
        XCTAssertTrue(units.waitForExistence(timeout: 5))
        units.tap()
        app.buttons["Metric (kg, ml)"].firstMatch.tap()
        XCTAssertTrue(waitUntil { self.text(self.app.buttons["settingsUnits"]).contains("Metric") }, "shows metric")
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "Profile is still open")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitUntil { self.app.staticTexts["waterTotal"].label == "500 ml" }, "the Dashboard shows ml")
    }

    func testFoodLogSwipeDeleteAndUndo() {
        signedIn()
        app.buttons["Food Log"].tap()
        let yogurt = app.staticTexts["Greek yogurt"]
        XCTAssertTrue(yogurt.waitForExistence(timeout: 5))
        shot("7-food-log")
        app.cells.containing(.staticText, identifier: "Greek yogurt").firstMatch.swipeLeft()
        XCTAssertTrue(app.buttons["Move"].waitForExistence(timeout: 3))
        shot("8-swipe-actions")
        app.buttons["Delete"].tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(undo.isHittable, "the Undo toast sits above the tab bar")
        XCTAssertFalse(app.staticTexts["Greek yogurt"].exists)
        shot("9-undo")
        undo.tap()
        XCTAssertTrue(app.staticTexts["Greek yogurt"].waitForExistence(timeout: 5))
    }

    func testALoggedFoodOpensToReadAndSaveShowsOnlyOnceSomethingChanges() {
        signedIn()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.staticTexts["Greek yogurt"].waitForExistence(timeout: 5))
        app.staticTexts["Greek yogurt"].tap()
        XCTAssertTrue(app.navigationBars["Logged food"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["fact-calories"].waitForExistence(timeout: 3), "its nutrition shows")
        XCTAssertFalse(app.pickerWheels.firstMatch.exists, "not in edit mode")
        XCTAssertFalse(app.buttons["saveEntry"].exists, "nothing to save yet")
        XCTAssertEqual(app.buttons["servingRow"].value as? String, "2 × 1 cup")
        shot("logged-food-read")
        openWheel()
        XCTAssertFalse(app.buttons["saveEntry"].exists, "opening the wheel changes nothing")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "½")
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 3), "Save once the amount changed")
    }

    /// 2026-12-07: a food logged in the wrong place: its meal and day change on its own screen, with one Save.
    func testALoggedFoodMovesToAnotherMealAndDay() {
        signedIn()
        app.buttons["Food Log"].tap()
        let yogurt = app.staticTexts["Greek yogurt"]
        XCTAssertTrue(yogurt.waitForExistence(timeout: 5))
        yogurt.tap()
        XCTAssertTrue(app.buttons["mealPill-breakfast"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["mealPill-breakfast"].isSelected)
        XCTAssertTrue(app.buttons["dayPill-today"].isSelected)
        app.buttons["mealPill-dinner"].tap()
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 3))
        shot("11-logged-food")
        app.buttons["saveEntry"].tap()
        XCTAssertTrue(waitUntil { !self.app.navigationBars["Logged food"].exists })
        XCTAssertTrue(reveal(yogurt).exists)
        XCTAssertGreaterThan(yogurt.frame.minY, app.buttons["addTo-lunch"].frame.minY, "under Dinner now")
        yogurt.tap()
        XCTAssertTrue(app.buttons["dayPill-yesterday"].waitForExistence(timeout: 3))
        app.buttons["dayPill-yesterday"].tap()
        app.buttons["saveEntry"].tap()
        XCTAssertTrue(waitUntil { !yogurt.exists }, "gone from today")
    }

    /// 2026-12-07: the Restaurant switch goes on and off again.
    func testRestaurantSwitchGoesBothWays() {
        signedIn()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.staticTexts["Greek yogurt"].waitForExistence(timeout: 5))
        app.staticTexts["Greek yogurt"].tap()
        let toggle = reveal(app.switches["restaurantSwitch"])
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        for value in ["1", "0"] {
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            XCTAssertTrue(waitUntil { toggle.value as? String == value && toggle.isEnabled }, "now \(value)")
        }
    }

    func testEditEntryAmount() {
        signedIn()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.staticTexts["Greek yogurt"].waitForExistence(timeout: 5))
        app.staticTexts["Greek yogurt"].tap()
        XCTAssertTrue(app.navigationBars["Logged food"].waitForExistence(timeout: 3))
        // L1: three wheels — whole | fraction | unit — starting at the entry's 2 × 1 cup, once Serving is tapped
        openWheel()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.element(boundBy: 0).waitForExistence(timeout: 3))
        wheels.element(boundBy: 1).adjust(toPickerWheelValue: "½")
        XCTAssertTrue(waitUntil { self.app.staticTexts["previewCalories"].label == "About 325 calories" }, "2½ × 130")
        shot("10-edit-entry")
        app.buttons["saveEntry"].tap()
        // the row reads as one combined label ("Greek yogurt, Fage · 2½ × 1 cup, 325")
        let edited = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "2½ × 1 cup")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
    }

    func testEditDashboardLayout() {
        signedIn()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3))
        let badges = app.descendants(matching: .any).matching(identifier: "edit-badges").firstMatch
        XCTAssertTrue(badges.waitForExistence(timeout: 3))
        shot("11-dashboard-edit")
        // edit mode shows a red ⊖ before each row: tap the one level with Badges, then Delete
        let minus = app.images.matching(identifier: "minus.circle.fill").allElementsBoundByIndex.first { abs($0.frame.midY - badges.frame.midY) < 10 }
        XCTAssertNotNil(minus, "Badges has a ⊖")
        minus?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        let gone = app.descendants(matching: .any).matching(identifier: "edit-badges").firstMatch
        XCTAssertTrue(waitUntil(timeout: 3) { !gone.exists }, "the Badges row leaves the list")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        app.swipeUp()
        app.swipeUp()
        XCTAssertFalse(app.staticTexts["Badges"].exists, "the Badges card is gone")
    }

    /// 2026-12-04: the weekly calorie widgets are opt-in, under "Calories" in Add widget, and show the server's week
    func testAddCaloriesWidgets() {
        signedIn()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Calories vs last week"].exists, "not on a new Dashboard")
        app.buttons["Edit"].tap()
        let add = app.buttons["Add widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        XCTAssertTrue(app.staticTexts["CALORIES"].waitForExistence(timeout: 3) || app.staticTexts["Calories"].exists, "the Calories section")
        app.buttons["Calories vs last week"].tap()
        app.buttons["Calories by meal"].firstMatch.tap()
        // the drawer closes by itself once nothing is left to add; otherwise close it
        let drawer = app.navigationBars["Add widget"]
        if drawer.waitForExistence(timeout: 1) { drawer.buttons["Done"].tap() }
        XCTAssertTrue(waitUntil(timeout: 3) { !drawer.exists })
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1,110 less than last week by Friday"].waitForExistence(timeout: 5))
        shot("40-calories-vs-last-week")
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Calories by meal"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["44%"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Dinner"].exists)
        shot("41-calories-by-meal")
    }

    /// 0.28.0: the seven chart widgets are opt-in, under their headings in Add widget, and draw the server's figures
    /// (the stub's mockup week: protein Mon 124, Tue 98, Wed 131, Thu 115, Fri 108, today 72, range 110-130).
    func testAddChartWidgets() {
        signedIn()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Nutrients this week"].exists, "not on a new Dashboard")
        addChartWidgets(checkHeadings: true)

        // Nutrients this week: chips wrap, Protein shows its own counts
        let nutrients = app.staticTexts["Nutrients this week"]
        XCTAssertTrue(reveal(nutrients).waitForExistence(timeout: 5))
        let protein = reveal(app.buttons["Protein"].firstMatch)
        XCTAssertTrue(protein.waitForExistence(timeout: 5), "a chip for each nutrient with a range")
        XCTAssertTrue(app.buttons["Calories"].firstMatch.exists && app.buttons["Fiber"].firstMatch.exists)
        protein.tap()
        XCTAssertTrue(app.staticTexts["2 in range · 2 under · 1 above"].waitForExistence(timeout: 5))
        XCTAssertTrue(protein.isSelected)
        shot("42-nutrients-this-week")

        // A limit: under it is in range, with no "under" days, and the foods that didn't say
        let sodium = reveal(app.buttons["Sodium"].firstMatch)
        sodium.tap()
        XCTAssertTrue(app.staticTexts["3 in range · 2 over"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 foods had no sodium data"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Under 2,300 mg")).firstMatch.exists)
        shot("42b-nutrients-sodium")

        // Weight trend, with the estimated goal date as a range
        XCTAssertTrue(reveal(app.staticTexts["Weight trend"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Apr 12 – May 3, 2027")).firstMatch.waitForExistence(timeout: 5))
        shot("43-weight-trend")

        XCTAssertTrue(reveal(app.staticTexts["Eating vs the scale"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "of 12 weeks in your calorie range")).firstMatch.waitForExistence(timeout: 5), "the footer counts the weeks in range")
        shot("44a-eating-vs-the-scale")
        XCTAssertTrue(reveal(app.staticTexts["Your shot cycle"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Next shot \(stubDay(2, "MMM d"))")).firstMatch.waitForExistence(timeout: 5), "the next shot is two days away")
        shot("44-shot-cycle")

        // Month calendar (the month holding today): tapping a day moves the Dashboard to it; the status is in its words.
        // The stub marks day 1 over (and today is never before it).
        let month = stubDay(0, "MMMM")
        XCTAssertTrue(reveal(app.descendants(matching: .any)["Month calendar"].firstMatch).waitForExistence(timeout: 5), "the card is the Month calendar; its heading is the month")
        XCTAssertTrue(app.staticTexts[month].exists, "the heading is \(month)")
        // the calendar's first row can sit under the tab bar right after the card shows (a tap there hits the tab bar):
        // bring it clear of the bar first
        let first = clearOfTabBar(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(month) 1:")).firstMatch)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.label, "\(month) 1: over")
        shot("45-month-calendar")
        first.tap()
        let header = app.buttons["dayHeader"]
        let onFirst = stubDay(0, "d") == "1" // then the 1st is today
        let wanted = onFirst ? "Today" : stubDay(1 - (Int(stubDay(0, "d")) ?? 1), "MMM d")
        XCTAssertTrue(waitUntil { header.exists && (onFirst ? header.label == "Today" : header.label.hasSuffix(wanted)) }, "the day strip moved to \(wanted): \(header.label)")

        // Macro split and Steps & workouts
        XCTAssertTrue(reveal(app.staticTexts["Macro split"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["38%"].firstMatch.waitForExistence(timeout: 5))
        shot("46-macro-split")
        XCTAssertTrue(reveal(app.staticTexts["Steps & workouts"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "3 workouts")).firstMatch.waitForExistence(timeout: 5))
        shot("47-steps-and-workouts")

        // A server from before 0.28.0 answers 404 (stub mode -UITestStubOldServer): each card says so, none crashes
        app.terminate()
        app.launchArguments = ["-UITestStubServer", "-UITestStubOldServer"]
        app.launch()
        signedIn()
        XCTAssertTrue(app.staticTexts["362 to go"].waitForExistence(timeout: 5))
        addChartWidgets(checkHeadings: false)
        XCTAssertTrue(reveal(app.staticTexts["Nutrients this week"]).waitForExistence(timeout: 5))
        let update = app.staticTexts.matching(NSPredicate(format: "label == %@", "Update your server to use this widget"))
        XCTAssertTrue(update.firstMatch.waitForExistence(timeout: 8))
        for title in ["Month calendar", "Macro split", "Steps & workouts", "Eating vs the scale", "Your shot cycle"] {
            XCTAssertTrue(reveal(app.descendants(matching: .any)[title].firstMatch).waitForExistence(timeout: 5), title)
        }
        XCTAssertTrue(waitUntil(timeout: 8) { update.count >= 5 }, "nutrients, shot cycle, month, macros and steps each say so (\(update.count))")
        // 0.27.0's weekly trends already had status (it ignores ?day): Eating vs the scale still draws
        XCTAssertTrue(reveal(app.staticTexts["Eating vs the scale"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "of 12 weeks in your calorie range")).firstMatch.waitForExistence(timeout: 5), "Eating vs the scale works on 0.27.0")
        shot("48-older-server")
    }

    /// A day relative to today (the stub's "today" is this phone's), written with a DateFormatter pattern
    private func stubDay(_ offset: Int, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = pattern
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    /// Edit › Add widget: the six headings, then every chart widget, then Done.
    private func addChartWidgets(checkHeadings: Bool) {
        app.buttons["Edit"].tap()
        let add = app.buttons["Add widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        // Each widget's row, top to bottom (a swipe down on the sheet's list could close the sheet). The heading above a
        // section's first row is there until that row is added.
        let rows: [(title: String, heading: String?)] = [
            ("Nutrients this week", "Nutrients"), ("Weight trend", "Weight"), ("Eating vs the scale", nil), ("Your shot cycle", "GLP-1"),
            ("Month calendar", "Consistency"), ("Macro split", "Macros"), ("Steps & workouts", "Activity"),
        ]
        for (title, heading) in rows {
            let row = app.buttons[title].firstMatch
            for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.exists && row.isHittable, title)
            if checkHeadings, let heading {
                XCTAssertTrue(app.staticTexts["drawerHeading-\(heading)"].exists, "the \(heading) heading")
            }
            row.tap()
        }
        // the drawer closes by itself once nothing is left to add; otherwise close it
        let drawer = app.navigationBars["Add widget"]
        if drawer.waitForExistence(timeout: 1) { drawer.buttons["Done"].tap() }
        XCTAssertTrue(waitUntil(timeout: 3) { !drawer.exists })
        app.buttons["Done"].firstMatch.tap()
    }

    // MARK: - Round 3: logging food (the stub knows "Banana", barcode 0012345678905, and estimates "2 eggs and toast")

    /// Puts the keyboard away as a person would: a tap outside the text box (here, on the screen's title).
    private func closeKeyboard() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(waitUntil { !self.app.keyboards.firstMatch.exists }, "a tap outside the box puts the keyboard away")
    }

    /// 2026-12-08: no Done bar over the keyboard; a tap outside the box closes it, another box keeps it, and a button
    /// tapped with the keyboard up still works at the first tap. The ⓧ that empties a box keeps its keyboard.
    func testATapOutsideATextBoxClosesTheKeyboard() {
        signedInMyFoods()
        newFromMenu("New food")
        type("foodName", "Granola")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["keyboardDone"].exists, "no Done bar")
        app.textFields["Brand (optional)"].tap()
        XCTAssertFalse(waitUntil(timeout: 1.5) { !self.app.keyboards.firstMatch.exists }, "another box keeps the keyboard")
        shot("new-food-typing")
        app.staticTexts["Servings"].firstMatch.tap()
        XCTAssertTrue(waitUntil { !self.app.keyboards.firstMatch.exists }, "a tap on the form closes it")
        type("foodName", "!")
        app.buttons["saveFood"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["myFoodsNotice"].waitForExistence(timeout: 5), "Save works at the first tap")
        openAction("Describe Food")
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        field.typeText("toast")
        app.buttons["Clear description"].tap()
        XCTAssertFalse(waitUntil(timeout: 1.5) { !self.app.keyboards.firstMatch.exists }, "emptied, ready to type again")
    }

    private func openAction(_ title: String) {
        app.buttons["Quick add"].tap()
        if !app.buttons[title].waitForExistence(timeout: 3) {
            dismissSavePassword(timeout: 2)
            app.buttons["Quick add"].tap()
        }
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3))
        app.buttons[title].tap()
    }

    /// Relaunches already signed in (-UITestSignedIn: a saved login the stub server accepts), so a link has somewhere to go.
    private func relaunchSignedIn() {
        app.terminate()
        app.launchArguments = ["-UITestStubServer", "-UITestSignedIn"]
        app.launch()
        XCTAssertTrue(app.buttons["Dashboard"].waitForExistence(timeout: 10), "signed in without the sign-in form")
    }

    /// Widgets and Control Center open bytesize://track in the running app: Track Food's sheet, search ready.
    func testOpenTrackFoodLink() {
        relaunchSignedIn()
        app.open(URL(string: "bytesize://track")!)
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 10), "Track Food's search field")
    }

    /// A link while Profile is open closes it and opens Track Food (Profile would otherwise block the sheet).
    func testLinkWhileProfileIsOpenOpensTrackFood() {
        relaunchSignedIn()
        app.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        app.open(URL(string: "bytesize://track")!)
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 10), "Track Food over Profile")
        XCTAssertFalse(app.buttons["settingsUnits"].exists)
    }

    /// The same link when the app isn't running yet (cold launch, the Action button): Scan Food opens after sign-in.
    func testOpenScanFoodLinkAtLaunch() {
        app.terminate()
        app.launchArguments = ["-UITestStubServer", "-UITestSignedIn"]
        app.open(URL(string: "bytesize://scan")!)
        XCTAssertTrue(app.navigationBars["Scan Food"].waitForExistence(timeout: 15), "Scan Food's sheet")
    }

    /// Signed out, a link only opens the app to sign-in: no sheet.
    func testLinkWhileSignedOutOnlyShowsSignIn() {
        app.open(URL(string: "bytesize://track")!)
        XCTAssertTrue(app.textFields["serverField"].waitForExistence(timeout: 5))
        sleep(2) // a sheet that was going to open would have by now
        XCTAssertFalse(app.textFields["trackSearch"].exists)
        XCTAssertTrue(app.textFields["serverField"].exists, "still on sign-in")
    }

    func testTrackFoodSearchAndLog() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        shot("7-track-food")
        search.tap()
        search.typeText("banana")
        let row = app.buttons["food-Banana"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let log = app.buttons["logButton"]
        if !log.waitForExistence(timeout: 5) {
            shot("8-after-tap")
            if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
                try? app.debugDescription.write(toFile: dir + "/8-after-tap.txt", atomically: true, encoding: .utf8)
            }
        }
        XCTAssertTrue(log.exists)
        XCTAssertEqual(app.staticTexts["previewCalories"].label, "About 105 calories", "the calorie preview, at the top")
        shot("8-portion")
        log.tap()
        // SPEC-16: back to the search for the next food; Close leaves
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["logButton"].exists)
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5))
        closeSheet()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(reveal(app.staticTexts["Banana"]).waitForExistence(timeout: 5), "late in the day it's in Snacks, below the fold")
    }

    /// Close on a sheet that stays open after logging; a tap during the pop back to the search can be lost.
    private func closeSheet() {
        let close = app.navigationBars.buttons["Close"].firstMatch
        for _ in 0..<3 where close.exists {
            if close.isHittable { close.tap() }
            if waitUntil(timeout: 2, { !close.exists }) { return }
        }
        XCTAssertFalse(close.exists, "the sheet didn't close")
    }

    /// Search inside an open Track Food sheet and open a result's amount screen.
    private func trackSearchHere(_ text: String, pick name: String) {
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(text)
        let row = app.buttons["food-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let opened = app.buttons["logButton"].waitForExistence(timeout: 5)
        if !opened { try? app.debugDescription.write(toFile: "/tmp/bs-track-tree.txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(opened)
    }

    private func trackSearch(_ text: String, pick name: String) {
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(text)
        let row = app.buttons["food-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5))
    }

    // MARK: - Track Food top: tools by the search, collapsible sources

    func testCloseIsThereFromTheStartAndTheSearchKeepsItsWidth() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars.buttons["Close"].firstMatch.exists, "Close is built with the screen")
        let width = search.frame.width
        shot("tf-1-open")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(search.frame.width, width, accuracy: 0.5, "the search never shrinks after the screen is up")
    }

    /// The mockup (option B): slim Photo · Scan · Describe buttons, snug under the search, the search snug under the meal bar
    /// (2026-12-07), the meal bar snug under the title.
    func testTrackFoodTopIsSnugLikeTheMockup() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let photo = app.buttons["hub-photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        let bar = app.navigationBars["Track Food"]
        shot("tf-3-snug")
        XCTAssertLessThanOrEqual(photo.frame.height, 48, "slim buttons, icon beside the word")
        // the text field sits inside a 44 pt box (~11 pt above and below it)
        XCTAssertLessThanOrEqual(photo.frame.minY - search.frame.maxY, 24, "the tools sit right under the search")
        let meals = app.buttons["mealPill-lunch"]
        XCTAssertLessThanOrEqual(meals.frame.minY - bar.frame.maxY, 16, "the meal bar sits right under the title")
        XCTAssertLessThanOrEqual(search.frame.minY - meals.frame.maxY, 28, "the search sits right under the meal bar")
        XCTAssertEqual(photo.frame.minY, app.buttons["hub-describe"].frame.minY, accuracy: 1, "one row")
    }

    /// TF2: the keyboard comes up when Track Food opens, not again every time you come back from Scan (and the rest).
    func testTheKeyboardComesUpOnceNotOnEveryReturn() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "ready to type when it opens")
        app.buttons["hub-scan"].tap()
        XCTAssertTrue(app.navigationBars["Scan Food"].waitForExistence(timeout: 5))
        app.navigationBars["Scan Food"].buttons.element(boundBy: 0).tap() // Back
        XCTAssertTrue(app.buttons["hub-scan"].waitForExistence(timeout: 5))
        XCTAssertFalse(waitUntil(timeout: 1.5) { self.app.keyboards.firstMatch.exists }, "coming back doesn't pop the keyboard up again")
    }

    /// TF2 review: after a log, backing out of the next food's amount screen (without logging) leaves the keyboard down.
    func testBackingOutAfterALogLeavesTheKeyboardDown() {
        signedIn()
        trackSearch("banana", pick: "Banana")
        app.buttons["logButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("prunes")
        let prunes = app.buttons["food-Prunes"]
        XCTAssertTrue(prunes.waitForExistence(timeout: 5))
        prunes.tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap() // Back, nothing logged
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertFalse(waitUntil(timeout: 1.5) { self.app.keyboards.firstMatch.exists }, "no new log: the keyboard stays down")
    }

    /// TF2 review: logging from Describe inside Track Food comes back ready to type the next food (SPEC-16).
    func testLoggingFromDescribeComesBackReadyToType() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5))
        app.buttons["hub-describe"].tap()
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.buttons["logSelected"].waitForExistence(timeout: 5))
        app.buttons["logSelected"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "back on the search, ready to type")
    }

    /// 2026-12-08: Add a food empties its box once the AI has found the food, ready for the next one.
    func testDescribeAddAFoodClearsItsBox() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5))
        app.buttons["hub-describe"].tap()
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        let add = reveal(app.textFields["addFoodField"])
        let toasts = app.buttons.matching(identifier: "item-Toast")
        for (i, words) in ["coffee", "black cofee"].enumerated() { // a plain word, then one autocorrect wants to fix
            add.tap()
            add.typeText(words)
            app.buttons["addFood"].tap()
            XCTAssertTrue(waitUntil(timeout: 3) { !self.app.keyboards.firstMatch.exists }, "\(words): the keyboard closes, so it can't put the words back")
            XCTAssertTrue(waitUntil { toasts.count == i + 2 }, "\(words): found and listed")
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(add.value as? String, "Add a food, e.g. a black coffee", "\(words): the box is empty again")
        }
        shot("describe-add-cleared")
    }

    /// Describe with several foods that have a name together: opens on Separate items, all checked (2026-11-23);
    /// One meal (name shown, no checkboxes) is a tap away and logs one entry under the name.
    func testDescribeOpensOnSeparateItemsAndOneMealIsATapAway() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5))
        app.buttons["hub-describe"].tap()
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("egg sandwich")
        app.buttons["estimateButton"].tap()
        let oneMeal = app.buttons["One meal"]
        XCTAssertTrue(oneMeal.waitForExistence(timeout: 5), "the switch shows for several foods")
        XCTAssertTrue(app.buttons["Separate items"].isSelected, "opens on Separate items")
        XCTAssertTrue(app.buttons["check-Egg"].isSelected, "every food checked")
        XCTAssertTrue(app.buttons["logSelected"].label.hasPrefix("Add 2 to "), "Add 2 to <meal>")
        oneMeal.tap()
        XCTAssertEqual(app.textFields["mealName"].value as? String, "Egg sandwich")
        XCTAssertFalse(app.buttons["check-Egg"].exists, "no checkboxes in One meal")
        XCTAssertTrue(app.switches["saveToMyFoods"].exists)
        XCTAssertEqual(app.switches["saveToMyFoods"].value as? String, "0", "Save to My foods starts off")
        reveal(app.buttons["logSelected"]).tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
    }

    /// Several foods without a name together (and photos): no switch, the checkboxes as before.
    func testDescribeWithoutAMealNameHasNoSwitch() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5))
        app.buttons["hub-describe"].tap()
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.buttons["check-Egg"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["One meal"].exists)
    }

    /// TF2: chips say "selected" to VoiceOver, and a cleared search drops them at once.
    func testChipsAreSelectedAndGoWithAClearedSearch() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("banana")
        XCTAssertTrue(app.buttons["food-Banana"].waitForExistence(timeout: 5))
        app.buttons["sourcesToggle"].tap()
        let usda = app.buttons["source-usda"]
        XCTAssertTrue(usda.waitForExistence(timeout: 3))
        XCTAssertTrue(usda.isSelected)
        XCTAssertFalse(app.buttons["source-basic"].isSelected)
        app.buttons["Clear search"].tap()
        XCTAssertTrue(waitUntil(timeout: 0.25) { !usda.exists }, "gone with the search, not 300 ms later")
    }

    func testSourceChipsFilterTheResults() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("banana")
        XCTAssertTrue(app.buttons["food-Banana"].waitForExistence(timeout: 5), "USDA is on")
        XCTAssertFalse(app.buttons["food-Banana chips"].exists, "Basic is off by default")
        XCTAssertFalse(app.buttons["sourceHint"].exists, "USDA found one")
        let toggle = app.buttons["sourcesToggle"]
        XCTAssertTrue(toggle.label.contains("2 OF 3"), toggle.label)
        toggle.tap()
        let basic = app.buttons["source-basic"]
        XCTAssertTrue(basic.waitForExistence(timeout: 3))
        shot("tf-2-sources-open")
        basic.tap()
        XCTAssertTrue(app.buttons["food-Banana chips"].waitForExistence(timeout: 3))
        app.buttons["source-usda"].tap()
        XCTAssertTrue(waitUntil { !self.app.buttons["food-Banana"].exists })
        XCTAssertTrue(app.buttons["food-Banana chips"].exists)
    }

    func testSourcesRowRemembersOpen() {
        signedIn()
        openAction("Track Food")
        let toggle = app.buttons["sourcesToggle"]
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertFalse(toggle.exists, "nothing to choose from before a search")
        search.tap()
        search.typeText("banana")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "closed", "starts collapsed")
        toggle.tap()
        XCTAssertTrue(waitUntil { toggle.value as? String == "open" })
        closeSheet()
        openAction("Track Food")
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("banana")
        XCTAssertTrue(app.buttons["sourcesToggle"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["sourcesToggle"].value as? String, "open")
    }

    /// The amount screen shows the food, not the controls: "Serving  1 medium ›" opens the wheel; every nutrient is shown.
    /// Profile › Amount entry › Type it (this phone only), then back to the Dashboard.
    private func useTypedAmounts() {
        app.buttons["Profile"].firstMatch.tap()
        let typeIt = app.segmentedControls["settingsAmountEntry"].buttons["Type it"]
        XCTAssertTrue(typeIt.waitForExistence(timeout: 5))
        typeIt.tap()
        XCTAssertTrue(typeIt.isSelected)
        app.buttons["Done"].firstMatch.tap()
    }

    /// Typed: tapping Serving opens the box with the keyboard up and the number selected, so typing replaces it.
    func testTypedAmountLogs100Grams() {
        signedIn()
        useTypedAmounts()
        trackSearch("banana", pick: "Banana")
        let serving = app.buttons["servingRow"]
        XCTAssertTrue(serving.waitForExistence(timeout: 5))
        serving.tap()
        let field = app.textFields["amountField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertFalse(app.pickerWheels.firstMatch.exists, "no wheels in Type it")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "the keyboard is up at once")
        app.buttons["amountUnit"].firstMatch.tap()
        app.buttons["g"].firstMatch.tap()
        field.tap()
        field.typeText("100")
        XCTAssertTrue(waitUntil { (field.value as? String) == "100" }, "the old number was replaced, not added to (got \(field.value ?? "nil"))")
        XCTAssertTrue(waitUntil { self.app.staticTexts["previewCalories"].label == "About 89 calories" }, "100 g of a 118 g, 105-cal banana")
        shot("typed-100g")
        closeKeyboard()
        app.buttons["logButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
    }

    /// 1.1.1: while typing, the tab bar is hidden and the Add button sits right above it (no gap where the bar was)
    func testTabBarHidesWhileTyping() {
        signedIn()
        useTypedAmounts()
        app.buttons["My Foods"].tap()
        XCTAssertTrue(app.buttons["myFood-201"].waitForExistence(timeout: 5))
        app.buttons["myFood-201"].tap()
        let serving = app.buttons["servingRow"]
        XCTAssertTrue(serving.waitForExistence(timeout: 5))
        let add = app.buttons["logButton"]
        XCTAssertLessThan(add.frame.maxY, app.buttons["Goals"].frame.minY, "clear of the tab bar before typing")
        serving.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        XCTAssertTrue(waitUntil { add.frame.maxY <= keyboard.frame.minY && keyboard.frame.minY - add.frame.maxY < 40 },
                      "Add is right above the keyboard (\(add.frame.maxY) vs \(keyboard.frame.minY))")
        XCTAssertFalse(app.buttons["Goals"].isHittable, "the tab bar is out of the way")
        shot("typing-in-a-tab")
        closeKeyboard()
        XCTAssertTrue(waitUntil { self.app.buttons["Goals"].isHittable && add.frame.maxY < self.app.buttons["Goals"].frame.minY }, "the tab bar is back, and Add is clear of it")
    }

    /// Typed: editing a logged entry to an amount the wheels don't have.
    func testTypedAmountEditsEntry() {
        signedIn()
        useTypedAmounts()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.staticTexts["Greek yogurt"].waitForExistence(timeout: 5))
        app.staticTexts["Greek yogurt"].tap()
        XCTAssertTrue(app.navigationBars["Logged food"].waitForExistence(timeout: 3))
        app.buttons["servingRow"].tap()
        let field = app.textFields["amountField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "2")
        field.typeText("2.3")
        XCTAssertTrue(waitUntil { self.app.staticTexts["previewCalories"].label == "About 299 calories" }, "2.3 × 130")
        closeKeyboard()
        app.buttons["saveEntry"].tap()
        let edited = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "299")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
    }

    private func openWheel() {
        let serving = app.buttons["servingRow"]
        XCTAssertTrue(serving.waitForExistence(timeout: 5))
        if !app.pickerWheels.firstMatch.exists { serving.tap() }
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
    }

    func testTheAmountScreenShowsServingAndNutritionWithTheWheelClosed() {
        signedIn()
        trackSearch("banana", pick: "Banana")
        let serving = app.buttons["servingRow"]
        XCTAssertTrue(serving.waitForExistence(timeout: 5))
        XCTAssertFalse(app.pickerWheels.firstMatch.exists, "no wheel until Serving is tapped")
        XCTAssertTrue(app.descendants(matching: .any)["fact-calories"].exists, "the nutrition shows")
        shot("amount-screen-closed")
        serving.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "2")
        XCTAssertTrue(waitUntil { (self.app.buttons["servingRow"].value as? String)?.hasPrefix("2") == true }, "the row follows the wheel")
        XCTAssertTrue(waitUntil { self.app.descendants(matching: .any)["fact-calories"].label.contains("210") }, "and so does the nutrition")
        serving.tap()
        XCTAssertTrue(waitUntil { !self.app.pickerWheels.firstMatch.exists }, "tapping Serving again closes it")
    }

    func testTrackPrunesBySix() {
        signedIn()
        trackSearch("prunes", pick: "Prunes")
        openWheel()
        let wheels = app.pickerWheels
        wheels.element(boundBy: 2).adjust(toPickerWheelValue: "prune")
        wheels.element(boundBy: 0).adjust(toPickerWheelValue: "6")
        XCTAssertTrue(waitUntil { self.app.staticTexts["previewCalories"].label == "About 180 calories" }, "6 of a 5-prune 150-cal serving")
        shot("12-prunes-wheel")
        app.buttons["logButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { !self.app.buttons["logButton"].exists })
        closeSheet()
        app.buttons["Food Log"].tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "6 × 1 prune")).firstMatch
        XCTAssertTrue(reveal(row).waitForExistence(timeout: 5))
    }

    func testTrackFoodStaysOpenForTheNext() {
        signedIn()
        trackSearch("banana", pick: "Banana")
        app.buttons["logButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
        // the second food, without leaving the search
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { !self.app.buttons["logButton"].exists })
        search.tap()
        search.typeText("prunes")
        let prunes = app.buttons["food-Prunes"]
        XCTAssertTrue(prunes.waitForExistence(timeout: 5))
        prunes.tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5))
        app.buttons["logButton"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { !self.app.buttons["logButton"].exists })
        closeSheet()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(reveal(app.staticTexts["Banana"]).waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(app.staticTexts["Prunes"]).waitForExistence(timeout: 5))
    }

    // MARK: - L2: meals always there with Add; quick foods one tap away; the bookmark

    private func label(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", text)).firstMatch
    }

    /// Scrolls up until the element is on screen and tappable (lists only build the rows they show).
    /// Scrolls a long page (Profile) a little at a time until the row is fully on screen and the page is still.
    private func scrollTo(_ element: XCUIElement) -> XCUIElement {
        for _ in 0..<12 where !(element.exists && element.isHittable && element.frame.maxY < 800) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: .default, thenHoldForDuration: 0.2)
        }
        return element
    }

    private func reveal(_ element: XCUIElement) -> XCUIElement {
        for _ in 0..<5 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        return element
    }

    /// Scrolls up in short drags until the element sits above the tab bar (and the ⊕ over it). XCUITest still calls an
    /// element under the bar hittable, and a tap there lands on the bar.
    private func clearOfTabBar(_ element: XCUIElement) -> XCUIElement {
        let bottom = app.windows.firstMatch.frame.maxY - 150
        for _ in 0..<10 where !(element.exists && element.isHittable && element.frame.maxY < bottom) {
            // along the edge, beside the cards: a slow drag that starts on a chart picks a bar instead of scrolling
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: .default, thenHoldForDuration: 0.2)
        }
        return element
    }

    private func openDinnerFromTheFoodLog() {
        app.buttons["Food Log"].tap()
        let add = app.buttons["addTo-dinner"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "an empty meal still shows, with its Add")
        add.tap()
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5))
    }

    /// The amount screen picks the meal with four pills at the bottom (no Meal dropdown); the Log button names it.
    func testAmountScreenMealPills() {
        signedIn()
        openDinnerFromTheFoodLog()
        trackSearchHere("banana", pick: "Banana")
        let dinner = app.buttons["mealPill-dinner"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 3))
        XCTAssertTrue(dinner.isSelected, "opened from Dinner's Add")
        for meal in ["breakfast", "lunch", "snacks"] {
            XCTAssertTrue(app.buttons["mealPill-\(meal)"].exists, "missing \(meal)")
            XCTAssertFalse(app.buttons["mealPill-\(meal)"].isSelected)
        }
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Meal")).firstMatch.exists, "the dropdown is gone")
        let log = app.buttons["logButton"]
        XCTAssertEqual(log.label, "Add to Dinner")
        app.buttons["mealPill-lunch"].tap()
        XCTAssertTrue(waitUntil { self.app.buttons["mealPill-lunch"].isSelected && log.label == "Add to Lunch" })
        XCTAssertFalse(dinner.isSelected)
        shot("9-meal-pills")
        log.tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
    }

    /// Restaurant tags: long-press a Food Log entry › "Treat Fage as a restaurant" → its brand shows as a restaurant tag.
    func testLongPressMarksABrandAsARestaurant() {
        signedIn()
        app.buttons["Food Log"].tap()
        let yogurt = label("Greek yogurt").exists ? label("Greek yogurt") : app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Greek yogurt")).firstMatch
        XCTAssertTrue(yogurt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Restaurant: Fage")).firstMatch.exists)
        yogurt.press(forDuration: 1.2)
        let treat = app.buttons["Treat Fage as a restaurant"]
        XCTAssertTrue(treat.waitForExistence(timeout: 3))
        treat.tap()
        let tag = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Restaurant: Fage")).firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "the brand shows as a restaurant")
        shot("10-restaurant-tag")
        // and back
        tag.press(forDuration: 1.2)
        let not = app.buttons["Fage is not a restaurant"]
        XCTAssertTrue(not.waitForExistence(timeout: 3))
        not.tap()
        XCTAssertTrue(waitUntil { !tag.exists }, "plain brand again")
    }

    func testEmptyMealsHaveAddAndOpenInThatMeal() {
        signedIn()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.buttons["addTo-dinner"].waitForExistence(timeout: 5))
        XCTAssertFalse(label("Nothing logged yet — tap + to track food").exists)
        shot("15-food-log-add")
        app.buttons["addTo-dinner"].tap()
        let meal = app.buttons["mealPill-dinner"]
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertTrue(meal.isSelected, "Track Food opens in Dinner")
    }

    /// 2026-12-07: the meal bar is on Scan, Photo and Describe too, and the food lists on Scan and Describe (Photo has
    /// none, 2026-12-08); + there adds to the chosen meal.
    func testMealBarAndListsOnEveryAddScreen() {
        signedIn()
        for action in ["Scan Food", "Photo", "Describe Food"] {
            openAction(action)
            let dinner = app.buttons["mealPill-dinner"]
            XCTAssertTrue(dinner.waitForExistence(timeout: 5), action)
            dinner.tap()
            XCTAssertTrue(waitUntil { dinner.isSelected }, action)
            if action == "Photo" {
                XCTAssertTrue(app.textFields["photoNote"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["foodTab-recents"].waitForExistence(timeout: 2), "no lists on Photo")
            } else {
                XCTAssertTrue(app.buttons["foodTab-recents"].waitForExistence(timeout: 5), action)
                XCTAssertTrue(app.buttons["quickAdd-Pasta"].waitForExistence(timeout: 5), "\(action): yesterday's dinner")
            }
            XCTAssertFalse(app.buttons["sourcesToggle"].exists)
            shot("mealbar-\(action)")
            closeSheet()
        }
    }

    /// 2026-12-08: Profile › Show food lists on: Scan Food and Describe Food each on or off; Track Food keeps its lists.
    func testFoodListsCanBeHiddenOnScanAndDescribe() {
        signedIn()
        app.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        for id in ["foodLists-scan", "foodLists-describe"] {
            let toggle = reveal(app.switches[id])
            XCTAssertEqual(toggle.value as? String, "1", "\(id) starts on")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil { toggle.value as? String == "0" }, id)
        }
        shot("food-lists-settings")
        app.buttons["Done"].firstMatch.tap()
        for (action, field) in [("Scan Food", "barcodeField"), ("Describe Food", "describeField")] {
            openAction(action)
            XCTAssertTrue(app.textFields[field].waitForExistence(timeout: 5), action)
            XCTAssertFalse(app.buttons["foodTab-recents"].waitForExistence(timeout: 2), "\(action): hidden")
            XCTAssertTrue(app.buttons["mealPill-dinner"].exists, "\(action): the meal bar stays")
            shot("food-lists-off-\(action)")
            closeSheet()
        }
        openAction("Track Food")
        XCTAssertTrue(app.buttons["foodTab-recents"].waitForExistence(timeout: 5), "Track Food keeps them")
    }

    func testPlusLogsFromSameAsYesterdayAndLogAll() {
        signedIn()
        openDinnerFromTheFoodLog()
        XCTAssertTrue(label("Same as yesterday").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quickAdd-Pasta"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quickAdd-Plate estimate"].exists)
        shot("16-quick-sections")
        app.buttons["quickAdd-Pasta"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        app.buttons["logAllYesterday"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        closeSheet()
        // The Food Log's header (strip and summary) is taller now: Dinner's rows may be below the fold
        XCTAssertTrue(app.staticTexts["Pasta"].waitForExistence(timeout: 5) || reveal(app.staticTexts["Pasta"]).exists)
        XCTAssertTrue(reveal(app.staticTexts["Plate estimate"]).exists)
    }

    func testBookmarkMakesAFavorite() {
        signedIn()
        trackSearch("prunes", pick: "Prunes")
        let bookmark = app.buttons["bookmark"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        XCTAssertEqual(bookmark.label, "Add to Favorites")
        bookmark.tap()
        XCTAssertTrue(waitUntil { bookmark.label == "Remove from Favorites" })
        shot("17-bookmark")
        app.navigationBars.buttons.element(boundBy: 0).tap() // Back to the search
        let clear = app.buttons["Clear search"]
        if clear.waitForExistence(timeout: 3) { clear.tap() }
        let favorites = app.buttons["foodTab-favorites"]
        XCTAssertTrue(favorites.waitForExistence(timeout: 5))
        favorites.tap()
        XCTAssertTrue(app.buttons["quickAdd-Prunes"].waitForExistence(timeout: 5))
        shot("17-favorites-tab")
        app.buttons["star-Prunes"].tap() // one tap takes it off
        XCTAssertTrue(waitUntil { !self.app.buttons["quickAdd-Prunes"].exists })
    }

    /// 2026-12-07: the Quick meals tab; + logs the whole meal.
    func testQuickMealsTabLogsAWholeMeal() {
        signedIn()
        openDinnerFromTheFoodLog()
        XCTAssertTrue(app.buttons["foodTab-recents"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["foodTab-recents"].isSelected, "opens on Recents")
        app.buttons["foodTab-meals"].tap()
        let plus = app.buttons["quickAdd-Usual breakfast"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        shot("17-quick-meals-tab")
        plus.tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        closeSheet()
        XCTAssertTrue(reveal(app.staticTexts["Coffee"]).waitForExistence(timeout: 5))
    }

    /// CR-2: Recipes and My Foods tabs in Track Food. A recipe opens the usual Track screen and logs to the meal; My
    /// Foods lists the foods you created, not corrections.
    func testRecipesAndMyFoodsTabs() {
        signedIn()
        openDinnerFromTheFoodLog()
        XCTAssertTrue(app.buttons["foodTab-recents"].waitForExistence(timeout: 5))
        app.buttons["foodTab-mine"].tap()
        XCTAssertTrue(app.buttons["food-Oat bars"].waitForExistence(timeout: 5), "a food you created")
        XCTAssertFalse(app.buttons["food-Banana (mine)"].exists, "a correction isn't a food you created")
        shot("17b-my-foods-tab")
        app.buttons["foodTab-recipes"].tap()
        let chili = app.buttons["food-Chili"]
        XCTAssertTrue(chili.waitForExistence(timeout: 5))
        shot("17c-recipes-tab")
        chili.tap()
        let log = app.buttons["logButton"]
        XCTAssertTrue(log.waitForExistence(timeout: 5), "the usual Track screen, with Add")
        log.tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
    }

    func testAFailedQuickLogSaysSo() {
        signedIn()
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.buttons["addTo-lunch"].waitForExistence(timeout: 5))
        app.buttons["addTo-lunch"].tap()
        XCTAssertTrue(app.buttons["quickAdd-Broken bar"].waitForExistence(timeout: 5))
        app.buttons["quickAdd-Broken bar"].firstMatch.tap()
        XCTAssertTrue(label("That entry can't be copied").waitForExistence(timeout: 5), "the error shows on the quick screen")
    }

    func testAMealChosenInsideDescribeComesBackToTheSearch() {
        signedIn()
        openDinnerFromTheFoodLog()
        let field = app.textFields["describeField"]
        let describe = app.buttons["hub-describe"]
        XCTAssertTrue(describe.waitForExistence(timeout: 5))
        for _ in 0..<2 where !field.exists { // a tap while the sheet is still rising can be lost
            if describe.isHittable { describe.tap() }
            _ = field.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.buttons["logSelected"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mealPill-dinner"].isSelected, "Track Food's meal")
        app.buttons["mealPill-snacks"].tap()
        XCTAssertTrue(waitUntil { self.app.buttons["mealPill-snacks"].isSelected })
        // Back (not Close): the Describe Food bar has both, and other bars sit behind the sheet
        app.navigationBars["Describe Food"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5), "back on the search, sheet still open")
        let inSnacks = waitUntil { self.app.buttons["mealPill-snacks"].isSelected }
        if !inSnacks, let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? app.debugDescription.write(toFile: dir + "/meal-tree.txt", atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(inSnacks, "the search is in Snacks now")
        XCTAssertTrue(reveal(app.buttons["quickAdd-Banana"]).waitForExistence(timeout: 5))
        app.buttons["quickAdd-Banana"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 5))
        closeSheet()
        XCTAssertTrue(app.buttons["addTo-breakfast"].waitForExistence(timeout: 5))
        let banana = reveal(app.staticTexts["Banana"]) // Snacks is below the fold
        XCTAssertTrue(banana.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(banana.frame.minY, app.buttons["addTo-dinner"].frame.minY, "under Snacks, after Dinner")
    }

    // MARK: - L2: Track Food is the hub for Photo, Scan and Describe; the (+) menu doesn't overlap

    func testHubOpensScanInsideTrackFoodAndBack() {
        signedIn()
        openAction("Track Food")
        XCTAssertTrue(app.buttons["hub-scan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["hub-photo"].exists)
        XCTAssertTrue(app.buttons["hub-describe"].exists)
        shot("18-hub")
        app.buttons["hub-scan"].tap()
        XCTAssertTrue(app.textFields["barcodeField"].waitForExistence(timeout: 5) || app.otherElements["scanner"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap() // Back
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5), "back on the search, the sheet still open")
        XCTAssertTrue(app.buttons["hub-scan"].exists)
    }

    func testDescribeInTheHubLogsIntoTheChosenMealAndComesBack() {
        signedIn()
        openDinnerFromTheFoodLog()
        app.buttons["hub-describe"].tap()
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.buttons["check-Egg"].waitForExistence(timeout: 5))
        reveal(app.buttons["logSelected"]).tap() // below the fold under the taller header (with the Add a food row)
        XCTAssertTrue(added().waitForExistence(timeout: 5), "back on the search")
        XCTAssertTrue(app.textFields["trackSearch"].waitForExistence(timeout: 5))
        closeSheet()
        XCTAssertTrue(app.staticTexts["Egg"].waitForExistence(timeout: 5))
        let dinner = reveal(app.buttons["addTo-dinner"]) // below the fold under the taller header
        XCTAssertTrue(dinner.exists)
        XCTAssertLessThan(app.staticTexts["Egg"].frame.minY, dinner.frame.minY, "logged under Dinner, above its Add")
        XCTAssertGreaterThan(app.staticTexts["Egg"].frame.minY, app.buttons["addTo-lunch"].frame.minY)
    }

    func testQuickAddMenuButtonsDontOverlap() {
        signedIn()
        app.buttons["Quick add"].tap()
        let titles = ["Track Food", "Scan Food", "Photo", "Describe Food"]
        XCTAssertTrue(app.buttons["Describe Food"].waitForExistence(timeout: 3))
        sleep(1) // the fan-out animation
        shot("3-quick-add")
        let frames = titles.map { app.buttons[$0].frame }
        for i in frames.indices {
            for j in frames.indices where j > i {
                XCTAssertFalse(frames[i].intersects(frames[j]), "\(titles[i]) overlaps \(titles[j])")
            }
        }
    }

    // MARK: - Today polish: the day strip, the month calendar, the Food Log summary

    private func dayString(_ offset: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: offset, to: Date())!
        let p = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }

    func testStripSelectsADayAndTheCalendarJumps() {
        signedIn()
        app.buttons["Food Log"].tap()
        let header = app.buttons["dayHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertEqual(header.label, "Today")
        let yesterday = app.buttons["day-\(dayString(-1))"]
        XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        yesterday.tap()
        XCTAssertTrue(waitUntil { header.label != "Today" }, "the header shows the chosen day")
        shot("21-strip")
        header.tap()
        XCTAssertTrue(app.datePickers["dayCalendar"].waitForExistence(timeout: 5))
        shot("22-calendar")
        app.buttons["todayInCalendar"].tap()
        XCTAssertTrue(waitUntil { header.label == "Today" })
    }

    func testNoArrowsRemain() {
        signedIn()
        XCTAssertTrue(app.buttons["dayHeader"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Previous week"].exists)
        XCTAssertFalse(app.buttons["Next week"].exists)
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.buttons["dayHeader"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Previous day"].exists)
        XCTAssertFalse(app.buttons["Next day"].exists)
    }

    func testFoodLogSummaryShowsWhatsLeft() {
        signedIn()
        app.buttons["Food Log"].tap()
        let summary = app.descendants(matching: .any)["logSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("1,138 eaten"), summary.label)
        XCTAssertTrue(summary.label.contains("862 left"), summary.label)
        shot("23-log-summary")
    }

    func testTomorrowCanBeChosenToPreLog() {
        signedIn()
        app.buttons["Food Log"].tap()
        let tomorrow = app.buttons["day-\(dayString(1))"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        XCTAssertTrue(tomorrow.isEnabled)
        tomorrow.tap()
        XCTAssertTrue(waitUntil { self.app.buttons["dayHeader"].label != "Today" }, "the header shows tomorrow")
        XCTAssertFalse(app.buttons["day-\(dayString(8))"].exists && app.buttons["day-\(dayString(8))"].isEnabled)
        shot("35-tomorrow")
        openDinnerFromTheFoodLog()
        trackSearchHere("banana", pick: "Banana")
        app.buttons["logButton"].tap()
        closeSheet()
        XCTAssertTrue(waitUntil { self.reveal(self.label("Banana")).exists }, "logged on tomorrow")
    }

    func testFutureDayDisablesWaterWeightAndShot() {
        signedIn()
        let tomorrow = app.buttons["day-\(dayString(1))"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        tomorrow.tap()
        let hint = app.staticTexts.matching(identifier: "futureHint").firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.label, "That day hasn't happened yet")
        let water = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add ")).firstMatch
        XCTAssertTrue(water.exists)
        XCTAssertFalse(water.isEnabled)
        XCTAssertFalse(reveal(app.buttons["Log weight"]).isEnabled)
        XCTAssertFalse(reveal(app.buttons["Log shot"]).isEnabled)
    }

    func testAFailedDayShowsWhyInTheFoodLog() {
        signedIn()
        app.buttons["Food Log"].tap()
        let chip = app.buttons["day-\(dayString(-3))"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(label("ByteSize didn't answer").waitForExistence(timeout: 5), "not a silently empty day")
        XCTAssertTrue(app.buttons["retryDay"].exists)
    }

    func testOverviewExpandsToDailyTotals() {
        signedIn()
        let chevron = app.buttons["overviewChevron"]
        XCTAssertTrue(chevron.waitForExistence(timeout: 5))
        if chevron.label == "Hide daily totals" { chevron.tap() } // the open state is remembered between launches
        XCTAssertTrue(waitUntil { chevron.label == "Show daily totals" })
        XCTAssertFalse(app.staticTexts["Carbs"].exists, "collapsed: no carbs and fat row")
        chevron.tap()
        let sugar = app.staticTexts["Sugar"] // only in the daily totals
        XCTAssertTrue(sugar.waitForExistence(timeout: 3))
        for name in ["Calories", "Carbs", "Fat", "Sodium"] {
            XCTAssertTrue(app.staticTexts[name].exists, "\(name) in the daily totals")
        }
        shot("24-overview-expanded")
        XCTAssertEqual(chevron.label, "Hide daily totals")
        chevron.tap()
        XCTAssertTrue(waitUntil { !sugar.exists })
    }

    func testLogShotWithDoseDateAndNote() {
        signedIn()
        let log = reveal(app.buttons["Log shot"])
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        let dose = app.buttons["shotDose"]
        XCTAssertTrue(dose.waitForExistence(timeout: 5))
        XCTAssertTrue(app.datePickers["shotDate"].exists)
        dose.tap()
        app.buttons["7.5 mg"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["currentDoseNote"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["currentDoseNote"].label, "This becomes your current dose")
        let note = app.textFields["shotNote"].exists ? app.textFields["shotNote"] : app.textViews["shotNote"]
        note.tap()
        note.typeText("left side sore")
        shot("25-log-shot")
        app.buttons["saveShot"].tap()
        let last = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "7.5 mg")).firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 5), "the card's Last: line shows the new dose")
    }

    func testSettingsDivider() {
        signedIn()
        app.buttons["Profile"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Theme")).firstMatch.waitForExistence(timeout: 5))
        shot("26-settings") // checked by eye: the separator between Theme and Appearance spans the row
    }

    func testBigAmountAsks() {
        signedIn()
        trackSearch("banana", pick: "Banana")
        openWheel()
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "20")
        app.buttons["logButton"].tap()
        let ask = app.alerts["That's a lot — log 2,100 cal of Banana?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        shot("13-big-amount")
        ask.buttons["Change"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["addedToast"].exists, "nothing logged")
        XCTAssertTrue(app.buttons["logButton"].exists, "still choosing")
    }

    func testScanReturnsToTheCamera() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        openScanned("Banana")
        let log = app.buttons["logButton"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        // SPEC-16: back to the scanner for the next barcode
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["barcodeField"].exists)
        shot("14-scan-again")
    }

    /// 2026-11-22: the sources disagree on a barcode: a short list; picking one opens it; None of these offers the label.
    func testABarcodeTheSourcesDisagreeOnGivesAShortList() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() } // a first tap can miss while the sheet settles
        field.typeText("0018400312944")
        app.buttons["lookUpBarcode"].tap()
        XCTAssertTrue(app.buttons["choice-Cappuccino mix"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choice-Hills bros"].exists)
        XCTAssertTrue(app.buttons["createCustomFood"].exists, "Not right? Create custom food, at the bottom")
        XCTAssertTrue(app.buttons["quickAdd-Cappuccino mix"].exists, "each choice can be logged with +")
        app.buttons["choice-Cappuccino mix"].tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5), "the picked product opens")
    }

    func testTypedBarcodeNotFoundOffersLabel() {
        signedIn()
        openAction("Scan Food")
        // The simulator has no camera: say so, and offer typing
        XCTAssertTrue(app.staticTexts["Camera isn't available — type the barcode instead"].waitForExistence(timeout: 5))
        let field = app.textFields["barcodeField"]
        field.tap()
        field.typeText("0099999999999")
        app.buttons["lookUpBarcode"].tap()
        XCTAssertTrue(app.staticTexts["We don't know this barcode yet"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["createCustomFood"].exists, "it can be made a custom food")
        shot("9-scan-unknown")
    }

    /// SPEC-21: Describe Food's ⓧ clears the text (and the list) without backspacing.
    func testDescribeClearButtonEmptiesTheField() {
        signedIn()
        openAction("Describe Food")
        let field = app.textFields["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Clear description"].exists, "nothing to clear yet")
        field.tap()
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.buttons["logSelected"].waitForExistence(timeout: 5))
        app.buttons["Clear description"].tap()
        XCTAssertTrue(waitUntil { (field.value as? String ?? "").isEmpty || field.value as? String == field.placeholderValue })
        XCTAssertTrue(waitUntil { !self.app.buttons["logSelected"].exists }, "the old list goes too")
    }

    func testDescribeLogsItems() {
        signedIn()
        openAction("Describe Food")
        let field = app.textFields["describeField"].exists ? app.textFields["describeField"] : app.textViews["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item-Egg"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["item-Toast"].exists)
        XCTAssertTrue(app.staticTexts["2 × 1 large egg · ≈ 144 cal"].exists)
        shot("10-describe")
        app.buttons["logSelected"].tap()
        XCTAssertTrue(waitUntil { !self.app.buttons["logSelected"].exists }, "the sheet closes")
        app.buttons["Food Log"].tap()
        XCTAssertTrue(app.buttons["addTo-breakfast"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(app.staticTexts["Egg"]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Toast"].exists)
        // Each log row reads as one element: "Egg, AI estimated, …"
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Egg' AND label CONTAINS 'AI estimated'")).firstMatch.exists, "marked AI")
        shot("11-log-with-ai")
    }

    // MARK: - I4 Goals

    /// 1.1.0: carbs, fat and the limits are listed with the other targets (read only)
    func testGoalsListsNutrientTargets() {
        signedIn()
        openGoals()
        XCTAssertTrue(app.staticTexts["127–226 g"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Added sugar"].exists)
        XCTAssertTrue(app.staticTexts["Under 2,300 mg"].exists)
        shot("45-goals-nutrient-targets")
    }

    private func openGoals() {
        app.buttons["Goals"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["goalsTargets"].waitForExistence(timeout: 5))
    }

    private func logWeightOnGoals(_ text: String) {
        let button = reveal(app.buttons["logWeight"])
        button.tap()
        let field = app.textFields["weightField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let current = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
        app.buttons["saveWeight"].tap()
        XCTAssertTrue(waitUntil { !field.exists }, "the sheet closes after saving")
    }

    func testGoalsShowTargetsGoalsAndChart() {
        signedIn()
        openGoals()
        XCTAssertTrue(label("Goals and targets are managed in the ByteSize web app.").exists)
        let goal = app.descendants(matching: .any)["goal-1"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertTrue(goal.label.contains("3 of 5 days this week"), goal.label)
        // Est. goal date sits under the goal weight in Targets
        let estimate = app.descendants(matching: .any)["goalEstimate"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 5))
        XCTAssertTrue(estimate.label.contains("Est. goal date"), estimate.label)
        XCTAssertTrue(estimate.label.contains("Between"), estimate.label)
        XCTAssertTrue(reveal(app.descendants(matching: .any)["weightChart"]).exists)
        // Under the chart: Start · Current · Lost (no Trend, no Goal date)
        XCTAssertTrue(reveal(app.descendants(matching: .any)["stat-Current"]).label.contains("181.4 lb"))
        XCTAssertTrue(app.descendants(matching: .any)["stat-Start"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["stat-Trend"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["stat-Goal date"].exists)
        // Lost by the scale (88 → 82.28 kg: 12.6 lb) with the trend figure under it (0.3 kg more: 11.9 lb)
        let lost = reveal(app.descendants(matching: .any)["stat-Lost"]) // under the chart
        XCTAssertTrue(lost.waitForExistence(timeout: 5))
        XCTAssertTrue(lost.label.contains("12.6 lb"), lost.label)
        XCTAssertTrue(lost.label.contains("11.9 lb by trend"), lost.label)
        app.buttons["range-All"].tap()
        shot("31-goals")
        // The last weigh-in has its own card: from Apple Health, down 2.7 lb (83.5 → 82.28 kg)
        let last = reveal(app.descendants(matching: .any)["history-\(dayString(-1))"])
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(label("Last weigh-in").exists)
        XCTAssertTrue(last.label.contains("From Apple Health"), last.label)
        XCTAssertTrue(last.label.contains("down 2.7 lb"), last.label)
        // Recent: a gain is red "up", no change is "no change 0.0 lb", a typed one has no Health mark
        let gain = reveal(app.descendants(matching: .any)["history-\(dayString(-9))"])
        XCTAssertTrue(gain.label.contains("up 1.1 lb"), gain.label)
        XCTAssertFalse(gain.label.contains("From Apple Health"), gain.label)
        let same = reveal(app.descendants(matching: .any)["history-\(dayString(-12))"])
        XCTAssertTrue(same.label.contains("no change 0.0 lb"), same.label)
        shot("31b-goals-history")
    }

    func testLogWeightAddsToHistory() {
        signedIn()
        openGoals()
        logWeightOnGoals("180")
        let row = reveal(app.descendants(matching: .any)["history-\(dayString(0))"])
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("180.0 lb"), row.label)
    }

    func testSwipeDeletesAWeighIn() {
        signedIn()
        openGoals()
        let toggle = reveal(app.buttons["historyToggle"])
        app.swipeUp() // to the end: the tab bar covers the last rows until then
        app.swipeUp()
        toggle.tap() // the oldest is past the last five
        let oldest = app.descendants(matching: .any)["history-\(dayString(-60))"]
        // The weigh-in cards are tall: scroll until the oldest is clear of the tab bar, not just on screen
        let tabTop = app.buttons["Goals"].frame.minY // the app draws its own tab bar
        for _ in 0..<6 where !(oldest.exists && oldest.isHittable && oldest.frame.maxY < tabTop) { app.swipeUp() }
        XCTAssertTrue(oldest.exists)
        oldest.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(waitUntil { !oldest.exists }, "the weigh-in is gone")
    }

    func testADashboardWeighInShowsOnGoals() {
        signedIn()
        openGoals() // loaded once before the weigh-in
        app.buttons["Dashboard"].tap()
        reveal(app.buttons["Log weight"]).tap()
        let field = app.textFields["Weight"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let current = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "177")
        app.buttons["Save"].tap()
        XCTAssertTrue(waitUntil { !field.exists })
        openGoals()
        let row = reveal(app.descendants(matching: .any)["history-\(dayString(0))"])
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { row.label.contains("177.0 lb") }, row.label)
    }

    func testLogWeightUsesTodayEvenWhenTomorrowIsPicked() {
        signedIn()
        app.buttons["Food Log"].tap()
        let tomorrow = app.buttons["day-\(dayString(1))"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        tomorrow.tap()
        openGoals()
        reveal(app.buttons["logWeight"]).tap()
        XCTAssertTrue(app.textFields["weightField"].waitForExistence(timeout: 5))
        shot("32-log-weight")
        app.buttons["Cancel"].tap()
        logWeightOnGoals("179")
        let row = reveal(app.descendants(matching: .any)["history-\(dayString(0))"])
        XCTAssertTrue(row.waitForExistence(timeout: 5), "saved on today, not the picked day")
        XCTAssertFalse(app.descendants(matching: .any)["history-\(dayString(1))"].exists)
    }

    // MARK: - I4 My Foods

    private func openMyFoods() {
        app.buttons["My Foods"].tap()
        XCTAssertTrue(app.buttons["filter-all"].waitForExistence(timeout: 5))
    }

    private func foodLogShows(_ name: String) -> Bool {
        app.buttons["Food Log"].tap()
        let entry = label(name)
        return waitUntil { self.reveal(entry).exists }
    }

    /// CR-1: a saved recipe's Track screen lists its ingredients and Fiber; Edit opens the recipe editor, an
    /// ingredient's amount is chosen on "Choose an amount", and after Save the Track screen shows the new numbers.
    func testARecipesTrackScreenListsItsIngredientsAndEdits() {
        signedIn()
        openMyFoods()
        app.buttons["filter-recipes"].tap()
        let chili = app.buttons["myFood-203"]
        XCTAssertTrue(chili.waitForExistence(timeout: 5))
        chili.tap()
        let beans = app.descendants(matching: .any)["ingredient-Beans"]
        XCTAssertTrue(beans.waitForExistence(timeout: 5), "the ingredients are listed")
        XCTAssertTrue(beans.label.contains("2 × 1 cup") && beans.label.contains("410 cal"), "with amount and calories (got \(beans.label))")
        XCTAssertTrue(app.descendants(matching: .any)["fact-fiber_g"].exists, "Fiber shows, as on New recipe")
        XCTAssertEqual(app.staticTexts["previewCalories"].label, "About 410 calories")
        shot("37-recipe-track")
        app.buttons["editRecipe"].tap()
        XCTAssertTrue(app.navigationBars["Edit recipe"].waitForExistence(timeout: 5), "the recipe editor")
        let row = app.buttons["editItem-Beans"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Choose an amount"].waitForExistence(timeout: 5))
        let wheel = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "1")
        app.buttons["itemAmountDone"].tap()
        app.buttons["saveRecipe"].tap()
        XCTAssertTrue(waitUntil { self.app.staticTexts["previewCalories"].label == "About 205 calories" }, "the Track screen's totals follow the edit")
        XCTAssertTrue(waitUntil { self.app.descendants(matching: .any)["ingredient-Beans"].label.contains("205 cal") }, "and so do its ingredients")
    }

    func testMyFoodsFiltersAndLogsARecipe() {
        signedIn()
        openMyFoods()
        app.buttons["filter-recipes"].tap()
        let chili = app.buttons["myFood-203"]
        XCTAssertTrue(chili.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { !self.app.buttons["myFood-201"].exists }, "only recipes")
        shot("33-my-foods")
        chili.tap()
        let log = app.buttons["logButton"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        let back = app.buttons["filter-all"].waitForExistence(timeout: 5)
        if !back { try? app.debugDescription.write(toFile: "/tmp/bs-recipe-tree.txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(back, "back on the list after logging")
        XCTAssertTrue(foodLogShows("Chili"))
    }

    /// 2026-12-07: a quick meal's foods have no check marks: swipe or open one to delete it, add another, then log it all.
    func testQuickMealChangesItsFoodsAndLogs() {
        signedIn()
        openMyFoods()
        app.buttons["filter-meals"].tap()
        let meal = app.buttons["myFood-204"]
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()
        let toast = app.buttons["editItem-Toast"], eggs = app.buttons["editItem-Eggs"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mealPill-lunch"].exists, "the meal bar")
        shot("34-quick-meal")
        toast.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(waitUntil { !toast.exists })
        app.buttons["addItem"].tap()
        type("pickerSearch", "ban")
        XCTAssertTrue(app.buttons["pick-Banana"].waitForExistence(timeout: 5))
        app.buttons["pick-Banana"].tap()
        XCTAssertTrue(app.buttons["addPicked"].waitForExistence(timeout: 5))
        app.buttons["addPicked"].tap()
        XCTAssertTrue(app.buttons["editItem-Banana"].waitForExistence(timeout: 5), "added to the quick meal")
        eggs.tap()
        XCTAssertTrue(app.buttons["editItemFood"].waitForExistence(timeout: 5))
        shot("35-quick-meal-food")
        app.buttons["deleteItem"].tap()
        XCTAssertTrue(waitUntil { !eggs.exists && self.app.buttons["logMeal"].exists }, "deleted, back on the meal")
        app.buttons["logMeal"].tap()
        XCTAssertTrue(app.buttons["filter-all"].waitForExistence(timeout: 5), "back on the list after logging")
        XCTAssertTrue(foodLogShows("Coffee"))
        XCTAssertFalse(label("Toast").exists)
    }

    /// CR-4 R4.2: My edits is your corrections and the foods you created, not recipes or quick meals
    func testMyEditsShowsCorrectionsAndFoodsYouCreated() {
        signedIn()
        openMyFoods()
        app.buttons["filter-edits"].tap()
        XCTAssertTrue(app.buttons["myFood-202"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { !self.app.buttons["myFood-203"].exists && !self.app.buttons["myFood-204"].exists }, "no recipes or quick meals")
        XCTAssertTrue(app.buttons["myFood-201"].exists, "a food you created")
    }

    func testSearchFindsAFood() {
        signedIn()
        openMyFoods()
        let search = app.textFields["myFoodsSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("oat")
        XCTAssertTrue(waitUntil { self.app.buttons["myFood-201"].exists && !self.app.buttons["myFood-203"].exists })
    }

    // MARK: - I5 Apple Health

    func testHealthSwitchSyncsAWeighIn() {
        app.terminate()
        app.launchArguments.append("-UITestFakeHealth")
        app.launch()
        signedIn()
        app.buttons["Profile"].firstMatch.tap()
        let weight = app.switches["health-weight"]
        XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollTo(weight).exists)
        weight.switches.firstMatch.tap()
        let status = app.descendants(matching: .any)["healthStatus"]
        _ = scrollTo(status) // under the switches, below the Settings section
        XCTAssertTrue(waitUntil(timeout: 8) { status.exists && status.label.contains("1 weigh-in") }, status.exists ? status.label : "no status")
        shot("41-health")
        app.buttons["Done"].tap()
        XCTAssertTrue(waitUntil(timeout: 8) { self.label("176.4 lb").exists }, "the Dashboard weight card shows the Health weigh-in")
    }

    func testTheDayStripSitsTheSameOnDashboardAndFoodLog() {
        signedIn()
        let header = app.buttons["dayHeader"]
        let chip = app.buttons["day-\(dayString(0))"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        let onDashboard = (header.frame, chip.frame)
        app.buttons["Food Log"].tap()
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 3) { chip.exists })
        shot("42-strip-food-log")
        XCTAssertEqual(header.frame.minY, onDashboard.0.minY, accuracy: 1, "the header doesn't drop between tabs")
        XCTAssertEqual(chip.frame.minY, onDashboard.1.minY, accuracy: 1)
        XCTAssertEqual(chip.frame.height, onDashboard.1.height, accuracy: 1)
        XCTAssertEqual(header.frame.midX, onDashboard.0.midX, accuracy: 1)
    }

    /// Every day chip on screen is whole: none cut off at the strip's edges (on the Dashboard, the Food Log, and after a swipe).
    private func assertWholeChips(_ place: String) {
        let row = app.scrollViews["dayStripRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let bounds = row.frame
        var whole = 0
        for offset in -12...12 {
            let chip = app.buttons["day-\(dayString(offset))"]
            guard chip.exists else { continue }
            let f = chip.frame
            guard f.maxX > bounds.minX + 0.5, f.minX < bounds.maxX - 0.5 else { continue } // off screen (any sliver counts as shown)
            XCTAssertGreaterThanOrEqual(f.minX, bounds.minX - 0.5, "\(place): day \(offset) is cut off on the left")
            XCTAssertLessThanOrEqual(f.maxX, bounds.maxX + 0.5, "\(place): day \(offset) is cut off on the right")
            whole += 1
        }
        XCTAssertEqual(whole, 7, "\(place): seven whole days show")
    }

    func testTheDayStripNeverCutsADayOff() {
        signedIn()
        assertWholeChips("Dashboard")
        app.scrollViews["dayStripRow"].swipeRight()
        sleep(1)
        assertWholeChips("Dashboard after a swipe")
        app.buttons["Food Log"].tap()
        assertWholeChips("Food Log")
    }

    // MARK: - R1 results screen

    private func describeTwoFoods() {
        signedIn()
        openAction("Describe Food")
        let field = app.textFields["describeField"].exists ? app.textFields["describeField"] : app.textViews["describeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("2 eggs and toast")
        app.buttons["estimateButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item-Toast"].waitForExistence(timeout: 5))
    }

    private func photoTwoFoods() {
        signedIn()
        openAction("Photo")
        XCTAssertTrue(app.buttons["testPhoto"].waitForExistence(timeout: 5))
        app.buttons["testPhoto"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item-Toast"].waitForExistence(timeout: 5))
    }

    /// The owner's bug: from the (+) menu, a found food's amount screen closed at once, and the (+) sheet with it.
    private func assertAmountStaysOpen() {
        app.descendants(matching: .any)["item-Toast"].tap()
        let done = app.buttons["amountDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertTrue(done.exists, "the amount screen stays open")
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "2")
        done.tap()
        XCTAssertTrue(app.buttons["logSelected"].waitForExistence(timeout: 5), "back on the results, (+) sheet still up")
        XCTAssertTrue(app.descendants(matching: .any)["item-Egg"].exists)
        XCTAssertTrue(app.staticTexts["2 × 1 slice · ≈ 160 cal"].waitForExistence(timeout: 3), "the new amount shows")
    }

    /// Review: Describe's keyboard came back every time the pushed amount screen closed.
    func testDescribeKeyboardStaysDownAfterTheAmountScreen() {
        describeTwoFoods()
        XCTAssertTrue(waitUntil { !self.app.keyboards.firstMatch.exists }, "Estimate puts the keyboard away")
        app.descendants(matching: .any)["item-Toast"].tap()
        XCTAssertTrue(app.buttons["amountDone"].waitForExistence(timeout: 5))
        app.buttons["amountDone"].tap()
        XCTAssertTrue(app.buttons["logSelected"].waitForExistence(timeout: 5))
        XCTAssertFalse(waitUntil(timeout: 1.5) { self.app.keyboards.firstMatch.exists }, "the keyboard stays down")
    }

    func testDescribeAmountStaysOpenFromThePlusMenu() {
        describeTwoFoods()
        assertAmountStaysOpen()
    }

    func testPhotoAmountStaysOpenFromThePlusMenu() {
        photoTwoFoods()
        assertAmountStaysOpen()
    }

    func testUncheckedFoodIsNotLogged() {
        describeTwoFoods()
        let toast = app.buttons["check-Toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertTrue(toast.isSelected, "found foods start checked")
        toast.tap()
        XCTAssertTrue(waitUntil { !toast.isSelected })
        XCTAssertTrue(app.staticTexts["≈ 144 cal"].exists, "the total leaves Toast out")
        app.buttons["check-Egg"].tap()
        XCTAssertFalse(app.buttons["logSelected"].isEnabled, "nothing checked: nothing to log")
        app.buttons["check-Egg"].tap()
        app.buttons["logSelected"].tap()
        XCTAssertTrue(waitUntil { !self.app.buttons["logSelected"].exists }, "the sheet closes")
        app.buttons["Food Log"].tap()
        XCTAssertTrue(reveal(app.staticTexts["Egg"]).waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Toast"].exists, "unchecked: not logged")
    }

    func testRetakePhotoClearsTheList() {
        photoTwoFoods()
        app.buttons["retakePhoto"].tap()
        XCTAssertTrue(app.buttons["testPhoto"].waitForExistence(timeout: 5), "the photo choices again")
        XCTAssertFalse(app.descendants(matching: .any)["item-Toast"].exists)
    }

    func testTakeAnotherPhotoFromABarcodePhoto() {
        signedIn()
        openAction("Photo")
        XCTAssertTrue(app.buttons["testBarcodePhoto"].waitForExistence(timeout: 5))
        app.buttons["testBarcodePhoto"].tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["again"].label, "Take another photo")
        app.buttons["again"].tap()
        XCTAssertTrue(app.buttons["testPhoto"].waitForExistence(timeout: 5))
    }

    func testScanAgainGoesBackToTheCamera() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        openScanned("Banana")
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["again"].label, "Scan again")
        app.buttons["again"].tap()
        XCTAssertTrue(app.textFields["barcodeField"].waitForExistence(timeout: 5), "back to the camera")
        XCTAssertFalse(app.buttons["logButton"].exists)
    }

    // MARK: - 2026-12-01: Added everywhere, Create custom food, keyboard Done

    private func added() -> XCUIElement { app.descendants(matching: .any)["addedToast"] }

    private func typeBarcode(_ code: String) {
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        field.typeText(code)
        app.buttons["lookUpBarcode"].tap()
    }

    func testAddFromTrackFoodShowsAddedThenItFades() {
        signedIn()
        openDinnerFromTheFoodLog()
        XCTAssertTrue(app.buttons["quickAdd-Pasta"].waitForExistence(timeout: 5))
        app.buttons["quickAdd-Pasta"].tap()
        let pill = added()
        XCTAssertTrue(pill.waitForExistence(timeout: 2), "Added to … shows, over the Track Food sheet")
        XCTAssertEqual(pill.label, "Added to Dinner")
        XCTAssertLessThan(pill.frame.minY, app.frame.height / 4, "at the top of the screen (2026-12-09)")
        XCTAssertTrue(waitUntil(timeout: 8) { !pill.exists }, "and fades away (UI tests hold it 5 s)")
    }

    func testSearchResultsHaveAPlus() {
        signedIn()
        openAction("Track Food")
        let search = app.textFields["trackSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("banana")
        XCTAssertTrue(reveal(app.buttons["quickAdd-Banana"]).waitForExistence(timeout: 5), "a + on a search result")
        app.buttons["quickAdd-Banana"].tap()
        XCTAssertTrue(added().waitForExistence(timeout: 2))
    }

    func testUnknownBarcodeCreateCustomFoodFromTheLabel() {
        signedIn()
        openAction("Scan Food")
        typeBarcode("0099999999999")
        XCTAssertTrue(app.buttons["createCustomFood"].waitForExistence(timeout: 5))
        app.buttons["createCustomFood"].tap()
        let name = app.textFields["customName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let shown = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "0099999999999", "0099999999999"))
        XCTAssertGreaterThan(shown.count, 0, "the barcode is filled in")
        name.tap()
        // The keyboard's arrival (with its Done bar) can take the first tap's focus in the simulator: tap again
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
        name.typeText("Kirkland protein bar")
        XCTAssertTrue(app.buttons["enterManuallyOption"].exists, "or type it in")
        reveal(app.buttons["testPhoto"]).tap()
        let add = app.buttons["saveAndAdd"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["labelName"].value as? String, "Kirkland protein bar", "the typed name wins")
        XCTAssertTrue(app.buttons["saveOnly"].exists)
        XCTAssertTrue(add.label.hasPrefix("Add to "))
        add.tap()
        XCTAssertTrue(added().waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["barcodeField"].waitForExistence(timeout: 5), "back to the camera")
        // Scanned again: it comes up first, as a custom food
        typeBarcode("0099999999999")
        XCTAssertTrue(app.descendants(matching: .any)["customFoodSection"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Custom food"].exists)
    }

    func testCustomBarcodeShowsFirstWithAlsoFound() {
        signedIn()
        openAction("Scan Food")
        typeBarcode("0099900000001")
        let mine = app.descendants(matching: .any)["customFoodSection"]
        let also = app.descendants(matching: .any)["alsoFoundSection"]
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
        XCTAssertTrue(also.exists)
        XCTAssertLessThan(mine.frame.minY, also.frame.minY, "your food first")
        XCTAssertTrue(app.staticTexts["Custom food"].exists)
        XCTAssertTrue(app.buttons["quickAdd-Banana"].exists, "what else was found has a + too")
        XCTAssertTrue(app.buttons["scanAgain"].exists)
        // One food per barcode: with yours already there, Create custom food would only fail at the end
        XCTAssertFalse(app.buttons["createCustomFood"].exists)
        shot("scan-custom-first")
    }

    func testMyFoodsRowsHaveAPlus() {
        signedInMyFoods()
        let plus = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "quickAdd-")).firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        plus.tap()
        XCTAssertTrue(added().waitForExistence(timeout: 2))
    }

    func testLabelReviewNumberPadCanBeDismissed() {
        signedIn()
        openAction("Scan Food")
        typeBarcode("0099999999999")
        XCTAssertTrue(app.buttons["createCustomFood"].waitForExistence(timeout: 5))
        app.buttons["createCustomFood"].tap()
        XCTAssertTrue(reveal(app.buttons["testPhoto"]).waitForExistence(timeout: 5))
        app.buttons["testPhoto"].tap()
        let calories = app.textFields.matching(NSPredicate(format: "value == %@", "190")).firstMatch
        XCTAssertTrue(calories.waitForExistence(timeout: 5))
        calories.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        closeKeyboard()
    }

    func testEditFoodNumberPadCanBeDismissed() {
        signedInMyFoods()
        app.buttons["newMenu"].tap()
        XCTAssertTrue(app.buttons["New food"].waitForExistence(timeout: 3))
        app.buttons["New food"].tap()
        let calories = app.textFields["nutrient-calories"]
        XCTAssertTrue(reveal(calories).waitForExistence(timeout: 5))
        calories.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        closeKeyboard()
    }

    // MARK: - 2026-12-01: a note to guide the AI on photos

    func testPhotoNoteGoesWithThePhotoAndTryAgainUsesANewOne() {
        signedIn()
        openAction("Photo")
        let note = app.textFields["photoNote"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) { note.tap() }
        note.typeText("Chicken bowl")
        reveal(app.buttons["testPhoto"]).tap()
        XCTAssertTrue(app.descendants(matching: .any)["sentNote"].waitForExistence(timeout: 5), "Your note shows with the results")
        XCTAssertTrue(app.descendants(matching: .any)["sentNote"].label.contains("Chicken bowl"))
        let retry = reveal(app.textFields["retryNote"])
        XCTAssertFalse(app.buttons["retryWithNote"].isEnabled, "nothing typed yet")
        retry.tap()
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) { retry.tap() }
        retry.typeText("There's also fajita veggies")
        closeKeyboard()
        reveal(app.buttons["retryWithNote"]).tap()
        XCTAssertTrue(reveal(app.buttons["check-Fajita veggies"]).waitForExistence(timeout: 5), "read again with the note")
        shot("photo-note-retry")
    }

    // MARK: - R2 My foods editing

    private func signedInMyFoods() {
        signedIn()
        app.buttons["My Foods"].tap()
        XCTAssertTrue(app.buttons["myFood-201"].waitForExistence(timeout: 5))
    }

    func testDeleteAFoodFromMyFoods() {
        signedInMyFoods()
        app.buttons["myFood-201"].swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete Oat bars?"].waitForExistence(timeout: 3), "asks first, in the website's words")
        app.sheets.buttons["Delete"].firstMatch.exists ? app.sheets.buttons["Delete"].firstMatch.tap() : app.buttons.matching(identifier: "Delete").element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["myFoodsNotice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Removed"].exists || app.descendants(matching: .any)["myFoodsNotice"].label.contains("Removed"))
        XCTAssertTrue(waitUntil { !self.app.buttons["myFood-201"].exists }, "gone from the list")
    }

    private func newFromMenu(_ title: String) {
        app.buttons["newMenu"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3))
        app.buttons[title].tap()
    }

    private func type(_ id: String, _ text: String, clear: Bool = false) {
        let field = app.textFields[id]
        XCTAssertTrue(field.waitForExistence(timeout: 5), id)
        field.tap()
        // A tap while the keyboard is still moving the form can miss: one more, once it has settled
        let focused = { (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
        if !waitUntil(timeout: 2, focused) { field.tap() }
        if clear, let old = field.value as? String, !old.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    func testNewFoodFromMyFoods() {
        signedInMyFoods()
        newFromMenu("New food")
        XCTAssertTrue(app.navigationBars["New food"].waitForExistence(timeout: 5))
        type("foodName", "Granola")
        type("servingLabel", "1 cup", clear: true)
        let calories = reveal(app.textFields["nutrient-calories"])
        calories.tap()
        calories.typeText("200")
        app.buttons["saveFood"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["myFoodsNotice"].waitForExistence(timeout: 5), "Saved")
        XCTAssertTrue(app.staticTexts["Granola"].waitForExistence(timeout: 5))
    }

    func testEachServingLineSaysWhatGoesInEachBox() {
        signedInMyFoods()
        newFromMenu("New food")
        XCTAssertTrue(app.navigationBars["New food"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Serving"].waitForExistence(timeout: 5), "the name box is labelled")
        XCTAssertTrue(app.staticTexts["Weight (g)"].exists)
        XCTAssertTrue(app.staticTexts["Volume (ml)"].exists)
        // The keyboard (and its Done bar) up first, as when naming the food: its arrival shifts the form under a tap
        type("foodName", "Peanut butter")
        type("servingLabel", "2½ tbsp", clear: true)
        type("servingGrams", "15")
        shot("food-editor-servings")
        XCTAssertEqual(app.textFields["servingGrams"].value as? String, "15")
    }

    func testEditAFoodsName() {
        signedInMyFoods()
        app.buttons["myFood-201"].swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Edit food"].waitForExistence(timeout: 5))
        type("foodName", "Oat squares", clear: true)
        app.buttons["saveFood"].tap()
        XCTAssertTrue(app.staticTexts["Oat squares"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Oat bars"].exists)
    }

    func testNewRecipeWithAnIngredient() {
        signedInMyFoods()
        newFromMenu("New recipe")
        XCTAssertTrue(app.navigationBars["New recipe"].waitForExistence(timeout: 5))
        type("recipeName", "Banana bowl")
        app.buttons["addItem"].tap()
        type("trackSearch", "ban") // CR-3: Track Food's search
        XCTAssertTrue(app.buttons["food-Banana"].waitForExistence(timeout: 5))
        app.buttons["food-Banana"].tap()
        XCTAssertTrue(app.buttons["addPicked"].waitForExistence(timeout: 5))
        app.buttons["addPicked"].tap()
        XCTAssertTrue(app.buttons["editItem-Banana"].waitForExistence(timeout: 5), "back on the recipe with the ingredient")
        app.buttons["saveRecipe"].tap()
        XCTAssertTrue(app.staticTexts["Banana bowl"].waitForExistence(timeout: 5))
    }

    /// CR-3: Add ingredient is Track Food for a recipe. A food from Recents goes in without searching; no meal bar,
    /// no + (it would log).
    func testAddIngredientFromRecentsWithoutSearching() {
        signedInMyFoods()
        newFromMenu("New recipe")
        XCTAssertTrue(app.navigationBars["New recipe"].waitForExistence(timeout: 5))
        app.buttons["addItem"].tap()
        XCTAssertTrue(app.buttons["foodTab-recents"].waitForExistence(timeout: 5), "Track Food's tabs")
        XCTAssertTrue(app.buttons["hub-scan"].exists && app.buttons["hub-photo"].exists && app.buttons["hub-describe"].exists)
        XCTAssertFalse(app.buttons["mealPill-lunch"].exists, "no meal for an ingredient")
        let banana = app.buttons["food-Banana"]
        XCTAssertTrue(banana.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["quickAdd-Banana"].exists, "no + : it would log")
        shot("36-add-ingredient")
        banana.tap()
        XCTAssertTrue(app.buttons["addPicked"].waitForExistence(timeout: 5), "Choose an amount")
        app.buttons["addPicked"].tap()
        XCTAssertTrue(app.buttons["editItem-Banana"].waitForExistence(timeout: 5), "back on the recipe with the ingredient")
    }

    /// CR-3: scanning a barcode in Add ingredient puts the product in after its amount.
    func testAddIngredientByScanningABarcode() {
        signedInMyFoods()
        newFromMenu("New recipe")
        app.buttons["addItem"].tap()
        XCTAssertTrue(app.buttons["hub-scan"].waitForExistence(timeout: 5))
        app.buttons["hub-scan"].tap()
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        XCTAssertTrue(app.buttons["scanned-Banana"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["quickAdd-Banana"].exists, "no + : it would log")
        app.buttons["scanned-Banana"].tap()
        XCTAssertTrue(app.buttons["addPicked"].waitForExistence(timeout: 5), "Choose an amount")
        app.buttons["addPicked"].tap()
        XCTAssertTrue(app.buttons["editItem-Banana"].waitForExistence(timeout: 5), "in the recipe")
    }

    /// CR-3: Describe's foods are saved as yours and go in at the amounts in the list.
    func testAddIngredientsByDescribing() {
        signedInMyFoods()
        newFromMenu("New recipe")
        app.buttons["addItem"].tap()
        XCTAssertTrue(app.buttons["hub-describe"].waitForExistence(timeout: 5))
        app.buttons["hub-describe"].tap()
        type("describeField", "2 eggs and toast")
        app.buttons["estimateButton"].tap()
        let add = app.buttons["addEstimates"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["logSelected"].exists, "nothing logged to the day")
        add.tap()
        XCTAssertTrue(app.buttons["editItem-Egg"].waitForExistence(timeout: 5), "in the recipe")
        XCTAssertTrue(app.buttons["editItem-Toast"].exists)
    }

    func testEditQuickMealRemovesAFood() {
        signedInMyFoods()
        app.buttons["myFood-204"].swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Edit quick meal"].waitForExistence(timeout: 5))
        let coffee = app.buttons["editItem-Coffee"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        coffee.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(waitUntil { !coffee.exists })
        app.buttons["saveMeal"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["myFoodsNotice"].waitForExistence(timeout: 5), "Saved, back on the list")
    }

    /// Review I-2: Save is at the top, so its message must show there, not under 13 nutrient rows.
    func testFoodEditorMessageShowsNearSave() {
        signedInMyFoods()
        newFromMenu("New food")
        XCTAssertTrue(app.buttons["saveFood"].waitForExistence(timeout: 5))
        app.buttons["saveFood"].tap()
        let message = app.staticTexts["editorMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 3))
        XCTAssertEqual(message.label, "Give the food a name")
        XCTAssertTrue(message.isHittable, "on screen without scrolling")
    }

    /// Owner: on the Track screen from a scan, Log and Scan again sit at the bottom.
    func testScanLogAndScanAgainSitAtTheBottom() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        openScanned("Banana")
        let log = app.buttons["logButton"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        let again = app.buttons["again"]
        XCTAssertTrue(again.exists)
        let height = app.windows.firstMatch.frame.height
        XCTAssertGreaterThan(log.frame.minY, height * 0.7, "Log at the bottom")
        XCTAssertGreaterThan(again.frame.minY, height * 0.7, "Scan again beside it")
        XCTAssertGreaterThan(log.frame.height, 40, "a full-size button, not a toolbar word")
        shot("scan-bottom")
        log.tap()
        XCTAssertTrue(app.textFields["barcodeField"].waitForExistence(timeout: 5), "logged: back to the camera")
    }

    /// Owner (2026-11-29): Photo's Take photo / Choose photo sit at the bottom of the screen, where the thumb is.
    func testPhotoButtonsSitAtTheBottom() {
        signedIn()
        openAction("Photo")
        let choose = app.buttons["Choose photo"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        let height = app.windows.firstMatch.frame.height
        XCTAssertGreaterThan(choose.frame.minY, height * 0.6, "Choose photo at the bottom")
        XCTAssertGreaterThan(choose.frame.height, 40, "a full-size button")
        shot("photo-bottom")
    }

    /// Owner (2026-11-29): an unknown barcode's label buttons sit at the bottom too.
    func testUnknownBarcodeButtonsSitAtTheBottom() {
        signedIn()
        openAction("Scan Food")
        typeBarcode("0099999999999")
        XCTAssertTrue(app.staticTexts["We don't know this barcode yet"].waitForExistence(timeout: 5))
        let create = app.buttons["createCustomFood"]
        XCTAssertTrue(create.exists)
        let height = app.windows.firstMatch.frame.height
        XCTAssertGreaterThan(create.frame.minY, height * 0.6, "Create custom food at the bottom")
        XCTAssertGreaterThan(create.frame.height, 40, "a full-size button, not a link")
        XCTAssertTrue(app.buttons["scanAgain"].exists, "Scan again beside it")
        shot("scan-unknown-bottom")
    }

    /// Owner: the last weigh-in has its own card, then the 5 before it; Show all opens the rest.
    func testWeightHistoryShowsFiveThenAll() {
        signedIn()
        openGoals()
        let toggle = reveal(app.buttons["historyToggle"])
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Show all 8 weigh-ins")
        XCTAssertTrue(app.descendants(matching: .any)["history-\(dayString(-21))"].exists, "the fifth after the last weigh-in shows")
        XCTAssertFalse(app.descendants(matching: .any)["history-\(dayString(-30))"].exists, "the sixth waits")
        app.swipeUp() // to the end: the tab bar covers the last rows until then
        app.swipeUp()
        toggle.tap()
        XCTAssertTrue(reveal(app.descendants(matching: .any)["history-\(dayString(-60))"]).waitForExistence(timeout: 3))
        XCTAssertEqual(reveal(app.buttons["historyToggle"]).label, "Show fewer")
    }

    // MARK: - Scan shows a list (owner, 2026-11-22)

    /// Tap the scanned food's row: its amount screen.
    private func openScanned(_ name: String) {
        let row = app.buttons["scanned-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the scan shows a list first")
        row.tap()
    }

    /// Owner: scan → a list (even of one) → tap the food for its amount, or + to log it from the list.
    func testScanShowsAListEvenForOneFood() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        XCTAssertTrue(app.buttons["scanned-Banana"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quickAdd-Banana"].exists, "a + on the row")
        sleep(2)
        XCTAssertFalse(app.buttons["logButton"].exists, "never straight to the amount")
        shot("scan-list")
        app.buttons["scanned-Banana"].tap()
        XCTAssertTrue(app.buttons["logButton"].waitForExistence(timeout: 5), "the row opens the amount")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["scanned-Banana"].waitForExistence(timeout: 5), "Back: the list again, not the camera")
    }

    func testScanPlusLogsAndReturnsToTheCamera() {
        signedIn()
        openAction("Scan Food")
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("0012345678905")
        app.buttons["lookUpBarcode"].tap()
        XCTAssertTrue(app.buttons["quickAdd-Banana"].waitForExistence(timeout: 5))
        app.buttons["quickAdd-Banana"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["addedToast"].waitForExistence(timeout: 5), "logged from the list")
        XCTAssertTrue(app.textFields["barcodeField"].exists, "back to the camera for the next one")
    }
}
