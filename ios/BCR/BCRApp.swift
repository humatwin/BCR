import SwiftUI

@main
struct BCRApp: App {
    @UIApplicationDelegateAdaptor(AlertDelegate.self) private var delegate
    /// Vidéo d'ouverture, une fois par lancement (voir `App/SplashVideo.swift`).
    @State private var showSplash = SplashVideo.shouldPlay()

    var body: some Scene {
        WindowGroup {
            // L'app s'ouvre sur l'accueil. Le guide de style de l'étape 1 reste dans Plus › Réglages.
            // L'accueil démarre dessous pendant la vidéo, qui s'efface ensuite en fondu.
            ZStack {
                RootView()
                if showSplash {
                    SplashVideoView {
                        withAnimation(.easeOut(duration: SplashVideo.fadeOut)) { showSplash = false }
                    }
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
        }
        .backgroundTask(.appRefresh(PlayerAlerts.refreshID)) {
            await AccountStore.shared.start()
            await PlayerAlerts.shared.schedule()
            await PlayerAlerts.shared.refresh(force: true)
        }
    }
}
