import SwiftUI

public struct RootStudioView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        ZStack {
            StudioGlassCanvas()

            VStack(spacing: 12) {
                // Unified Liquid Glass Window Header (sits cleanly beside macOS traffic lights)
                ZStack {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                            Text("Script Reader Studio").font(.system(size: 15, weight: .semibold))
                        }

                        Spacer()

                        HStack(spacing: 4) {
                            Menu {
                                Picker("Appearance", selection: $appState.theme) {
                                    ForEach(StudioTheme.allCases) { theme in
                                        Text(theme.rawValue).tag(theme)
                                    }
                                }
                            } label: {
                                Image(systemName: appState.theme == .dark ? "moon.fill" : (appState.theme == .light ? "sun.max.fill" : "circle.lefthalf.filled"))
                                    .font(.system(size: 13))
                                    .frame(width: 28, height: 28)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .help("Switch Studio Theme (System / Light / Dark)")
                            .accessibilityLabel("Switch Studio Theme")
                            .accessibilityValue(appState.theme.rawValue)

                            Button {
                                withAnimation(reduceMotion ? nil : Self.appleFluidSpring) {
                                    appState.isInspectorVisible.toggle()
                                }
                            } label: {
                                Image(systemName: "sidebar.right")
                                    .font(.system(size: 13))
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(appState.isInspectorVisible ? Color.accentColor : Color.secondary)
                            .help("Toggle Inspector Panel (Cmd+Opt+I)")
                            .accessibilityLabel("Toggle Inspector Panel")
                            .accessibilityValue(appState.isInspectorVisible ? "Visible" : "Hidden")

                            Button {
                                appState.isLegalCenterPresented = true
                            } label: {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 13))
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .help("Legal & Privacy Center")
                            .accessibilityLabel("Legal and Privacy Center")

                            Button {
                                appState.isSettingsPresented = true
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 13))
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .help("Preferences (Cmd+,)")
                            .accessibilityLabel("Studio Preferences")
                        }
                    }

                    // Centered Floating Workspace Pill Switcher
                    HStack(spacing: 4) {
                        ForEach(StudioTab.allCases) { tab in
                            let isSelected = appState.selectedTab == tab
                            Button {
                                withAnimation(reduceMotion ? nil : Self.appleFluidSpring) {
                                    appState.selectedTab = tab
                                }
                            } label: {
                                Label(
                                    tab.rawValue,
                                    systemImage: tab == .scriptReader ? "text.alignleft" : "waveform"
                                )
                                .font(.system(.callout, design: .default).weight(isSelected ? .semibold : .regular))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                                .background {
                                    if isSelected {
                                        Capsule(style: .continuous)
                                            .fill(Color.accentColor.opacity(0.18))
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1)
                                            )
                                    }
                                }
                                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tab.rawValue)
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        }
                    }
                    .padding(3)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                }
                .padding(.leading, 16)
                .padding(.trailing, 14)
                .padding(.vertical, 9)
                .background(.bar)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                // Active Studio Workspace
                Group {
                    switch appState.selectedTab {
                    case .scriptReader:
                        ScriptReaderView(vm: appState.scriptReaderVM, showInspector: appState.isInspectorVisible)
                    case .voiceChanger:
                        VoiceChangerView(vm: appState.voiceChangerVM, showInspector: appState.isInspectorVisible)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 920, minHeight: 650)
        .preferredColorScheme(appState.theme.colorScheme)
        .sheet(isPresented: $appState.isSettingsPresented) {
            SettingsSheetView(appState: appState)
        }
        .sheet(isPresented: $appState.isShortcutsPresented) {
            KeyboardShortcutsSheet(appState: appState)
        }
        .sheet(isPresented: $appState.isLegalCenterPresented) {
            LegalPrivacyCenterView(appState: appState)
        }
    }
}

private struct KeyboardShortcutsSheet: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keyboard Shortcuts")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                shortcutRow("Cmd + 1", "Switch to Script Reader")
                shortcutRow("Cmd + 2", "Switch to Voice Changer Studio")
                shortcutRow("Cmd + O", "Open Script File (.txt, .md, .rtf)")
                shortcutRow("Cmd + Opt + I", "Toggle Right Inspector Panel")
                shortcutRow("Cmd + ,", "Open Studio Preferences")
                shortcutRow("Cmd + ?", "Show Keyboard Shortcuts")
            }

            HStack {
                Spacer()
                Button("Done") {
                    appState.isShortcutsPresented = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.16))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .frame(width: 110, alignment: .leading)
            Text(desc)
                .font(.callout)
            Spacer()
        }
    }
}
