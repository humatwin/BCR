import SwiftUI

// Accueil de connexion, avant l'app : quatre modes (invité, joueur, coach ou parent,
// photographe). Inscription dans l'ordre exigé par le backend (étape 2) : âge et
// compréhension d'abord, courriel ensuite, puis l'étape propre au mode.

/// Étapes de l'accueil.
enum WelcomeStep: Hashable {
    case mode(AccountMode)
    case eligibility(afterSignIn: Bool)
    case credentials(signUp: Bool)
    case checkEmail
    case recover
    case claim
    /// Questionnaire « À propos », juste après l'association de la fiche.
    case aboutMe(player: String)
    case contract
}

/// Choix en cours dans l'accueil, partagé par ses écrans.
@MainActor
final class WelcomeFlow: ObservableObject {
    @Published var path: [WelcomeStep] = []
    @Published var mode: AccountMode = .athlete
    @Published var follower: FollowerRole = .parent
    @Published var eligibility = Eligibility()
    @Published var email = ""
    /// Mot de passe de l'inscription en cours, en mémoire seulement : il ouvre la session dès que
    /// l'adresse est confirmée. Jamais écrit sur l'appareil, effacé après la connexion.
    var signUpPassword: String?

    /// L'app a été fermée avant la confirmation du courriel : retour à « Vérifie ta boîte courriel ».
    func resume(_ pending: PendingSignUp?) {
        guard path.isEmpty, let pending else { return }
        mode = pending.mode
        follower = pending.follower
        eligibility = pending.eligibility
        email = pending.email
        path = [.mode(pending.mode), .eligibility(afterSignIn: false), .credentials(signUp: true), .checkEmail]
    }

    /// Après la connexion ou l'inscription BCR : étape propre au mode, ou entrée dans l'app.
    func go(to next: AccountNextStep) {
        switch next {
        case .eligibility: path.append(.eligibility(afterSignIn: true))
        case .claim: path.append(.claim)
        case .contract: path.append(.contract)
        case .done: AccountStore.shared.finish()
        }
    }
}

struct WelcomeView: View {
    @StateObject private var flow = WelcomeFlow()
    @ObservedObject private var account = AccountStore.shared
    @AppStorage(AppLanguage.key) private var language = AppLanguage.current
    @State private var languageChosen = false

    private var needsLanguage: Bool {
        #if DEBUG
        if let step = UserDefaults.standard.string(forKey: "BCRWelcome") {
            return step == "language" && !languageChosen
        }
        #endif
        return !account.signedIn && !languageChosen
    }

    var body: some View {
        NavigationStack(path: $flow.path) {
            Group {
                if needsLanguage {
                    LanguageStep { choice in
                        language = choice
                        languageChosen = true
                    }
                } else {
                    WelcomeHome { languageChosen = false }
                }
            }
            .navigationDestination(for: WelcomeStep.self) { step in
                switch step {
                case .mode(let mode): ModeView(mode: mode)
                case .eligibility(let afterSignIn): EligibilityView(afterSignIn: afterSignIn)
                case .credentials(let signUp): CredentialsView(signUp: signUp)
                case .checkEmail: CheckEmailView()
                case .recover: RecoverView()
                case .claim:
                    ClaimProfileView(done: { AccountStore.shared.finish() }, claimed: {
                        // Fiche associée : l'athlète se présente avant d'entrer dans l'app.
                        if let player = AccountStore.shared.ownProfile {
                            flow.path.append(.aboutMe(player: player))
                        } else {
                            AccountStore.shared.finish()
                        }
                    })
                case .aboutMe(let player):
                    AboutMeView(playerID: player, suggestedAge: flow.eligibility.age) {
                        AccountStore.shared.finish()
                    }
                case .contract: ContractView { AccountStore.shared.finish() }
                }
            }
        }
        .environmentObject(flow)
        .preferredColorScheme(.dark)
        .tint(Brand.action)
        .onAppear(perform: debugStart)
        .task {
            await account.start()
            #if DEBUG
            if UserDefaults.standard.string(forKey: "BCRWelcome") != nil { return }
            #endif
            flow.resume(account.pendingSignUp())
        }
    }

