import SwiftUI

struct LoginView: View {
    @Environment(AppState.self) private var app

    @State private var login = ""
    @State private var password = ""
    @State private var revealPassword = false
    @FocusState private var focus: Field?

    private enum Field { case login, password }

    private static let errorAnchor = "error"

    /// Centred while it fits; scrolls when the keyboard, a small phone or large text
    /// leaves too little room — the error and the button must stay reachable.
    var body: some View {
        GeometryReader { screen in
            ScrollViewReader { proxy in
                ScrollView {
                    form
                        .padding(Theme.Space.xl)
                        .frame(maxWidth: .infinity, minHeight: screen.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: app.loginError) {
                    guard app.loginError != nil else { return }
                    withAnimation(Theme.Motion.standard) { proxy.scrollTo(Self.errorAnchor, anchor: .center) }
                }
            }
        }
        .screenBackground()
        .animation(Theme.Motion.standard, value: app.loginError)
    }

    private var form: some View {
        VStack(spacing: Theme.Space.xl) {
            Spacer(minLength: 0)

            VStack(spacing: Theme.Space.md) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .cardShadow(true)
                Text("Dzienniczek")
                    .font(.largeTitle.weight(.bold))
                Text("Zaloguj się Kontem LIBRUS")
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
            }

            VStack(spacing: Theme.Space.md) {
                fieldRow(icon: "envelope.fill") {
                    TextField("E-mail Konta LIBRUS", text: $login)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .login)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                }
                fieldRow(icon: "lock.fill") {
                    Group {
                        if revealPassword {
                            TextField("Hasło", text: $password)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Hasło", text: $password)
                        }
                    }
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(attemptLogin)

                    Button {
                        revealPassword.toggle()
                        // Swapping SecureField <-> TextField rebuilds the field, so
                        // hand focus back or the keyboard drops mid-typing.
                        focus = .password
                    } label: {
                        Image(systemName: revealPassword ? "eye.slash.fill" : "eye.fill")
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                            .frame(minWidth: 24, minHeight: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(revealPassword ? "Ukryj hasło" : "Pokaż hasło")
                }
            }

            if let error = app.loginError {
                ErrorBanner(message: error).id(Self.errorAnchor)
            }

            VStack(spacing: Theme.Space.sm) {
                Button(action: attemptLogin) {
                    Group {
                        if app.isLoggingIn {
                            ProgressView().tint(.white)
                        } else {
                            Text("Zaloguj").fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .controlSize(.large)
                .disabled(login.isEmpty || password.isEmpty || app.isLoggingIn)

                Button {
                    focus = nil
                    Haptics.tap()
                    Task { await app.openDemo() }
                } label: {
                    Text("Zobacz przykładowe dane")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(app.isLoggingIn)
            }

            VStack(spacing: Theme.Space.sm) {
                Text("Zaloguj się **e‑mailem Konta LIBRUS** — tym samym co w oficjalnej apce Librus / na konto.librus.pl. Sam login szkolny (`1234567u`) tu nie zadziała.")
                Text("Nie masz Konta LIBRUS? Załóż je na konto.librus.pl i połącz z Synergią.")
                Link("Nie pamiętam hasła / załóż konto", destination: URL(string: "https://konto.librus.pl")!)
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                Text("Nieoficjalny klient, bez związku z firmą Librus. Dane logowania trzymane są wyłącznie w Keychainie tego urządzenia.")
            }
            .font(.footnote)
            .foregroundStyle(.quiet)
            .multilineTextAlignment(.center)

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
    }

    private func fieldRow<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Theme.Space.md) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(.quiet)
                .frame(minWidth: 20)
            content()
        }
        .padding(Theme.Space.md)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Color.appHairline.opacity(0.6), lineWidth: 0.5)
        )
    }

    private func attemptLogin() {
        guard !login.isEmpty, !password.isEmpty else { return }
        focus = nil
        Haptics.tap()
        Task { await app.logIn(login: login, password: password) }
    }
}
