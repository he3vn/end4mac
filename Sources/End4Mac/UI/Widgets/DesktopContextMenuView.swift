import SwiftUI

struct DesktopContextMenuView: View {
    @Bindable var state = ShellState.shared
    @Binding var isPresented: Bool
    let position: CGPoint

    var body: some View {
        let theme = state.theme
        VStack(alignment: .leading, spacing: 6) {
            Button {
                state.selectedSettingsTab = .quick
                state.showSettingsWindow = true
                isPresented = false
            } label: {
                Label("Wallpaper & style", systemImage: "paintpalette")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider().opacity(0.15)

            Toggle("Lock widget positions", isOn: $state.lockWidgetPositions)
                .toggleStyle(.switch)
                .padding(.horizontal, 10)

            ForEach(WidgetKind.allCases) { kind in
                Toggle(isOn: Binding(
                    get: { state.enabledWidgets.contains(kind) },
                    set: { _ in state.toggleWidget(kind) }
                )) {
                    Label(kind.rawValue, systemImage: kind.icon)
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 10)
            }

            Divider().opacity(0.15)

            Button {
                state.showSettingsWindow = true
                isPresented = false
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.onSurface)
        .padding(.vertical, 10)
        .frame(width: 240)
        .glassCard(theme: theme, cornerRadius: 18)
        .position(position)
    }
}