    /// Captures de contrôle (Debug) : `-BCRWelcome athlete|follower|photographer|eligibility|signup|signin|recover|email|claim|contract`.
    private func debugStart() {
        #if DEBUG
        guard flow.path.isEmpty, let step = UserDefaults.standard.string(forKey: "BCRWelcome") else { return }
        switch step {
        case "athlete": flow.path = [.mode(.athlete)]
        case "follower": flow.mode = .follower; flow.path = [.mode(.follower)]
        case "photographer": flow.mode = .photographer; flow.path = [.mode(.photographer)]
        case "eligibility": flow.path = [.mode(.athlete), .eligibility(afterSignIn: false)]
        case "signup":
            flow.eligibility = Eligibility(age: 25, province: "QC", understood: true)
            flow.path = [.mode(.athlete), .eligibility(afterSignIn: false), .credentials(signUp: true)]
        case "signin": flow.path = [.mode(.athlete), .credentials(signUp: false)]
        case "recover": flow.path = [.mode(.athlete), .credentials(signUp: false), .recover]
        case "email": flow.email = "joueur@exemple.ca"; flow.path = [.mode(.athlete), .checkEmail]
        case "claim": flow.path = [.claim]
        case "about": flow.path = [.aboutMe(player: "BCR-demo")]
        case "contract": flow.mode = .photographer; flow.path = [.contract]
        default: break
        }
        #endif
    }
}

