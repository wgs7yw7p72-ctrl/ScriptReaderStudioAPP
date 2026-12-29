import SwiftUI

@main
struct ScriptReaderiOSApp: App {
    @AppStorage("appearance") private var appearance = "System"
    @StateObject private var studio = iOSStudioController()

    var body: some Scene {
        WindowGroup {
            TabView {
                iOSScriptReaderView(studio: studio)
                    .tabItem {
                        Label("Script Reader", systemImage: "text.bubble.fill")
                    }

                iOSVoiceChangerView(studio: studio)
                    .tabItem {
                        Label("Voice Changer", systemImage: "waveform.and.mic")
                    }

                iOSSettingsView(studio: studio)
                    .tabItem {
                        Label("Settings", systemImage: "slider.horizontal.3")
                    }

                iOSLegalPrivacyView(studio: studio)
                    .tabItem {
                        Label("Privacy", systemImage: "hand.raised.fill")
                    }
            }
            .preferredColorScheme(appearance == "System" ? nil : (appearance == "Light" ? .light : .dark))
            .tint(.accentColor)
        }
    }
}
