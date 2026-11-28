import SwiftUI

@main
struct TunnelPreviewApp: App {
    @State private var settings = TunnelSettings.original
    @State private var hallRequest = 0

    var body: some Scene {
        WindowGroup("Tunnel Preview") {
            TunnelPlaybackSurface(bundle: .main, framesPerSecond: 60, settings: settings, hallRequest: hallRequest)
                .frame(minWidth: 400, minHeight: 250)
                .ignoresSafeArea()
        }
        .defaultSize(width: 960, height: 600)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("Tunnel") {
                Picker("Style", selection: $settings.palette) {
                    ForEach(TunnelPalette.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Divider()
                Button("Show a Hall") { hallRequest &+= 1 }
                    .keyboardShortcut("h", modifiers: [])
                    .disabled(settings.palette.wallMaterial == .light)
            }
        }
    }
}