/// Chaque option est écrite dans sa propre langue, quel que soit le réglage de l’iPhone.
private struct LanguageStep: View {
    let choose: (AppLanguage) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                Text("brand")
                    .font(Brand.TypeStyle.screenDisplay)
                    .padding(.top, Brand.Space.sm)
                Image(systemName: "globe")
                    .font(.largeTitle)
                    .foregroundStyle(Brand.action)
                    .padding(.top, Brand.Space.section)
                    .accessibilityHidden(true)
                Text("welcome.language")
                    .font(Brand.TypeStyle.screenDisplay)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Button {
                        BCRHaptics.selection()
                        choose(language)
                    } label: {
                        HStack {
                            Text(verbatim: language.name)
                                .font(.headline)
                                .environment(\.locale, language.locale)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.bold())
                                .foregroundStyle(Brand.soft)
                                .accessibilityHidden(true)
                        }
                        .padding(Brand.Space.lg)
                        .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text("welcome.language.hint")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            .padding(Brand.Space.lg)
        }
        .foregroundStyle(Brand.white)
        .background(Brand.night.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: Choix du mode

private struct WelcomeHome: View {
    let changeLanguage: () -> Void
    @EnvironmentObject private var flow: WelcomeFlow
    @ObservedObject private var account = AccountStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                HStack {
                    Text("brand")
                        .font(Brand.TypeStyle.screenDisplay)
                        .foregroundStyle(Brand.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !account.signedIn {
                        Button(action: changeLanguage) {
                            Image(systemName: "globe")
                                .font(.title2)
                                .foregroundStyle(Brand.white)
                                .frame(width: Brand.hitSize, height: Brand.hitSize)
                        }
                        .accessibilityLabel(Text("settings.language"))
                    }
                }
                .padding(.top, Brand.Space.sm)
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    Text("welcome.title")
                        .font(Brand.TypeStyle.screenDisplay)
                        .textCase(.uppercase)
                        .foregroundStyle(Brand.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("welcome.body")
                        .font(Brand.TypeStyle.body)
                        .foregroundStyle(Brand.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, Brand.Space.section)

                VStack(spacing: Brand.Space.md) {
                    ForEach(AccountMode.allCases) { mode in
                        Button {
                            flow.mode = mode
                            flow.path.append(.mode(mode))
                        } label: {
                            ModeCard(icon: mode.icon, title: mode.title, detail: mode.summary)
                        }
                        .buttonStyle(.plain)
                    }
                    if account.signedIn {
                        // Compte déjà connecté qui change de mode : retour sans rien changer.
                        Button { account.finish() } label: { Text("welcome.back") }
                            .buttonStyle(BCRButtonStyle(.secondary))
                    } else {
                        Button { account.continueAsGuest() } label: {
                            ModeCard(icon: "eye", title: "welcome.guest", detail: "welcome.guest.detail", quiet: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("welcome.footer")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Brand.Space.lg)
            .padding(.bottom, Brand.Space.section)
        }
        .scrollIndicators(.hidden)
        .background {
            ZStack(alignment: .topTrailing) {
                Brand.night
                BCRWatermark(opacity: 0.06, size: 300).offset(x: 110, y: 40)
            }
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct ModeCard: View {
    let icon: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var quiet = false

    var body: some View {
        HStack(spacing: Brand.Space.lg) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(quiet ? Brand.white.opacity(0.8) : Brand.action)
                .frame(width: 48, height: 48)
                .background(Brand.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Brand.Space.xs) {
                Text(title)
                    .font(.headline.weight(.heavy))
                    .textCase(.uppercase)
                    .foregroundStyle(Brand.white)
                Text(detail)
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Brand.Space.sm)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Brand.soft)
                .accessibilityHidden(true)
        }
        .padding(Brand.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(quiet ? Color.clear : Brand.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

extension AccountMode {
    var icon: String {
        switch self {
        case .athlete: "figure.badminton"
        case .follower: "person.2.fill"
        case .photographer: "camera.fill"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .athlete: "mode.athlete"
        case .follower: "mode.follower"
        case .photographer: "mode.photographer"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .athlete: "mode.athlete.summary"
        case .follower: "mode.follower.summary"
        case .photographer: "mode.photographer.summary"
        }
    }

    /// Ce que le mode permet, dans l'ordre d'importance.
    var features: [LocalizedStringKey] {
        switch self {
        case .athlete: ["mode.athlete.f1", "mode.athlete.f2", "mode.athlete.f3", "mode.athlete.f4"]
        case .follower: ["mode.follower.f1", "mode.follower.f2", "mode.follower.f3"]
        case .photographer: ["mode.photographer.f1", "mode.photographer.f2", "mode.photographer.f3"]
        }
    }
}

// MARK: Présentation d'un mode

private struct ModeView: View {
    let mode: AccountMode
    @EnvironmentObject private var flow: WelcomeFlow
    @ObservedObject private var account = AccountStore.shared
    @State private var working = false
    @State private var error: String?

    var body: some View {
        WelcomeScreen(icon: mode.icon, title: mode.title) {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                ForEach(Array(mode.features.enumerated()), id: \.offset) { _, feature in
                    HStack(alignment: .firstTextBaseline, spacing: Brand.Space.md) {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.heavy))
                            .foregroundStyle(Brand.action)
                            .accessibilityHidden(true)
                        Text(feature)
                            .font(Brand.TypeStyle.body)
                            .foregroundStyle(Brand.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if mode == .follower {
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    WelcomeLabel("mode.follower.which")
                    HStack(spacing: Brand.Space.sm) {
                        BCRPill(title: "mode.parent", active: flow.follower == .parent) { flow.follower = .parent }
                        BCRPill(title: "mode.coach", active: flow.follower == .coach) { flow.follower = .coach }
                    }
                }
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            if account.signedIn {
                Button(action: useMode) { WelcomeButtonLabel(title: "welcome.use", working: working) }
                    .buttonStyle(BCRButtonStyle(.important))
                    .disabled(working)
            } else {
                Button { flow.path.append(.eligibility(afterSignIn: false)) } label: { Text("auth.create") }
                    .buttonStyle(BCRButtonStyle(.important))
                Button { flow.path.append(.credentials(signUp: false)) } label: { Text("auth.have") }
                    .buttonStyle(BCRButtonStyle(.secondary))
            }
        }
    }

    private func useMode() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                flow.go(to: try await account.switchMode(mode, follower: flow.follower))
            } catch {
                self.error = BCRError.from(error).text
            }
        }
    }
}

// MARK: Âge, province, compréhension

private struct EligibilityView: View {
    /// Vrai quand le compte existe déjà mais que l'inscription BCR manque.
    let afterSignIn: Bool
    @EnvironmentObject private var flow: WelcomeFlow
    @State private var ageText = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        WelcomeScreen(icon: "person.text.rectangle", title: "eligibility.title", lead: "eligibility.lead") {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("eligibility.age")
                WelcomeTextField(hint: "eligibility.age.hint", text: $ageText)
                    .keyboardType(.numberPad)
                if flow.eligibility.age != nil, !flow.eligibility.isOldEnough {
                    WelcomeNote(icon: "hand.raised", text: "eligibility.young")
                }
            }
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("eligibility.province")
                Menu {
                    Picker(selection: $flow.eligibility.province) {
                        Text("eligibility.province.none").tag(String?.none)
                        ForEach(Province.sorted(Province.codes), id: \.self) { code in
                            Text(verbatim: Province.name(code)).tag(Optional(code))
                        }
                    } label: { Text("eligibility.province") }
                } label: {
                    HStack {
                        Text(verbatim: flow.eligibility.province.map(Province.name) ?? AppLanguage.string("eligibility.province.none"))
                            .foregroundStyle(flow.eligibility.province == nil ? Brand.soft : Brand.white)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").foregroundStyle(Brand.soft)
                    }
                    .padding(.horizontal, Brand.Space.lg)
                    .frame(minHeight: 52)
                    .background(Brand.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Toggle(isOn: $flow.eligibility.understood) {
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    Text("eligibility.understood").font(.subheadline.weight(.semibold))
                    Text("eligibility.understood.detail")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Brand.action)
            .padding(Brand.Space.lg)
            .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.hairline))
            if let error { WelcomeError(text: error) }
        } actions: {
            Button(action: next) {
                WelcomeButtonLabel(title: "auth.continue", working: working)
            }
            .buttonStyle(BCRButtonStyle(.important))
            .disabled(!flow.eligibility.isValid || working)
        }
        .onAppear { ageText = flow.eligibility.age.map(String.init) ?? "" }
        .onChange(of: ageText) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(3))
            if digits != value { ageText = digits }
            flow.eligibility.age = Int(digits)
        }
    }

    private func next() {
        guard !afterSignIn else {
            working = true
            error = nil
            Task {
                defer { working = false }
                do {
                    flow.go(to: try await AccountStore.shared.onboard(flow.eligibility))
                } catch {
                    self.error = BCRError.from(error).text
                }
            }
            return
        }
        flow.path.append(.credentials(signUp: true))
    }
}

// MARK: Courriel et mot de passe

private struct CredentialsView: View {
    let signUp: Bool
    @EnvironmentObject private var flow: WelcomeFlow
    @State private var password = ""
    @State private var confirmation = ""
    @State private var working = false
    @State private var error: String?
    /// Adresse douteuse déjà signalée : un deuxième toucher l'accepte telle quelle.
    @State private var questioned: String?

    var body: some View {
        WelcomeScreen(icon: signUp ? "person.crop.circle.badge.plus" : "person.crop.circle",
                      title: signUp ? "auth.signup.title" : "auth.signin.title",
                      lead: signUp ? "auth.signup.lead" : nil) {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("auth.email")
                WelcomeTextField(hint: "auth.email.hint", text: $flow.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
            }
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("auth.password")
                WelcomeTextField(hint: signUp ? "auth.password.new" : "auth.password.hint",
                                 text: $password, secure: true)
                    .textContentType(signUp ? .newPassword : .password)
                if signUp {
                    WelcomeTextField(hint: "auth.password.again", text: $confirmation, secure: true)
                        .textContentType(.newPassword)
                    // Sans ce message, le bouton restait grisé sans explication. Il remplace la règle : placé
                    // dessous, il serait caché par le bouton quand le clavier est ouvert.
                    if confirmation.count >= password.count, !confirmation.isEmpty, confirmation != password {
                        WelcomeError(text: AppLanguage.string("auth.password.mismatch"))
                    } else {
                        Text("auth.password.rule")
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.soft)
                    }
                }
            }
            if !signUp {
                Button { flow.path.append(.recover) } label: {
                    Text("auth.forgot")
                        .font(Brand.TypeStyle.caption)
                        .underline()
                        .foregroundStyle(Brand.white)
                        .frame(minHeight: Brand.hitSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(working)
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            Button(action: submit) {
                WelcomeButtonLabel(title: signUp ? "auth.signup.action" : "auth.signin.action", working: working)
            }
            .buttonStyle(BCRButtonStyle(.important))
            .disabled(!canSubmit || working)
        }
    }

    private var trimmedEmail: String { EmailRule.trimmed(flow.email) }

    private var canSubmit: Bool {
        guard EmailRule.isPlausible(flow.email) else { return false }
        if signUp { return PasswordRule.isValid(password) && password == confirmation }
        return !password.isEmpty
    }

    private func submit() {
        // Le clavier ouvert cache les messages sous le bouton : sans le fermer, la personne ne voit rien et retouche.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let email = trimmedEmail
        if signUp, questioned != email, let suggestion = EmailRule.suggestion(for: email) {
            questioned = email
            error = AppLanguage.string("auth.email.suggest \(suggestion)")
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                if signUp {
                    try await AccountStore.shared.signUp(email: email, password: password, mode: flow.mode,
                                                         follower: flow.follower, eligibility: flow.eligibility)
                    flow.signUpPassword = password
                    flow.path.append(.checkEmail)
                } else {
                    let next = try await AccountStore.shared.signIn(email: email, password: password,
                                                                     mode: flow.mode, follower: flow.follower)
                    flow.go(to: next)
                }
            } catch let failure as AuthFailure {
                error = failure.text
            } catch {
                self.error = BCRError.from(error).text
            }
        }
    }
}

/// Mot de passe oublié : un code arrive par courriel, puis on choisit ici le nouveau mot de
/// passe et on est connecté. Rien ne passe par le site.
private struct RecoverView: View {
    @EnvironmentObject private var flow: WelcomeFlow
    /// Adresse du dernier envoi ; `nil` tant que rien n'est parti.
    @State private var sentTo: String?
    @State private var code = ""
    @State private var password = ""
    @State private var confirmation = ""
    /// Le code ne sert qu'une fois : la session obtenue est gardée si l'étape suivante échoue.
    @State private var recovered: AuthSession?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        if let sentTo { newPassword(for: sentTo) } else { askEmail }
    }

    private var askEmail: some View {
        WelcomeScreen(icon: "key", title: "auth.forgot", lead: "auth.recover.lead") {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("auth.email")
                WelcomeTextField(hint: "auth.email.hint", text: $flow.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            Button(action: sendCode) { WelcomeButtonLabel(title: "auth.recover.action", working: working) }
                .buttonStyle(BCRButtonStyle(.important))
                .disabled(!EmailRule.isPlausible(flow.email) || working)
        }
    }

    private func newPassword(for email: String) -> some View {
        WelcomeScreen(icon: "envelope.badge", title: "auth.check.title") {
            Text("auth.recover.sent \(email)")
                .font(Brand.TypeStyle.body)
                .foregroundStyle(Brand.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            if recovered == nil {
                WelcomeNote(icon: "tray.full.fill", text: "auth.check.note", important: true)
                VStack(alignment: .leading, spacing: Brand.Space.sm) {
                    WelcomeLabel("auth.recover.code")
                    WelcomeTextField(hint: "auth.recover.code.hint", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                }
            }
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("auth.recover.password")
                WelcomeTextField(hint: "auth.password.new", text: $password, secure: true)
                    .textContentType(.newPassword)
                WelcomeTextField(hint: "auth.password.again", text: $confirmation, secure: true)
                    .textContentType(.newPassword)
                Text("auth.password.rule")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            Button { change(for: email) } label: { WelcomeButtonLabel(title: "auth.recover.change", working: working) }
                .buttonStyle(BCRButtonStyle(.important))
                .disabled(!canChange || working)
            Button(action: restart) { Text("auth.recover.again") }
                .buttonStyle(BCRButtonStyle(.secondary))
                .disabled(working)
        }
        .onChange(of: code) { _, value in
            let digits = RecoveryCode.cleaned(value)
            if digits != value { code = digits }
        }
    }

    private var canChange: Bool {
        (recovered != nil || RecoveryCode.isComplete(code)) && PasswordRule.isValid(password) && password == confirmation
    }

    private func restart() {
        sentTo = nil
        code = ""
        recovered = nil
        error = nil
    }

    private func sendCode() {
        let email = EmailRule.trimmed(flow.email)
        run {
            try await AuthAPI.shared.recover(email: email)
            sentTo = email
        }
    }

    private func change(for email: String) {
        run {
            let session: AuthSession
            if let recovered {
                session = recovered
            } else {
                session = try await AuthAPI.shared.verifyRecovery(email: email, code: code)
                recovered = session
            }
            try await AuthAPI.shared.changePassword(password, accessToken: session.accessToken)
            let next = try await AccountStore.shared.signIn(email: email, password: password,
                                                             mode: flow.mode, follower: flow.follower)
            flow.go(to: next)
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await work()
            } catch let failure as AuthFailure {
                error = failure.text
            } catch {
                self.error = BCRError.from(error).text
            }
        }
    }
}

private struct CheckEmailView: View {
    /// Délai de Supabase entre deux courriels vers la même adresse.
    private static let resendDelay = Duration.seconds(60)

    @EnvironmentObject private var flow: WelcomeFlow
    @Environment(\.scenePhase) private var phase
    /// Courriels renvoyés d'ici ; chaque envoi relance le délai.
    @State private var resent = 0
    @State private var canResend = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        WelcomeScreen(icon: "envelope.badge", title: "auth.check.title") {
            Text("auth.check.body \(flow.email)")
                .font(Brand.TypeStyle.body)
                .foregroundStyle(Brand.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            WelcomeNote(icon: "tray.full.fill", text: "auth.check.note", important: true)
            WelcomeNote(icon: "person.crop.circle", text: "auth.check.existing")
            if let error {
                WelcomeError(text: error)
            } else if resent > 0 {
                WelcomeNote(icon: "checkmark.circle", text: "auth.check.resent")
            }
        } actions: {
            Button { enter(asked: true) } label: { WelcomeButtonLabel(title: "auth.check.done", working: working) }
                .buttonStyle(BCRButtonStyle(.important))
                .disabled(working)
            Button(action: resend) { Text("auth.check.resend") }
                .buttonStyle(BCRButtonStyle(.secondary))
                .disabled(!canResend || working)
        }
        // Retour possible vers le formulaire : une adresse mal tapée se corrige sans fermer l'app.
        .onChange(of: phase) { _, new in
            if new == .active { enter(asked: false) }
        }
        .task(id: resent) {
            canResend = false
            try? await Task.sleep(for: Self.resendDelay)
            if !Task.isCancelled { canResend = true }
        }
    }

    /// Au retour du courriel, ou au toucher du bouton : ouvre la session avec le mot de passe qui vient
    /// d'être choisi. Au retour, un refus reste silencieux : l'adresse n'est peut-être pas encore confirmée.
    private func enter(asked: Bool) {
        // Cet écran reste dans la pile sous les étapes suivantes : il n'agit que s'il est affiché.
        guard !working, flow.path.last == .checkEmail else { return }
        guard let password = flow.signUpPassword else {
            if asked { flow.path.append(.credentials(signUp: false)) }
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                let next = try await AccountStore.shared.signIn(email: EmailRule.trimmed(flow.email), password: password,
                                                                 mode: flow.mode, follower: flow.follower)
                flow.signUpPassword = nil
                flow.go(to: next)
            } catch AuthFailure.invalidCredentials {
                // Adresse déjà inscrite avec un autre mot de passe : à la personne de l'entrer.
                flow.signUpPassword = nil
                if asked { flow.path.append(.credentials(signUp: false)) }
            } catch let failure as AuthFailure {
                if asked { error = failure.text }
            } catch {
                if asked { self.error = BCRError.from(error).text }
            }
        }
    }

    private func resend() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await AuthAPI.shared.resendConfirmation(email: EmailRule.trimmed(flow.email))
                resent += 1
            } catch let failure as AuthFailure {
                error = failure.text
            } catch {
                self.error = BCRError.from(error).text
            }
        }
    }
}

