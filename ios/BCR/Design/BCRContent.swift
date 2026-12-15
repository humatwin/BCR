import SwiftUI

enum BCRContentState { case loading, empty, error, ready }

struct BCRContent<Content: View>: View {
    let state: BCRContentState
    let retry: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        switch state {
        case .loading:
            ProgressView("state.loading")
        case .empty:
            Label("state.missing", systemImage: "tray")
        case .error:
            VStack(spacing: Brand.Space.lg) {
                Label("state.failed", systemImage: "exclamationmark.triangle")
                Button("retry", action: retry).buttonStyle(BCRButtonStyle(.important))
            }
        case .ready:
            content()
        }
    }
}
