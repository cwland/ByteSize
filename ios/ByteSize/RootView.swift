import ByteSizeKit
import SwiftUI

/// Signed out → sign-in; signed in → the app; while checking a saved login → the logo.
struct RootView: View {
    let session: SessionStore
    let profile: ProfileModel
    @State private var signIn: SignInModel
    @State private var shell = ShellModel()
    @State private var today: TodayModels?
    /// A bytesize:// link that arrived before the app could act on it (cold launch: still checking the saved login).
    @State private var pendingLink: DeepLink?
    @Environment(\.palette) private var palette

    init(session: SessionStore, profile: ProfileModel) {
        self.session = session
        self.profile = profile
        _signIn = State(initialValue: SignInModel(session: session))
    }

    var body: some View {
        Group {
            switch session.state {
            case .restoring:
                VStack(spacing: 16) {
                    Image("Logo").resizable().interpolation(.none).frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                    ProgressView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.color("page").ignoresSafeArea())
            case .signedOut:
                SignInView(model: signIn)
            case .signedIn(let user):
                if let today {
                    MainTabView(shell: shell, profile: profile, today: today)
                } else {
                    Color.clear.onAppear { startToday(user) }
                }
            }
        }
        // Links from the widgets and Control Center: bytesize://today|track|scan (anything else, such as the
        // sign-in sheet's own bytesize://oauth, isn't ours to route). Signed out they only bring the app up to sign-in.
        .onOpenURL { url in
            guard let link = DeepLink.route(for: url) else { return }
            if case .signedOut = session.state { return }
            pendingLink = link
        }
        .onChange(of: pendingLink) { applyPendingLink() }
        .onChange(of: today.map(ObjectIdentifier.init)) { applyPendingLink() }
        .onChange(of: session.state) { _, state in
            // A fresh form each time someone lands on sign-in (password cleared, remembered server kept)
            switch state {
            case .signedOut:
                signIn = SignInModel(session: session)
                today = nil
                pendingLink = nil // a link only opens the app to sign-in; it isn't kept for after
            case .signedIn(let user):
                // The same person with a changed account (units saved in Profile): fresh models, same screen
                if today?.userId != user.id { shell = ShellModel() } // each sign-in starts on the Dashboard
                startToday(user)
            case .restoring: break
            }
        }
    }

    /// Goes where the link says once signed in with the app's models ready; Today also shows today's date.
    private func applyPendingLink() {
        guard let link = pendingLink, case .signedIn = session.state, let today else { return }
        pendingLink = nil
        if link != .today, shell.hasSheetUp {
            // A sheet still up (Profile, another action): let it go, then open this one once it's away
            shell.closeSheets()
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                shell.apply(link)
            }
        } else {
            shell.apply(link)
        }
        if link == .today {
            Task {
                await today.days.dayMayHaveChanged()
                await today.days.select(today.days.today)
            }
        }
    }

    private func startToday(_ user: User) {
        guard let api = session.api else { return }
        if today?.user == user { return } // already made for this account (sign-in shows the app and reports the change)
        today = TodayModels(api: api, user: user, account: "\(session.server?.host ?? "")|\(user.id)", session: session)
    }
}