// MARK: Fiche du joueur

/// Association de la fiche de compétition : nom complet et numéro de membre Badminton Canada.
/// Sert à l'accueil et depuis Ma fiche.
struct ClaimProfileView: View {
    /// « Plus tard », ou fin du parcours si `claimed` n'est pas donné.
    let done: () -> Void
    /// Fiche associée avec succès. Par défaut, comme `done`.
    var claimed: (() -> Void)? = nil
    @State private var name = ""
    @State private var member = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        WelcomeScreen(icon: "link", title: "claim.title", lead: "claim.lead") {
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("claim.name")
                WelcomeTextField(hint: "claim.name.hint", text: $name)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
            }
            VStack(alignment: .leading, spacing: Brand.Space.sm) {
                WelcomeLabel("claim.member")
                WelcomeTextField(hint: "claim.member.hint", text: $member)
                    .textInputAutocapitalization(.characters)
                Text("claim.member.detail")
                    .font(Brand.TypeStyle.caption)
                    .foregroundStyle(Brand.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            Button(action: submit) {
                WelcomeButtonLabel(title: "claim.action", working: working)
            }
            .buttonStyle(BCRButtonStyle(.important))
            .disabled(!canSubmit || working)
            Button(action: done) { Text("claim.later") }
                .buttonStyle(BCRButtonStyle(.secondary))
        }
    }

