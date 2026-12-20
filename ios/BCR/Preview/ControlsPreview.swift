import SwiftUI

struct ControlsPreview: View {
    @State private var label = ""
    @State private var applied = ""
    @Environment(\.dynamicTypeSize) private var size
    @State private var showAlert = false
    private var cleaned: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            Text("card.title").heading()
            BCRCard(dark: true) {
                VStack(alignment: .leading, spacing: Brand.Space.md) {
                    Text("local").font(Brand.TypeStyle.label)
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                           : AnyLayout(HStackLayout())
                    layout {
                        BCRBadge(title: applied.isEmpty ? Text("demo") : Text(verbatim: applied))
                        BCRBadge(title: Text("alert"), emphasized: true)
                    }
                }
            }

            Text("control.title").heading()
            BCRCard {
                VStack(spacing: Brand.Space.md) {
                    BCRField(title: "field.title", hint: "field.hint", text: $label)
                        .onValueChange(of: label) { value in
                            if value.count > 24 { label = String(value.prefix(24)) }
                        }
                    Button("apply") { applied = cleaned }
                        .buttonStyle(BCRButtonStyle())
                        .disabled(cleaned.isEmpty || cleaned == applied)
                    Button("reset") {
                        label = ""
                        applied = ""
                    }
                    .buttonStyle(BCRButtonStyle(.secondary))
                }
            }

            Button("button.important") { showAlert = true }
                .buttonStyle(BCRButtonStyle(.important))
                .alert("confirm", isPresented: $showAlert) {
                    Button("dismiss", role: .cancel) {}
                }
        }
    }
}

struct StatesPreview: View {
    @State private var state = BCRContentState.empty

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.lg) {
            Text("state.title").heading()
            Picker("state.choose", selection: $state) {
                Text("state.empty").tag(BCRContentState.empty)
                Text("state.loading").tag(BCRContentState.loading)
                Text("state.error").tag(BCRContentState.error)
                Text("state.ready").tag(BCRContentState.ready)
            }
            .pickerStyle(.menu)
            .frame(minHeight: Brand.hitSize)
            BCRCard {
                BCRContent(state: state, retry: { state = .ready }) {
                    Label("state.success", systemImage: "checkmark.circle")
                }
                .frame(maxWidth: .infinity, minHeight: 150)
            }
            BCRBadge(title: Text("local"))
        }
    }
}
