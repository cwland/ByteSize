import ByteSizeKit
import SwiftUI

@main
struct ByteSizeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var profile: ProfileModel

    init() {
        let session: SessionStore
        #if DEBUG
        if StubServer.isOn {
            // UI tests: a pretend server and throwaway settings, nothing saved to the Keychain
            let defaults = StubServer.defaults
            // @AppStorage keeps to the standard defaults: start each test without the last one's (an expanded Overview,
            // the Nutrients chip) so no test depends on the order they run in
            for key in ["overviewExpanded", "nutrientWeekChip"] { UserDefaults.standard.removeObject(forKey: key) }
            // -UITestSignedIn: a saved login the stub accepts (restored at launch), for tests that start inside the app
            let tokens = InMemoryTokenStore()
            if StubServer.startsSignedIn {
                tokens.write("stub-token")
                defaults.set("https://stub.test", forKey: "serverAddress")
            }
            session = SessionStore(tokens: tokens, defaults: defaults, session: StubServer.session)
            _session = State(initialValue: session)
            _profile = State(initialValue: ProfileModel(session: session, defaults: defaults))
            AddedNotice.shared.holdFor = .seconds(5) // long enough to check after a screen change and the keyboard
            return
        }
        #endif
        session = SessionStore(tokens: SharedStore.appTokens(), shared: SharedStore.defaults, widgets: WidgetCenterReloader())
        _session = State(initialValue: session)
        _profile = State(initialValue: ProfileModel(session: session))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, profile: profile)
                .byteSizeTheme(id: profile.effectiveTheme, mode: profile.effectiveMode)
                .task { await session.restore() }
                .background(KeyboardCloser.Installer()) // a tap outside a text box closes the keyboard (2026-12-08)
                .onAppear { AddedToastWindow.install() } // "Added to …" above every sheet (2026-12-01)
        }
    }
}