    private var memberCode: String {
        member.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Même format que le serveur : 2 ou 3 lettres puis 1 à 12 chiffres (zéros conservés).
    private var canSubmit: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (2...150).contains(trimmed.count)
            && memberCode.range(of: "^[A-Z]{2,3}[0-9]{1,12}$", options: .regularExpression) != nil
    }

    private func submit() {
        working = true
        error = nil
        let fullName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = memberCode
        Task {
            defer { working = false }
            do {
                try await AccountStore.shared.claim(name: fullName, member: code)
                (claimed ?? done)()
            } catch {
                let failure = BCRError.from(error)
                // Refus volontairement vague côté serveur : on explique quoi vérifier.
                self.error = failure.code == "unavailable" ? AppLanguage.string("claim.error") : failure.text
            }
        }
    }
}

// MARK: À propos

/// Questionnaire « À propos » de sa fiche : âge, ville, début au badminton, idole et style de jeu.
/// Tout est facultatif ; les réponses s'affichent dans l'onglet Progression, pour tous (sauf compte mineur :
/// seulement le titulaire, règle du serveur).
struct AboutMeView: View {
    let done: () -> Void
    @StateObject private var store: AboutMeStore

    init(playerID: String, suggestedAge: Int? = nil, done: @escaping () -> Void) {
        self.done = done
        _store = StateObject(wrappedValue: AboutMeStore(playerID: playerID, suggestedAge: suggestedAge))
    }

