import SwiftUI

struct TunnelPlaybackSurface: NSViewRepresentable {
    let bundle: Bundle
    let framesPerSecond: Int
    var settings: TunnelSettings = .original
    var hallRequest = 0

    final class Coordinator {
        var lastHallRequest: Int

        init(hallRequest: Int) {
            lastHallRequest = hallRequest
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hallRequest: hallRequest)
    }

    func makeNSView(context: Context) -> NSView {
        do {
            let view = try TunnelVideoView(bundle: bundle, framesPerSecond: framesPerSecond)
            view.settings = settings
            view.setAccessibilityLabel("Cosmic wormhole flight")
            view.setPresentationEnabled(true)
            return view
        } catch {
            let label = NSTextField(wrappingLabelWithString: "Tunnel Preview couldn’t start.\n\(error.localizedDescription)")
            label.alignment = .center
            label.textColor = .white

            let background = NSView()
            background.wantsLayer = true
            background.layer?.backgroundColor = NSColor.black.cgColor
            background.addSubview(label)
            label.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: background.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: background.centerYAnchor),
                label.leadingAnchor.constraint(greaterThanOrEqualTo: background.leadingAnchor, constant: 24),
                label.trailingAnchor.constraint(lessThanOrEqualTo: background.trailingAnchor, constant: -24)
            ])
            return background
        }
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let video = view as? TunnelVideoView else { return }
        video.settings = settings
        if hallRequest != context.coordinator.lastHallRequest {
            context.coordinator.lastHallRequest = hallRequest
            video.requestGrandHall()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        (view as? TunnelVideoView)?.setPresentationEnabled(false)
    }
}
