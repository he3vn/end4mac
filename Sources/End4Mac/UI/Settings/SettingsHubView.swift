import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsHubView: View {
    @Bindable var state = ShellState.shared
    var monitor = SystemMonitor.shared
    @State private var newPresetName: String = ""
    @State private var wallpaperRefresh: Bool = false

    var body: some View {
        let theme = state.theme
        HStack(spacing: 0) {
            sidebar(theme: theme)
                .frame(width: 220)
                .background(theme.surface.opacity(0.65))

            Divider().opacity(0.15)

            VStack(spacing: 0) {
                HStack {
                    Text(state.selectedSettingsTab.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    Button {
                        state.showSettingsWindow = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.onSurfaceVariant)
                            .frame(width: 26, height: 26)
                            .background(theme.surfaceContainerHigh)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch state.selectedSettingsTab {
                        case .quick:
                            quickTab(theme: theme)
                        case .general:
                            generalTab(theme: theme)
                        case .bar:
                            barAndScreenStyleSection(theme: theme)
                            barLayoutSection(theme: theme)
                            barShortcutsSection(theme: theme)
                        case .desktop:
                            desktopWidgetsSection(theme: theme)
                            worldClockSection(theme: theme)
                        case .interface:
                            userCardSection(theme: theme)
                        case .services:
                            soundMixerSection(theme: theme)
                        case .hyprland:
                            hyprlandTab(theme: theme)
                        case .about:
                            aboutTab(theme: theme)
                        case .profile:
                            profileTab(theme: theme)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 980, height: 640)
        .background(
            ZStack {
                if theme.transparency {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                }
                theme.surface
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(theme.outlineVariant, lineWidth: 1)
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.syncWallpaperFromSystemIfNeeded()
            wallpaperRefresh.toggle()
        }
        .onChange(of: state.showSettingsWindow) { _, _ in
            state.syncWallpaperFromSystemIfNeeded()
            wallpaperRefresh.toggle()
        }
    }

    private var displayName: String {
        let custom = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? monitor.username : custom
    }

    private func sidebar(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    state.selectedSettingsTab = .profile
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(theme.surfaceContainerHigh)
                        if let image = state.userCardAvatarImage {
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        } else {
                            Image(systemName: "person.fill")
                                .foregroundStyle(theme.primary)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(displayName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(1)
                        Text(monitor.macOSVersion)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(state.selectedSettingsTab == .profile ? theme.secondaryContainer.opacity(0.75) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.top, 12)
            .help("Open Avatar, Identity & Presets")

            Button {
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("End4Mac", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                NSWorkspace.shared.open(dir)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                    Text("Config file")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(theme.surfaceContainerHigh)
                .clipShape(Capsule())
                .foregroundStyle(theme.onSurface)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .help("Open ~/Library/Application Support/End4Mac")

            VStack(spacing: 4) {
                ForEach(SettingsTab.sidebarTabs) { tab in
                    let selected = state.selectedSettingsTab == tab
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            state.selectedSettingsTab = tab
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .frame(width: 18)
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(selected ? theme.secondaryContainer.opacity(theme.isDark ? 0.9 : 0.8) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .foregroundStyle(selected ? theme.onSurface : theme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)

            Spacer()
        }
    }

    private func quickTab(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            wallpaperAndColorsSection(theme: theme)
            barAndScreenStyleSection(theme: theme)
            identitySection(theme: theme)
            presetsSection(theme: theme)
        }
    }

    private func generalTab(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            barAndScreenSection(theme: theme)
        }
    }

    // MARK: - Profile / Avatar tab (pasted-image-2/3/4)

    private func profileTab(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            avatarFolderSection(theme: theme)
            profileIdentitySection(theme: theme)
            presetsSection(theme: theme)
        }
    }

    private func avatarImagesInFolder() -> [String] {
        let dir = state.avatarFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dir.isEmpty,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
            return []
        }
        let exts = Set(["png", "jpg", "jpeg", "webp"])
        return entries.sorted().compactMap { name in
            let ext = (name as NSString).pathExtension.lowercased()
            guard exts.contains(ext) else { return nil }
            return (dir as NSString).appendingPathComponent(name)
        }
    }

    private func avatarFolderSection(theme: MaterialTheme) -> some View {
        let avatars = avatarImagesInFolder()
        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Avatar", icon: "person.fill", theme: theme)

            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                Text("Avatar path")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.onSurface)

                TextField("Folder containing avatar images", text: $state.avatarFolderPath)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.surfaceContainerHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    pickAvatarFolder()
                } label: {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Choose avatar folder")

                Button {
                    let url = URL(fileURLWithPath: state.avatarFolderPath)
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 30, height: 30)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Open avatar folder in Finder")
            }

            if avatars.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.system(size: 26))
                        .foregroundStyle(theme.onSurfaceVariant)
                    Text("Pick a folder above to see avatars here")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 10), count: 8), alignment: .leading, spacing: 10) {
                    ForEach(avatars, id: \.self) { path in
                        let selected = state.userCardAvatarImagePath == path
                        Button {
                            state.userCardAvatarImagePath = path
                            state.persistUserCard()
                            state.showToast(title: "Avatar updated", subtitle: URL(fileURLWithPath: path).lastPathComponent, icon: "person.crop.circle")
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                if let img = NSImage(contentsOfFile: path) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .interpolation(.medium)
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(Circle())
                                } else {
                                    Circle()
                                        .fill(theme.surfaceContainerHigh)
                                        .frame(width: 64, height: 64)
                                }
                                if selected {
                                    Circle()
                                        .fill(theme.primary)
                                        .frame(width: 20, height: 20)
                                        .overlay(
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(theme.onPrimary)
                                        )
                                        .offset(x: -2, y: -2)
                                }
                            }
                            .frame(width: 64, height: 64)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func profileIdentitySection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Identity")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.onSurfaceVariant)

            HStack(spacing: 10) {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                Text("Display name")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                Spacer()
                TextField(monitor.username, text: $state.userCardName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(width: 220)
                    .background(theme.surfaceContainerHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(theme.onSurface)
            }

            Divider().opacity(0.12)

            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hostname")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    Text("Requires authentication to change")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                Spacer()
                Button {
                    changeHostname()
                } label: {
                    Text(monitor.hostname)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(theme.surfaceContainerHigh)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.12)

            HStack(spacing: 10) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Description text")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                }
                Spacer()
                HStack(spacing: 6) {
                    pillChoice(title: "Distro", icon: "shippingbox", selected: state.statusMode == "Distro", theme: theme) {
                        state.statusMode = "Distro"
                    }
                    pillChoice(title: "Uptime", icon: "clock", selected: state.statusMode == "Uptime", theme: theme) {
                        state.statusMode = "Uptime"
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
        .onChange(of: state.userCardName) { _, _ in state.persistUserCard() }
    }

    private func pickAvatarFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.avatarFolderPath = url.path
        }
    }

    // MARK: - Shared settings chrome

    private func sectionHeader(_ title: String, icon: String, theme: MaterialTheme) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .frame(width: 28, height: 28)
                .background(theme.surfaceContainerHigh)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)
        }
    }

    private func optionGroup<Content: View>(title: String, icon: String, theme: MaterialTheme, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(theme.onSurfaceVariant)
            content()
        }
    }

    private func settingsToggle(title: String, icon: String, isOn: Binding<Bool>, theme: MaterialTheme) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium))
            Text(title).font(.system(size: 12, weight: .medium))
            Spacer(minLength: 6)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .foregroundStyle(theme.onSurface)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Quick › Bar & Screen (functional, persisted)

    private func barAndScreenStyleSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Bar & Screen", icon: "menubar.rectangle", theme: theme)
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    optionGroup(title: "Bar position", icon: "arrow.up.and.down", theme: theme) {
                        barPositionOptions(theme: theme)
                    }
                    optionGroup(title: "Group style", icon: "square.stack.3d.up", theme: theme) {
                        groupStyleOptions(theme: theme)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 14) {
                    optionGroup(title: "Bar style", icon: "rectangle.3.group", theme: theme) {
                        barStyleOptions(theme: theme)
                    }
                    optionGroup(title: "Screen round corner", icon: "rectangle.inset.filled", theme: theme) {
                        roundCornerOptions(theme: theme)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func barPositionOptions(theme: MaterialTheme) -> some View {
        HStack(spacing: 6) {
            ForEach(BarPosition.allCases) { pos in
                let supported = pos == .top || pos == .bottom
                pillChoice(title: pos.rawValue, icon: pos.icon, selected: state.barPosition == pos, theme: theme) {
                    guard supported else { return }
                    state.barPosition = pos
                }
                .opacity(supported ? 1 : 0.38)
                .help(supported ? "Place the bar at the \(pos.rawValue.lowercased()) of the screen" : "Vertical bars aren't supported on macOS yet — use Top or Bottom")
            }
        }
    }

    private func groupStyleOptions(theme: MaterialTheme) -> some View {
        HStack(spacing: 6) {
            ForEach(GroupStyle.allCases) { style in
                pillChoice(title: style.rawValue, icon: style.icon, selected: state.groupStyle == style, theme: theme) {
                    withAnimation(.spring(response: 0.25)) { state.groupStyle = style }
                }
            }
        }
    }

    private func barStyleOptions(theme: MaterialTheme) -> some View {
        HStack(spacing: 6) {
            ForEach(BarStyle.allCases) { style in
                pillChoice(title: style.rawValue, icon: style.icon, selected: state.barStyle == style, theme: theme) {
                    withAnimation(.spring(response: 0.25)) { state.barStyle = style }
                }
            }
        }
    }

    private func roundCornerOptions(theme: MaterialTheme) -> some View {
        HStack(spacing: 6) {
            ForEach(RoundCornerMode.allCases) { mode in
                pillChoice(title: mode.rawValue, icon: mode.icon, selected: state.screenRoundCorner == mode, theme: theme) {
                    state.screenRoundCorner = mode
                }
            }
        }
    }

    // MARK: - Quick › User Card identity (hostname, description text)

    private func identitySection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("User Card", icon: "person.crop.circle", theme: theme)

            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hostname")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    Text("Requires authentication to change")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                Spacer()
                Button {
                    changeHostname()
                } label: {
                    Text(monitor.hostname)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(theme.surfaceContainerHigh)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Change this Mac's host name (asks for your administrator password)")
            }

            Divider().opacity(0.12)

            HStack(spacing: 10) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Description text")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    Text(state.statusMode == "Uptime"
                         ? "Your User Card shows the real time since boot (\(monitor.uptimeText))"
                         : "Your User Card shows the macOS version (\(monitor.macOSVersion))")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                HStack(spacing: 6) {
                    pillChoice(title: "Distro", icon: "shippingbox", selected: state.statusMode == "Distro", theme: theme) {
                        state.statusMode = "Distro"
                    }
                    pillChoice(title: "Uptime", icon: "clock", selected: state.statusMode == "Uptime", theme: theme) {
                        state.statusMode = "Uptime"
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func changeHostname() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Change Hostname"
        alert.informativeText = "Enter a new name for this Mac (letters, numbers and hyphens). macOS will ask for your administrator password."
        alert.addButton(withTitle: "Change")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = monitor.hostname
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !name.isEmpty, name.count <= 63, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            state.showToast(title: "Invalid hostname", subtitle: "Use letters, numbers and hyphens only", icon: "exclamationmark.triangle")
            return
        }
        let script = "do shell script \"/usr/sbin/scutil --set HostName '\(name)' && /usr/sbin/scutil --set LocalHostName '\(name)' && /usr/sbin/scutil --set ComputerName '\(name)'\" with administrator privileges"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        let pipe = Pipe()
        proc.standardError = pipe
        proc.standardOutput = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus == 0 {
                monitor.refreshHostname()
                state.showToast(title: "Hostname changed", subtitle: name, icon: "checkmark.circle")
            } else {
                state.showToast(title: "Hostname not changed", subtitle: "Administrator approval is required", icon: "exclamationmark.triangle")
            }
        } catch {
            state.showToast(title: "Hostname not changed", subtitle: error.localizedDescription, icon: "exclamationmark.triangle")
        }
    }

    // MARK: - User Card (images, name, status, quip)

    private func userCardSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("User Card & Widgets", systemImage: "person.crop.circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            HStack(alignment: .top, spacing: 14) {
                userCardImagePicker(
                    title: "Circle image",
                    subtitle: "Large circle above the card",
                    preview: state.userCardCircleImage,
                    size: 84,
                    isCustom: state.userCardCircleImagePath != nil,
                    theme: theme,
                    onPick: { pickUserCardImage(forCircle: true) },
                    onReset: {
                        state.userCardCircleImagePath = nil
                        state.persistUserCard()
                    }
                )
                userCardImagePicker(
                    title: "Avatar",
                    subtitle: "Small avatar on the card",
                    preview: state.userCardAvatarImage,
                    size: 64,
                    isCustom: state.userCardAvatarImagePath != nil,
                    theme: theme,
                    onPick: { pickUserCardImage(forCircle: false) },
                    onReset: {
                        state.userCardAvatarImagePath = nil
                        state.persistUserCard()
                    }
                )
            }

            HStack(spacing: 12) {
                userCardColorWell("Widget color (all widgets)", hex: $state.userCardBackgroundHex, theme: theme)
                userCardColorWell("Text & icon color (all widgets)", hex: $state.userCardTextHex, theme: theme)
                userCardColorWell("Accent · Lock & badges", hex: $state.userCardAccentHex, theme: theme)
                Button {
                    state.resetUserCardColors()
                } label: {
                    Label("Reset colors", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 16)
            }

            HStack(spacing: 12) {
                userCardField("Name", placeholder: "Auto: \(monitor.usernameAtHost)", text: $state.userCardName, theme: theme)
                userCardField("Status line", placeholder: "Auto: \(monitor.uptimeText)", text: $state.userCardStatus, theme: theme)
            }
            userCardField("Weather quip", placeholder: "Auto: \(monitor.weatherQuip)", text: $state.descriptionText, theme: theme)

            Text("Widget color, text color and accent apply globally to every desktop widget: User Card, World Clock, Image Converter, Clock, Media, Weather and Resources. Name, status and quip are optional — leave a field empty to use live values from this Mac (username@hostname, real uptime, and a quip based on the real weather). Everything applies instantly and saves automatically.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .padding(16)
        .glassCard(theme: theme, cornerRadius: 18)
        .onChange(of: state.userCardName) { _, _ in state.persistUserCard() }
        .onChange(of: state.userCardStatus) { _, _ in state.persistUserCard() }
        .onChange(of: state.descriptionText) { _, _ in state.persistUserCard() }
        .onChange(of: state.userCardBackgroundHex) { _, _ in state.persistUserCard() }
        .onChange(of: state.userCardTextHex) { _, _ in state.persistUserCard() }
        .onChange(of: state.userCardAccentHex) { _, _ in state.persistUserCard() }
    }

    private func userCardColorWell(_ title: String, hex: Binding<String>, theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
            HStack(spacing: 8) {
                ColorPicker(
                    "",
                    selection: Binding<Color>(
                        get: {
                            Color(nsColor: NSColor(hex: hex.wrappedValue) ?? .gray)
                        },
                        set: { newColor in
                            if let hexString = NSColor(newColor).usingColorSpace(.sRGB)?.hexString {
                                hex.wrappedValue = hexString
                            }
                        }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
                Text(hex.wrappedValue.uppercased())
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.surfaceContainerHigh)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func userCardImagePicker(
        title: String,
        subtitle: String,
        preview: NSImage?,
        size: CGFloat,
        isCustom: Bool,
        theme: MaterialTheme,
        onPick: @escaping () -> Void,
        onReset: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(theme.surfaceContainerHigh)
                if let preview {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(theme.onSurfaceVariant)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onSurface)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
                HStack(spacing: 6) {
                    Button(action: onPick) {
                        Label(isCustom ? "Change…" : "Choose…", systemImage: "photo.on.rectangle")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.primary)
                            .foregroundStyle(theme.onPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    if isCustom {
                        Button(action: onReset) {
                            Text("Reset")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(theme.surfaceContainerHigh)
                                .foregroundStyle(theme.onSurface)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(theme.surfaceContainerHigh.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func userCardField(_ title: String, placeholder: String, text: Binding<String>, theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surfaceContainerHigh)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(theme.onSurface)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pickUserCardImage(forCircle: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            if forCircle {
                state.setUserCardCircleImage(from: url)
            } else {
                state.setUserCardAvatarImage(from: url)
            }
        }
    }

    private func wallpaperAndColorsSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Wallpaper & Colors", icon: "paintpalette.fill", theme: theme)

            HStack(alignment: .top, spacing: 16) {
                // Wallpaper preview with the eyedropper (pick a new wallpaper).
                let _ = wallpaperRefresh
                let _ = state.wallpaperRevision
                let previewPath = state.effectiveWallpaperPath
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.primary.opacity(0.65), theme.secondaryContainer],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            if let path = previewPath, let img = ShellState.cachedImage(at: path) {
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .id(path)
                            } else {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.artframe")
                                        .font(.system(size: 28))
                                    Text("Current Wallpaper")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(theme.onSurface.opacity(0.8))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .frame(width: 248, height: 174)

                    Button {
                        pickWallpaper()
                    } label: {
                        Image(systemName: "eyedropper")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .padding(9)
                    .help("Pick a new wallpaper: sets it on the desktop and takes its accent color (seed \(state.seedColorHex))")
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        modeButton(title: "Light", icon: "sun.max", active: !state.isDark, theme: theme) {
                            // Choosing Light/Dark by hand leaves Automatic.
                            state.automaticTheme = false
                            withAnimation(.spring(response: 0.3)) { state.isDark = false }
                        }
                        modeButton(title: "Dark", icon: "moon.stars", active: state.isDark, theme: theme) {
                            state.automaticTheme = false
                            withAnimation(.spring(response: 0.3)) { state.isDark = true }
                        }
                    }
                    .opacity(state.automaticTheme ? 0.55 : 1)
                    .help(state.automaticTheme
                          ? "Automatic is on: Light/Dark follows macOS. Pick a mode to take manual control."
                          : "Light or Dark for Settings, the Dock, widgets and menus.")

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(MaterialScheme.allCases) { scheme in
                            let selected = state.scheme == scheme
                            let preview = MaterialTheme(seedHex: state.seedColorHex, isDark: state.isDark, scheme: scheme, transparency: false)
                            Button {
                                withAnimation(.spring(response: 0.25)) { state.scheme = scheme }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: scheme.icon)
                                        .font(.system(size: 10.5))
                                    Text(scheme.rawValue)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .lineLimit(1)
                                    Circle()
                                        .fill(preview.primary)
                                        .frame(width: 5, height: 5)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                                .background(selected ? theme.selectedFill : theme.surfaceContainerHigh)
                                .foregroundStyle(selected ? theme.onSelected : theme.onSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("\(scheme.rawValue): \(scheme.summary)")
                        }
                    }
                }
                .frame(height: 174)
            }

            HStack(spacing: 26) {
                settingsToggle(title: "Transparency", icon: "square.on.square.dashed", isOn: $state.transparencyEnabled, theme: theme)
                    .help("Glass blur behind the Settings window, floating Dock, widgets, menus and toasts. Off = solid cards.")
                settingsToggle(title: "Automatic", icon: "wand.and.stars", isOn: $state.automaticTheme, theme: theme)
                    .help("Follows the macOS Light/Dark appearance and takes the accent color from your desktop wallpaper.")
            }
            .help(automaticCaption)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private var automaticCaption: String {
        if state.automaticTheme {
            return "Automatic is on: following macOS \(state.isDark ? "Dark" : "Light") and using the accent from your wallpaper (\(state.seedColorHex))."
        }
        return "Automatic follows macOS Light/Dark and derives the accent from your desktop wallpaper. Transparency toggles the glass blur; off makes cards solid."
    }

    private func barAndScreenSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Bar, Widgets & Notifications", systemImage: "menubar.rectangle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            Text("End4Mac now has its own built-in bar (no StableBar needed): battery percentage, sound, microphone, Wi‑Fi, Bluetooth, notifications, Desktop/Workspace, real weather, Spaces, date, input source and media.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: $state.notificationsEnabled) {
                Label("Notification cards", systemImage: "bell.badge")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurface)
            }
            .toggleStyle(.switch)

            Toggle(isOn: $state.lockWidgetPositions) {
                Label(state.lockWidgetPositions ? "Lock widget positions (Free mode off)" : "Lock widget positions (Free mode on)", systemImage: state.lockWidgetPositions ? "lock.fill" : "hand.draw")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurface)
            }
            .toggleStyle(.switch)

            HStack(spacing: 10) {
                Button {
                    NotificationCenter.default.post(name: .resetWidgetPositions, object: nil)
                    state.showToast(title: "Widget positions reset", subtitle: "Every widget is back at its default spot", icon: "arrow.counterclockwise")
                } label: {
                    Label("Reset widget positions", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Text("With Free mode on, drag any widget on its own — the whole CPU, RAM, Battery, Clock, Media, Weather, User Card, World Clock or Image Converter card — from anywhere on it or its top-right grip. Positions persist; lock them when you like the layout.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().opacity(0.15)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Weather location")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    Text(monitor.hasWeather ? "\(monitor.cityDisplay) • \(monitor.weatherCondition)" : "Locating…")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                Spacer()
                Button {
                    WeatherService.shared.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    WeatherService.shared.requestLocationAccess()
                } label: {
                    Label("Use my location", systemImage: "location")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.primary)
                        .foregroundStyle(theme.onPrimary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Text("Weather uses your location (macOS will ask for Location permission once) with an IP-based fallback so it works anywhere. Data from Open-Meteo, no API key needed.")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    // MARK: - Bar item arrangement

    private func barLayoutSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Bar Items", systemImage: "arrow.left.and.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            Text("Every item in End4Mac’s own bar has a fixed, numbered spot: battery, volume, mic, Wi‑Fi, Bluetooth, notifications, the dotted leaders, Desktop/Workspace, weather, the shortcut strip (Pomodoro by default), date, input source and the media pill. There is no settings gear cluttering the bar — right-click the bar itself for Arrange mode, widget lock, resets and End4Mac Settings (or add the End4Mac Settings shortcut to the strip). In Arrange mode each item shows its spot number; drag an item and it snaps to the nearest spot and swaps places with whatever is there. Nothing floats freely — items only ever land on those pre-determined spots, the right-most one being the media pill flush with the screen edge.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.isArrangingBar.toggle()
                    }
                    if state.isArrangingBar {
                        state.showToast(title: "Arrange bar items", subtitle: "Drag an item to the spot number you want, then right-click the bar → Finish Arranging", icon: "arrow.left.and.right")
                    }
                } label: {
                    Label(state.isArrangingBar ? "Done arranging" : "Arrange bar items", systemImage: state.isArrangingBar ? "checkmark" : "hand.draw")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(state.isArrangingBar ? theme.primary : theme.surfaceContainerHigh)
                        .foregroundStyle(state.isArrangingBar ? theme.onPrimary : theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    state.resetBarItemSlots()
                    state.showToast(title: "Bar arrangement reset", subtitle: "All bar items returned to their default spots", icon: "arrow.counterclockwise")
                } label: {
                    Label("Reset bar arrangement", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Text(state.isArrangingBar ? "Arrange mode is on: drag items in the bar, then right-click the bar and choose Finish Arranging (or click Done arranging here)." : "You can also right-click anywhere on the bar and choose Arrange Bar Items…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            if !state.barItemSlots.isEmpty {
                Text("\(state.barItemSlots.count) item\(state.barItemSlots.count == 1 ? "" : "s") swapped from the default numbering.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    // MARK: - Bar shortcuts (the middle strip)

    private func barShortcutsSection(theme: MaterialTheme) -> some View {
        let shortcuts = state.barShortcuts
        return VStack(alignment: .leading, spacing: 14) {
            Label("Bar Shortcuts", systemImage: "square.grid.2x2")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            Text("The strip in the middle of the bar — between weather and date — is yours to fill. Add apps and their real icons show up in the bar with a small running dot underneath while the app is open; clicking one works like clicking its Dock icon — it opens the app, or switches straight to the running app and its Desktop. Or add built-in shortcuts: Pomodoro (the numbered 1–5 blocks of a 25-minute focus timer, just like the reference frame; click starts or pauses, right-click resets), Media play/pause, Lock Screen, Mission Control and End4Mac Settings. Up to \(ShellState.maximumBarShortcuts) shortcuts, in the order listed here. By default the strip holds only Pomodoro, so the bar looks exactly like the reference. Right-click any shortcut in the bar to add or remove one quickly.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            if shortcuts.isEmpty {
                Text("No shortcuts yet — the bar shows a small + button in the strip’s spot until you add one below.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(shortcuts.enumerated()), id: \.element.id) { index, shortcut in
                        barShortcutSettingRow(shortcut, index: index, count: shortcuts.count, theme: theme)
                    }
                }
            }

            HStack(spacing: 10) {
                Menu {
                    let existing = Set(shortcuts.map(\.id))
                    let running = ShortcutApp.runningApps(excluding: existing)
                    if running.isEmpty {
                        Text("All running apps are already in the bar")
                    } else {
                        Section("Running Apps") {
                            ForEach(running) { app in
                                Button {
                                    state.addBarShortcut(BarShortcut(kind: .app, bundleID: app.bundleID, name: app.name))
                                } label: {
                                    Label {
                                        Text(app.name)
                                    } icon: {
                                        Image(nsImage: app.icon)
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        state.chooseShortcutApps()
                    } label: {
                        Label("Choose App…", systemImage: "folder")
                    }
                } label: {
                    Label("Add App", systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.primary)
                        .foregroundStyle(theme.onPrimary)
                        .clipShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()

                Menu {
                    let present = Set(shortcuts.filter { $0.kind.isBuiltin }.map(\.kind))
                    ForEach(BarShortcut.Kind.builtins.filter { !present.contains($0) }) { kind in
                        Button {
                            state.addBarShortcut(BarShortcut(kind: kind))
                        } label: {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                    if present.count == BarShortcut.Kind.builtins.count {
                        Text("All built-in shortcuts are already in the bar")
                    }
                } label: {
                    Label("Add Shortcut", systemImage: "bolt")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()

                Button {
                    state.resetBarShortcuts()
                    state.showToast(title: "Bar shortcuts reset", subtitle: "The strip shows the Pomodoro timer again", icon: "arrow.counterclockwise")
                } label: {
                    Label("Reset to Pomodoro", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
                Text("\(shortcuts.count)/\(ShellState.maximumBarShortcuts)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            Text("Apps are launched (or brought to the front with all their windows) when clicked. Pomodoro runs in the bar: five 5-minute dots fill as the 25-minute session counts down. Everything is saved automatically and the bar re-centres itself when the strip grows or shrinks.")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func barShortcutSettingRow(_ shortcut: BarShortcut, index: Int, count: Int, theme: MaterialTheme) -> some View {
        HStack(spacing: 10) {
            if shortcut.kind == .app {
                Image(nsImage: ShortcutApp.icon(for: shortcut))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    .frame(width: 28, height: 26)
            } else {
                ZStack {
                    Circle().fill(theme.surfaceContainerHigh).frame(width: 26, height: 26)
                    Image(systemName: shortcut.kind.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.onSurface)
                }
                .frame(width: 28, height: 26)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(shortcutTitle(shortcut))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(shortcutDetail(shortcut))
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    state.moveBarShortcut(id: shortcut.id, by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Circle())
                        .opacity(index == 0 ? 0.35 : 1)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .help("Move left in the bar")

                Button {
                    state.moveBarShortcut(id: shortcut.id, by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Circle())
                        .opacity(index == count - 1 ? 0.35 : 1)
                }
                .buttonStyle(.plain)
                .disabled(index == count - 1)
                .help("Move right in the bar")

                Button {
                    state.removeBarShortcut(id: shortcut.id)
                } label: {
                    Label("Remove", systemImage: "trash")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Remove from the bar")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.surfaceContainerHigh.opacity(0.55))
        )
    }

    private func shortcutTitle(_ shortcut: BarShortcut) -> String {
        shortcut.kind == .app ? ShortcutApp.displayName(shortcut) : shortcut.kind.title
    }

    private func shortcutDetail(_ shortcut: BarShortcut) -> String {
        switch shortcut.kind {
        case .pomodoro: return "Numbered 1–5 blocks of a 25-minute focus timer • click starts or pauses, right-click resets"
        case .media: return "Plays or pauses whatever media is playing"
        case .lockScreen: return "Locks the screen"
        case .missionControl: return "Opens Mission Control"
        case .settings: return "Opens End4Mac Settings"
        case .app: return "App shortcut • click its icon in the bar to open or switch to it, like the Dock"
        }
    }

    // MARK: - Sound › per-app mixer settings

    private func soundMixerSection(theme: MaterialTheme) -> some View {
        let mixer = AudioMixer.shared
        let apps = mixer.shownApps
        return VStack(alignment: .leading, spacing: 14) {
            Label("Apps Sound Mixer", systemImage: "speaker.wave.2")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            if mixer.isAvailable {
                Text("The Sound popup lists every app that is playing sound, each with its own volume, mute and open button, plus any apps you add here. Drag an app’s slider past the 100% notch to boost it up to 300% with a soft limiter. End4Mac changes an app’s sound with a CoreAudio process tap; it records nothing.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Circle()
                        .fill(permissionColor(mixer.state.permission))
                        .frame(width: 8, height: 8)
                    Text(permissionText(mixer.state.permission))
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    if mixer.state.permission != .allowed {
                        Button {
                            mixer.retryPermission()
                        } label: {
                            Label(mixer.state.permission == .unknown ? "Allow access" : "Ask again", systemImage: "checkmark.shield")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(theme.surfaceContainerHigh)
                                .foregroundStyle(theme.onSurface)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Ask macOS for System Audio Recording permission")
                        if mixer.state.permission == .denied {
                            Button {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Label("Open Privacy Settings", systemImage: "gearshape")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(theme.surfaceContainerHigh)
                                    .foregroundStyle(theme.onSurface)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().opacity(0.15)

                Text("Apps in the Sound popup")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onSurface)

                if apps.isEmpty {
                    Text("No apps yet. Add an app below (or play sound in one) and it will show up in the Sound popup’s Apps card.")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 8) {
                        ForEach(apps) { app in
                            mixerSettingRow(app: app, mixer: mixer, theme: theme)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Menu {
                        let shownIDs = Set(apps.map(\.id))
                        let running = NSWorkspace.shared.runningApplications
                            .filter { $0.activationPolicy == .regular }
                            .filter { app in
                                guard let id = app.bundleIdentifier else { return false }
                                return !shownIDs.contains(id)
                            }
                            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
                        if running.isEmpty {
                            Text("Every running app is already listed")
                        } else {
                            Section("Running Apps") {
                                ForEach(running, id: \.bundleIdentifier) { app in
                                    Button {
                                        guard let id = app.bundleIdentifier else { return }
                                        state.pinMixerApp(bundleID: id, name: app.localizedName ?? id, path: app.bundleURL?.path)
                                    } label: {
                                        Label(app.localizedName ?? "App", systemImage: "app")
                                    }
                                }
                            }
                        }
                        Divider()
                        Button {
                            pickMixerApp()
                        } label: {
                            Label("Choose App…", systemImage: "folder")
                        }
                    } label: {
                        Label("Add app", systemImage: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(theme.primary)
                            .foregroundStyle(theme.onPrimary)
                            .clipShape(Capsule())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Text("Apps you add are pinned to the Sound popup and stay listed even when they are quiet, so you can open them with one click.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }

            } else {
                Text("Per-app volume needs macOS 14.2 or later with CoreAudio process taps. On this Mac the Sound popup shows the system volume, microphone and now-playing controls only.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("In the Sound popup, each app row has its icon, name, boost badge, white volume slider with a percent label, a mute button and a circle button that brings the app to the front or opens it. Use the plus button in the Apps card (or Add app here) to pin running apps or choose any app from Applications; right-click a row to remove a pinned app, reset its volume or pick its output device.")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func permissionColor(_ permission: MixerState.Permission) -> Color {
        switch permission {
        case .allowed: return .green
        case .denied: return .red
        case .asking: return .yellow
        case .unknown: return .gray
        }
    }

    private func permissionText(_ permission: MixerState.Permission) -> String {
        switch permission {
        case .allowed: return "System Audio Recording allowed"
        case .denied: return "System Audio Recording is off for End4Mac"
        case .asking: return "Waiting for System Audio Recording permission…"
        case .unknown: return "System Audio Recording not requested yet"
        }
    }

    private func mixerSettingRow(app: MixerState.App, mixer: AudioMixer, theme: MaterialTheme) -> some View {
        let setting = mixer.state.setting(app.id)
        let pinned = state.mixerPinnedApps.first { $0.bundleID == app.id || $0.name == app.name }
        let icon: NSImage = {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return NSWorkspace.shared.icon(for: .application)
        }()
        return HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    if app.playing {
                        Text("playing")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.onPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.primary))
                    }
                    if pinned != nil {
                        Text("pinned")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.surfaceContainerHigh))
                    }
                    if setting.boost > 1.01 {
                        Text("boost \(Int((setting.boost * 100).rounded()))%")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.surfaceContainerHigh))
                    }
                }
                Text("\(Int((setting.muted ? 0 : setting.volume * setting.boost * 100).rounded()))% • \(setting.muted ? "muted" : "volume")\(mixer.state.outputs.first { $0.uid == setting.output }.map { " • \($0.name)" } ?? "")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Button {
                MixerAppLauncher.open(bundleID: app.id, name: app.name, path: pinned?.path)
            } label: {
                Label(MixerAppLauncher.isRunning(app.id) ? "Open" : "Launch", systemImage: "arrow.up.forward.app")
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(theme.surfaceContainerHigh)
                    .foregroundStyle(theme.onSurface)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            if pinned != nil {
                Button {
                    state.unpinMixerApp(bundleID: pinned?.bundleID ?? app.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 24, height: 24)
                        .background(theme.surfaceContainerHigh)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Remove \(app.name) from the pinned mixer apps")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(theme.surfaceContainerHigh.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func pickMixerApp() {
        let panel = NSOpenPanel()
        panel.title = "Add an App to the Sound Mixer"
        panel.prompt = "Add App"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let id = bundle?.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
        let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        state.pinMixerApp(bundleID: id, name: name, path: url.path)
    }

    private func worldClockSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("World Clock", systemImage: "globe")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)

            Text("These four cities appear in the World Clock widget. Use any IANA time zone ID (for example Europe/London or Asia/Tokyo); offsets and day/night icons update automatically, including daylight saving time.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach($state.worldClockCities) { $city in
                    HStack(spacing: 10) {
                        TextField("City", text: $city.name)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(theme.surfaceContainerHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(theme.onSurface)
                            .frame(width: 150)

                        TextField("Time zone ID (e.g. Asia/Tokyo)", text: $city.timeZoneID)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(theme.surfaceContainerHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(theme.onSurface)

                        Text(worldClockOffset(city.timeZoneID))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(TimeZone(identifier: city.timeZoneID) != nil ? theme.onSurfaceVariant : Color(red: 1.0, green: 0.42, blue: 0.42))
                            .frame(width: 70, alignment: .trailing)

                        Button {
                            state.worldClockCities.removeAll { $0.id == city.id }
                        } label: {
                            Image(systemName: "minus.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(state.worldClockCities.count > 1 ? theme.onSurfaceVariant : theme.onSurfaceVariant.opacity(0.35))
                        }
                        .buttonStyle(.plain)
                        .disabled(state.worldClockCities.count <= 1)
                        .help("Remove this city")
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    addWorldClockCity()
                } label: {
                    Label("Add city", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(state.worldClockCities.count < 4 ? theme.onSurface : theme.onSurfaceVariant.opacity(0.5))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(state.worldClockCities.count >= 4)
                .help(state.worldClockCities.count >= 4 ? "The World Clock widget fits four cities" : "Add a city")

                Button {
                    state.resetWorldClockCities()
                } label: {
                    Label("Reset to my time zone + major cities", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(state.worldClockCities.count)/4 cities")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
        .padding(16)
        .glassCard(theme: theme, cornerRadius: 18)
        .onChange(of: state.worldClockCities) { _, _ in
            state.persistWorldClockCities()
        }
    }

    private func addWorldClockCity() {
        guard state.worldClockCities.count < 4 else { return }
        let candidates: [(String, String)] = [
            ("Los Angeles", "America/Los_Angeles"), ("Paris", "Europe/Paris"),
            ("Dubai", "Asia/Dubai"), ("Singapore", "Asia/Singapore"),
            ("Sydney", "Australia/Sydney"), ("Kolkata", "Asia/Kolkata"),
            ("Seoul", "Asia/Seoul"), ("Melbourne", "Australia/Melbourne"),
            ("São Paulo", "America/Sao_Paulo"), ("Berlin", "Europe/Berlin"),
            ("London", "Europe/London"), ("Tokyo", "Asia/Tokyo"),
            ("New York", "America/New_York"), ("Cairo", "Africa/Cairo"),
            ("Reykjavík", "Atlantic/Reykjavik"), ("Honolulu", "Pacific/Honolulu")
        ]
        let used = Set(state.worldClockCities.map { $0.timeZoneID })
        if let next = candidates.first(where: { !used.contains($0.1) }) {
            state.worldClockCities.append(WorldClockCity(name: next.0, timeZoneID: next.1))
        } else {
            state.worldClockCities.append(WorldClockCity(name: "UTC", timeZoneID: "UTC"))
        }
    }

    private func worldClockOffset(_ identifier: String) -> String {
        guard let tz = TimeZone(identifier: identifier) else { return "Invalid" }
        let seconds = tz.secondsFromGMT(for: Date())
        let sign = seconds >= 0 ? "+" : "-"
        let absolute = abs(seconds)
        let hours = absolute / 3600
        let minutes = (absolute % 3600) / 60
        return minutes == 0 ? "UTC\(sign)\(hours)" : String(format: "UTC%@%d:%02d", sign, hours, minutes)
    }

    // MARK: - Other tabs

    private func desktopWidgetsSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Desktop Widgets", icon: "square.grid.2x2", theme: theme)
            Text("Show or hide each desktop widget. With Free mode on (General → Lock widget positions off) drag any widget anywhere on it to move it.")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 8) {
                ForEach(DesktopWidgetID.allCases) { id in
                    Toggle(isOn: Binding(
                        get: { state.enabledWidgets.contains(id.widgetKind) },
                        set: { _ in state.toggleWidget(id.widgetKind) }
                    )) {
                        Label(id.title, systemImage: id.widgetKind.icon)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.onSurface)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func hyprlandTab(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Hyprland", icon: "display", theme: theme)
            Text("End4Mac is a native macOS shell, so Hyprland (which is Linux-only) isn't required or bundled. The parts of the Hyprland + End4 setup it recreates on macOS:")
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                hyprlandRow("menubar.rectangle", "Top bar", "Built-in bar with arrange mode, bar position / style, group style and rounded screen corners.", theme: theme)
                hyprlandRow("rectangle.3.group", "Workspaces & gestures", "Desktop/Workspace N switches Spaces with Mission Control; the shortcut strip switches to running apps across Spaces like the Dock.", theme: theme)
                hyprlandRow("square.grid.2x2", "Desktop widgets", "Free-moving cards (User Card, Clock, Media, Weather, CPU, RAM, Battery, World Clock, Image Converter) with Free/Lock mode.", theme: theme)
                hyprlandRow("circle.lefthalf.filled", "Material You colors", "Wallpaper-extracted seed, Material schemes, Light/Dark, Automatic and glass Transparency.", theme: theme)
                hyprlandRow("speaker.wave.2", "Audio & media", "Per-app Sound mixer, real now-playing metadata and equalizer bars.", theme: theme)
                hyprlandRow("lock", "Lock & notifications", "Lock Screen shortcut, notification cards and the End4Mac Settings shortcut.", theme: theme)
            }
            .padding(.top, 2)
            Text("Hyprland config files (hyprland.conf, hyprpaper, waybar) don't apply on macOS. Everything End4Mac needs lives in ~/Library/Application Support/End4Mac.")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func hyprlandRow(_ icon: String, _ title: String, _ detail: String, theme: MaterialTheme) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(theme.primary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onSurface)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func aboutTab(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("About End4Mac", icon: "info.circle", theme: theme)
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(theme.primary.opacity(0.9))
                        .frame(width: 64, height: 64)
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(theme.onPrimary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("End4Mac")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.onSurface)
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                    Text("A self-contained macOS desktop shell inspired by end-4's Hyprland setup and StableBar. Built with Swift, AppKit and SwiftUI.")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider().opacity(0.12)
            VStack(alignment: .leading, spacing: 8) {
                aboutRow("System", monitor.macOSVersion, theme: theme)
                aboutRow("Host", monitor.hostname, theme: theme)
                aboutRow("Config", "~/Library/Application Support/End4Mac", theme: theme)
                aboutRow("License", "MIT • bar design credit to StableBar", theme: theme)
            }
            HStack(spacing: 10) {
                Button {
                    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("End4Mac", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dir)
                } label: {
                    Label("Open config folder", systemImage: "folder")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/he3vn/end4mac")!)
                } label: {
                    Label("GitHub", systemImage: "link")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.surfaceContainerHigh)
                        .foregroundStyle(theme.onSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func aboutRow(_ title: String, _ value: String, theme: MaterialTheme) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundStyle(theme.onSurface)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func presetsSection(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Presets", icon: "photo.stack", theme: theme)

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 14))
                    Text("New")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)

                TextField("Name, description (optional)", text: $newPresetName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(theme.surfaceContainerHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(theme.onSurface)
                    .frame(maxWidth: .infinity)
                    .onSubmit { createPreset() }

                if !newPresetName.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button {
                        createPreset()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(theme.selectedFill)
                            .foregroundStyle(theme.onSelected)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Save this look as a preset (use “name, description” to add a description)")
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                ForEach(state.presets) { preset in
                    presetCard(preset, theme: theme)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme: theme, cornerRadius: 18)
    }

    private func createPreset() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.saveNewPreset(name: trimmed)
        newPresetName = ""
    }

    private func presetCard(_ preset: ShellPreset, theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(theme.surfaceContainerHigh)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Text(String(preset.name.prefix(1)).uppercased())
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                    Text(preset.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Menu {
                    Button("Set Wallpaper…") { pickWallpaperForPreset(preset) }
                    Button("Update with Current Look") { state.updatePresetWithCurrentLook(preset) }
                    Button("Apply") { state.applyPreset(preset) }
                    Divider()
                    Button("Remove", role: .destructive) { state.removePreset(preset) }
                } label: {
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(nsColor: NSColor(hex: preset.seedHex) ?? .systemTeal).opacity(0.85),
                            Color.black.opacity(0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(height: 96)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let wp = preset.wallpaperPath, let img = NSImage(contentsOfFile: wp) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 16) {
                Spacer()
                Button("Remove") {
                    state.removePreset(preset)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)

                Button("Apply") {
                    state.applyPreset(preset)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(theme.surfaceContainerHigh)
                .foregroundStyle(theme.onSurface)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 0.6))
                Spacer()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfaceContainerHigh.opacity(0.30))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func modeButton(title: String, icon: String, active: Bool, theme: MaterialTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(active ? theme.selectedFill : theme.surfaceContainerHigh)
            .foregroundStyle(active ? theme.onSelected : theme.onSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func pillChoice(title: String, icon: String, selected: Bool, theme: MaterialTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(selected ? theme.selectedFill : theme.surfaceContainerHigh)
            .foregroundStyle(selected ? theme.onSelected : theme.onSurface)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func pickWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.setWallpaper(url: url, updateSeed: true, animate: true)
            state.showToast(title: "Wallpaper updated", subtitle: url.lastPathComponent, icon: "photo")
        }
    }

    private func pickWallpaperForPreset(_ preset: ShellPreset) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let idx = state.presets.firstIndex(where: { $0.id == preset.id }) {
            state.presets[idx].wallpaperPath = url.path
            if let img = NSImage(contentsOf: url), let hex = MaterialTheme.extractDominantHex(from: img) {
                state.presets[idx].seedHex = hex
            }
            state.persistPresets()
            state.applyPreset(state.presets[idx])
        }
    }
}