    var body: some View {
        WelcomeScreen(icon: "person.crop.circle.badge.questionmark", title: "about.title", lead: "about.lead") {
            switch store.phase {
            case .idle, .loading:
                ProgressView().tint(Brand.white).frame(maxWidth: .infinity).padding(.top, Brand.Space.xl)
            case .failed(let message):
                BCRErrorState(message: message) { Task { await store.load() } }
            case .loaded:
                form
            }
        } actions: {
            Button {
                Task { if await store.save() { done() } }
            } label: {
                WelcomeButtonLabel(title: "about.save", working: store.saving)
            }
            .buttonStyle(BCRButtonStyle(.important))
            .disabled(store.phase != .loaded || !store.hasChanges || !store.draft.isValid || store.saving)
            Button(action: done) { Text("claim.later") }
                .buttonStyle(BCRButtonStyle(.secondary))
        }
        .task { await store.loadIfNeeded() }
    }

    @ViewBuilder
    private var form: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            WelcomeLabel("about.age")
            WelcomeMenu(value: store.draft.age.map { AppLanguage.string("about.age.value \($0)") }) {
                Picker(selection: $store.draft.age) {
                    Text("about.none").tag(Int?.none)
                    ForEach(Array(AboutMe.ages.reversed()), id: \.self) { age in
                        Text("about.age.value \(age)").tag(Optional(age))
                    }
                } label: { Text("about.age") }
            }
        }
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            WelcomeLabel("about.city")
            WelcomeTextField(hint: "about.city.hint", text: $store.draft.city)
                .textContentType(.addressCity)
                .textInputAutocapitalization(.words)
        }
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            WelcomeLabel("about.since")
            WelcomeMenu(value: store.draft.playingSince.map { String($0) }) {
                Picker(selection: $store.draft.playingSince) {
                    Text("about.none").tag(Int?.none)
                    ForEach(AboutMe.startYears(), id: \.self) { year in
                        Text(verbatim: String(year)).tag(Optional(year))
                    }
                } label: { Text("about.since") }
            }
        }
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            WelcomeLabel("about.idol")
            WelcomeTextField(hint: "about.idol.hint", text: $store.draft.idol)
                .textInputAutocapitalization(.words)
        }
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            WelcomeLabel("about.style")
            WelcomeTextField(hint: "about.style.hint", text: $store.draft.playStyle)
                .textInputAutocapitalization(.sentences)
        }
        WelcomeNote(icon: "eye", text: "about.visibility")
        if !store.draft.isValid { WelcomeError(text: AppLanguage.string("about.invalid")) }
        if let failure = store.failure { WelcomeError(text: failure) }
    }
}

