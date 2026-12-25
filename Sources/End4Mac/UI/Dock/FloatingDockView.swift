import SwiftUI

struct FloatingDockView: View {
    @Bindable var state = ShellState.shared
    var monitor = SystemMonitor.shared
    @State private var hoveredAppId: String?

    var body: some View {
        let theme = state.theme
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.25)) {
                    state.dockPinned.toggle()
                }
            } label: {
                Image(systemName: state.dockPinned ? "pin.fill" : "pin")
                    .font(.system(size: 13))
                    .foregroundStyle(state.dockPinned ? theme.primary : theme.onSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .frame(height: 22)
                .opacity(0.2)

            ForEach(monitor.dockApps) { app in
                let isHovered = hoveredAppId == app.id
                Button {
                    monitor.activateOrLaunch(bundleIdentifier: app.bundleIdentifier)
                } label: {
                    VStack(spacing: 3) {
                        Image(nsImage: app.icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: isHovered ? 42 : 34, height: isHovered ? 42 : 34)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .shadow(color: .black.opacity(isHovered ? 0.35 : 0.15), radius: isHovered ? 7 : 2, y: 2)

                        Capsule()
                            .fill(app.isActive ? theme.primary : (app.isRunning ? theme.onSurfaceVariant.opacity(0.85) : Color.clear))
                            .frame(width: app.isActive ? 12 : 4, height: 3.5)
                    }
                    .frame(width: 40, height: 48)
                    .contentShape(Rectangle())
                    .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isHovered)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredAppId = hovering ? app.id : nil
                }
                .contextMenu {
                    Button("Open \(app.name)") {
                        monitor.activateOrLaunch(bundleIdentifier: app.bundleIdentifier)
                    }
                    Button("Remove from Dock") {
                        monitor.removeFromDock(bundleIdentifier: app.bundleIdentifier)
                    }
                    if app.isRunning {
                        Divider()
                        Button("Quit") {
                            monitor.quitApp(bundleIdentifier: app.bundleIdentifier, force: false)
                        }
                        Button("Force Quit", role: .destructive) {
                            monitor.quitApp(bundleIdentifier: app.bundleIdentifier, force: true)
                        }
                    }
                }
                .help(app.name)
            }

            Divider()
                .frame(height: 22)
                .opacity(0.2)

            Button {
                state.showSettingsWindow.toggle()
            } label: {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(theme.onSurface)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("End4Mac Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .glassCard(theme: theme, cornerRadius: 22)
    }
}
