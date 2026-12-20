import SwiftUI

struct AlertSettingsView: View {
    @ObservedObject private var alerts = PlayerAlerts.shared
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            if alerts.denied {
                Section {
                    Button("alerts.authorize") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                } footer: { Text("alerts.blocked") }
            }

            Section {
                option(.progress, "alerts.progress", "chart.line.uptrend.xyaxis")
                    .disabled(account.ownProfile == nil)
                option(.trial, "alerts.trial", "figure.badminton")
                    .disabled(account.entry != .account)
            } header: {
                Text("alerts.you")
            } footer: {
                if account.ownProfile == nil { Text("alerts.account") }
                if account.entry == .account { Text("alerts.once") }
            }

            Section {
                option(.leader, "alerts.leader", "trophy")
                if alerts.preferences.enabled.contains(.leader) {
                    Picker("alerts.board", selection: Binding(get: { alerts.board }, set: { board in
                        Task { await alerts.select(board) }
                    })) {
                        ForEach(RankingBoard.allCases, id: \.self) { board in
                            Text(verbatim: RankingBoard.label(board.rawValue)).tag(board)
                        }
                    }
                }
                option(.video, "alerts.video", "play.rectangle")
                option(.news, "alerts.news", "newspaper")
            } header: {
                Text("alerts.bcr")
            } footer: {
                Text("alerts.frequency")
            }

            Section {
                Label("alerts.widgetTip", systemImage: "square.grid.2x2")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("alerts.widgets")
            }
        }
        .tint(Brand.action)
        .scrollContentBackground(.hidden)
        .bcrPushedScreen("alerts.title")
        .task(id: phase) { await alerts.checkPermission() }
    }

    private func option(_ topic: AlertTopic, _ label: LocalizedStringKey, _ icon: String) -> some View {
        Toggle(isOn: Binding(get: { alerts.preferences.enabled.contains(topic) }, set: { on in
            Task { await alerts.toggle(topic, on: on) }
        })) {
            Label(label, systemImage: icon)
        }
        .disabled(alerts.busy)
    }
}