/// Menu de choix au style des champs de l'accueil.
private struct WelcomeMenu<Content: View>: View {
    let value: String?
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            HStack {
                Text(verbatim: value ?? AppLanguage.string("about.choose"))
                    .foregroundStyle(value == nil ? Brand.soft : Brand.white)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").foregroundStyle(Brand.soft)
            }
            .padding(.horizontal, Brand.Space.lg)
            .frame(minHeight: 52)
            .background(Brand.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

// MARK: Contrat photographe

struct ContractView: View {
    let done: () -> Void
    @State private var contract: ContractText?
    @State private var unavailable = false
    @State private var accepted = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        WelcomeScreen(icon: "signature", title: "contract.title") {
            if let contract {
                ScrollView {
                    Text(verbatim: contract.body ?? "")
                        .font(Brand.TypeStyle.caption)
                        .foregroundStyle(Brand.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
                .padding(Brand.Space.md)
                .background(Brand.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Toggle(isOn: $accepted) { Text("contract.accept").font(.subheadline.weight(.semibold)) }
                    .tint(Brand.action)
            } else if unavailable {
                WelcomeNote(icon: "clock", text: "contract.unavailable")
            } else if error == nil {
                BCRLoading()
            }
            if let error { WelcomeError(text: error) }
        } actions: {
            if contract != nil {
                Button(action: sign) { WelcomeButtonLabel(title: "contract.sign", working: working) }
                    .buttonStyle(BCRButtonStyle(.important))
                    .disabled(!accepted || working)
            }
            Button(action: done) { Text(contract == nil ? LocalizedStringKey("auth.continue") : LocalizedStringKey("claim.later")) }
                .buttonStyle(BCRButtonStyle(unavailable ? .important : .secondary))
        }
        .task { await load() }
    }

    private func load() async {
        do {
            contract = try await AccountStore.shared.contract()
        } catch {
            let failure = BCRError.from(error)
            switch failure {
            case .refused("contract_unavailable", _, _):
                unavailable = true
            case .refused("session_required", _, _), .http(401), .http(403):
                // Le contrat ne se lit qu'avec une session (fonction réservée aux comptes).
                self.error = AuthFailure.sessionEnded.text
            default:
                self.error = failure.text
            }
        }
    }

    private func sign() {
        guard let version = contract?.version else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await AccountStore.shared.acceptContract(version)
                done()
            } catch {
                self.error = BCRError.from(error).text
            }
        }
    }
}

// MARK: Éléments communs

/// Gabarit des écrans de l'accueil : icône, titre condensé, texte, champs, boutons en bas.
private struct WelcomeScreen<Content: View, Actions: View>: View {
    let icon: String
    let title: LocalizedStringKey
    var lead: LocalizedStringKey? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.xl) {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    Image(systemName: icon)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Brand.action)
                        .frame(width: 56, height: 56)
                        .background(Brand.pill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                    Text(title)
                        .font(Brand.TypeStyle.screenDisplay)
                        .textCase(.uppercase)
                        .foregroundStyle(Brand.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let lead {
                        Text(lead)
                            .font(Brand.TypeStyle.body)
                            .foregroundStyle(Brand.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content
            }
            .foregroundStyle(Brand.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.lg)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Brand.Space.sm) { actions }
                .padding(.horizontal, Brand.Space.lg)
                .padding(.top, Brand.Space.md)
                .padding(.bottom, Brand.Space.sm)
                .background(Brand.night)
        }
        .background(Brand.night.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Brand.night, for: .navigationBar)
    }
}

private struct WelcomeLabel: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(Brand.TypeStyle.eyebrow)
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Brand.soft)
    }
}

