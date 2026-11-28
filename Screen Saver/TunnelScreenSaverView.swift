import OSLog
import ScreenSaver
import SwiftUI

@objc(TunnelScreenSaverView)
final class TunnelScreenSaverView: ScreenSaverView {
    private static let settingsKey = "flightSettings"
    private let logger = Logger(subsystem: "com.mattkapus.tunnelscreensaver", category: "ScreenSaver")
    private let optionsDefaults = ScreenSaverDefaults(forModuleWithName: "com.mattkapus.tunnelscreensaver")
    private var tunnelView: TunnelVideoView?
    private var optionsWindow: NSWindow?

    private var savedSettings: TunnelSettings {
        TunnelSettings(preferences: optionsDefaults?.dictionary(forKey: Self.settingsKey) ?? [:])
    }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if let optionsWindow { return optionsWindow }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: TunnelOptions.preferredWindowSize),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.title = "Tunnel Screensaver"
        let options = TunnelOptions(
            bundle: Bundle(for: Self.self), settings: savedSettings
        ) { [weak self, weak window, optionsDefaults, logger] settings in
            if let settings {
                guard let optionsDefaults else {
                    logger.error("Unable to access Tunnel Screensaver preferences")
                    return false
                }
                optionsDefaults.set(settings.preferences, forKey: Self.settingsKey)
                guard optionsDefaults.synchronize() else {
                    logger.error("Unable to commit Tunnel Screensaver preferences")
                    return false
                }
                self?.tunnelView?.settings = settings
                logger.info("Saved tunnel options")
            }
            if let window {
                let response: NSApplication.ModalResponse = settings == nil ? .cancel : .OK
                if let parent = window.sheetParent {
                    parent.endSheet(window, returnCode: response)
                } else {
                    // The legacy remote host may manage the sheet without an AppKit parent.
                    NSApp.endSheet(window, returnCode: response.rawValue)
                }
            }
            self?.optionsWindow = nil
            return true
        }
        window.contentView = NSHostingView(rootView: options)
        optionsWindow = window
        return window
    }

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func startAnimation() {
        // System Settings can request a small rendering surface without setting isPreview.
        let isThumbnail = max(bounds.width, bounds.height) < 600
        let framesPerSecond = isThumbnail ? 30 : 60
        // The host manages the saver lifecycle. The display link drives the animation.
        animationTimeInterval = 1
        super.startAnimation()
        guard tunnelView == nil else { return }

        do {
            let view = try TunnelVideoView(
                bundle: Bundle(for: Self.self), framesPerSecond: framesPerSecond
            )
            view.settings = savedSettings
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
            tunnelView = view
            let width = Int(bounds.width)
            let height = Int(bounds.height)
            let settings = view.settings
            logger.info("Started tunnel animation at \(width) × \(height) points, target: \(framesPerSecond) fps, speed: \(settings.speed), palette: \(settings.palette.rawValue, privacy: .public), specks: \(settings.specks.rawValue), glow: \(settings.glow), camera motion: \(settings.cameraMotion), wall transparency: \(settings.wallTransparency)")
            view.setPresentationEnabled(true)
        } catch {
            logger.error("Could not start tunnel animation: \(error.localizedDescription, privacy: .public)")
        }
    }

    override func animateOneFrame() {
        // The host's slow callback refreshes preferences for already-open thumbnails.
        // Drawing remains driven by the display link.
        tunnelView?.settings = savedSettings
    }

    override func stopAnimation() {
        super.stopAnimation()
        releaseRenderer()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            releaseRenderer()
        }
    }

    private func releaseRenderer() {
        guard let view = tunnelView else { return }
        view.setPresentationEnabled(false)
        tunnelView = nil
        view.removeFromSuperview()
        logger.info("Released tunnel renderer")
    }
}