private struct WelcomeTextField: View {
    /// Indice en texte simple : une clé localisée lirait « nom@exemple.ca » comme un lien.
    let hint: String.LocalizationValue
    @Binding var text: String
    var secure = false

    var body: some View {
        let prompt = Text(verbatim: AppLanguage.string(hint))
        Group {
            if secure {
                SecureField(text: $text, prompt: prompt) { prompt }
            } else {
                TextField(text: $text, prompt: prompt) { prompt }
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, Brand.Space.lg)
        .frame(minHeight: 52)
        .background(Brand.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct WelcomeNote: View {
    let icon: String
    let text: LocalizedStringKey
    /// Consigne à ne pas manquer : texte plus gros et contour.
    var important = false

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Space.md) {
            Image(systemName: icon).foregroundStyle(Brand.action).accessibilityHidden(true)
            Text(text)
                .font(important ? Brand.TypeStyle.label : Brand.TypeStyle.caption)
                .foregroundStyle(Brand.white.opacity(important ? 1 : 0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Brand.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if important {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.action, lineWidth: 1)
            }
        }
    }
}

private struct WelcomeError: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "exclamationmark.circle.fill") }
            .font(Brand.TypeStyle.caption)
            .foregroundStyle(Brand.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WelcomeButtonLabel: View {
    let title: LocalizedStringKey
    let working: Bool

    var body: some View {
        if working {
            ProgressView().tint(Brand.white)
        } else {
            Text(title)
        }
    }
}

#if DEBUG
#Preview("Accueil") { WelcomeView() }
#endif
