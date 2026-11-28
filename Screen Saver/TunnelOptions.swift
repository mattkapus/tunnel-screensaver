import SwiftUI

struct TunnelOptions: View {
    static let preferredWindowSize = CGSize(width: 550, height: 684)
    private static let blogURL = URL(string: "https://beautifulsurrender2016.wordpress.com/beautiful-surrender/")!

    let bundle: Bundle
    @State var settings: TunnelSettings
    let finish: (TunnelSettings?) -> Bool
    @State private var saveFailed = false
    @State private var hallRequest = 0

    private var speckSliderValue: Binding<Double> {
        let levels = TunnelSpecks.allCases
        return Binding {
            Double(levels.firstIndex(of: settings.specks) ?? 0)
        } set: { value in
            guard (0...Double(levels.count - 1)).contains(value) else { return }
            settings.specks = levels[Int(value.rounded())]
        }
    }

    private var paletteSelection: Binding<TunnelPalette> {
        Binding {
            settings.palette
        } set: { palette in
            settings.selectPalette(palette)
        }
    }

    private var gemstoneDensityLabel: Text {
        switch settings.gemstoneAmount {
        case 0: Text("None")
        case 1: Text("Lots")
        default: Text(settings.gemstoneAmount, format: .percent.precision(.fractionLength(0)))
        }
    }

    private enum Section: String {
        case flight, appearance
    }

    @State private var section = Section.flight

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TunnelPlaybackSurface(bundle: bundle, framesPerSecond: 30, settings: settings, hallRequest: hallRequest)
                .frame(height: 268)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            HStack {
                Picker("Options section", selection: $section) {
                    Text("Flight").tag(Section.flight)
                    Text("Appearance").tag(Section.appearance)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Spacer()
                if settings.palette.wallMaterial != .light {
                    Button("Show a Hall") { hallRequest &+= 1 }
                        .keyboardShortcut("h", modifiers: [])
                        .help("Bring a hall forward in this preview (H).")
                }
            }

            ScrollView {
                switch section {
                case .flight: flightControls
                case .appearance: appearanceControls
                }
            }
            .frame(idealHeight: 230, maxHeight: 230)

            if saveFailed {
                Text("Settings couldn’t be saved.")
                    .foregroundStyle(.red)
            }
            Divider()
            HStack {
                Button("Reset to Defaults") { settings = .original }
                    .disabled(settings == .original)
                Spacer()
                Button("Cancel") { _ = finish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { saveFailed = !finish(settings) }
                    .keyboardShortcut(.defaultAction)
            }

            HStack {
                Text("Created by Matthew Kapus")
                    .foregroundStyle(.secondary)
                Spacer()
                Link("Beautiful Surrender", destination: Self.blogURL)
            }
            .font(.callout)
        }
        .padding(20)
        .frame(width: Self.preferredWindowSize.width)
    }

    private var flightControls: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
            GridRow {
                Text("Speed")
                Slider(value: $settings.speed, in: TunnelSettings.speedRange, step: 0.05) {
                    Text("Speed")
                }
                .labelsHidden()
                Text("\(settings.speed, format: .number.precision(.fractionLength(2)))×")
                    .monospacedDigit()
                    .frame(minWidth: 68, alignment: .trailing)
                    .gridColumnAlignment(.trailing)
            }
            GridRow {
                Text("Camera motion")
                Slider(value: $settings.cameraMotion, in: TunnelSettings.cameraMotionRange, step: 0.05) {
                    Text("Camera motion")
                }
                .labelsHidden()
                .accessibilityHint("Controls how much the camera tilts and drifts in turns.")
                Text(settings.cameraMotion, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
            GridRow {
                Text("Branch frequency")
                Slider(value: $settings.branchFrequency, in: TunnelSettings.detailAmountRange, step: 0.05) {
                    Text("Branch frequency")
                } minimumValueLabel: {
                    Text("Rare")
                } maximumValueLabel: {
                    Text("Frequent")
                }
                .labelsHidden()
                .accessibilityHint("Changes how often you encounter forks and incoming tunnels.")
                Text(settings.branchFrequency, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
        }
    }

    private var appearanceControls: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
            GridRow {
                Text("Tunnel style")
                Picker("Tunnel style", selection: paletteSelection) {
                    ForEach(TunnelPalette.allCases) { palette in
                        Text(palette.title).tag(palette)
                    }
                }
                .labelsHidden()
            }
            if settings.palette == .dirt || settings.palette == .dirtAndStone {
                detailSlider("Roots", value: $settings.rootAmount)
            }
            if settings.palette == .stone || settings.palette == .dirtAndStone {
                detailSlider("Gold veins", value: $settings.goldAmount)
                detailSlider("Silver veins", value: $settings.silverAmount)
                GridRow {
                    Text("Gemstones")
                    Slider(value: $settings.gemstoneAmount, in: TunnelSettings.detailAmountRange, step: 0.05) {
                        Text("Gemstones")
                    }
                    .labelsHidden()
                    .accessibilityValue(gemstoneDensityLabel)
                    .accessibilityHint("Controls how many gemstones are embedded in the rock.")
                    gemstoneDensityLabel.monospacedDigit()
                }
            }
            GridRow {
                Text("Specks")
                Slider(value: speckSliderValue, in: 0...Double(TunnelSpecks.allCases.count - 1), step: 1) {
                    Text("Specks")
                }
                .labelsHidden()
                .accessibilityValue(settings.specks.title)
                Text(settings.specks.title)
                    .frame(minWidth: 68, alignment: .trailing)
                    .gridColumnAlignment(.trailing)
            }
            GridRow {
                Text("Wall glow")
                Slider(value: $settings.glow, in: TunnelSettings.glowRange, step: 0.05) {
                    Text("Wall glow")
                }
                .labelsHidden()
                Text(settings.glow, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
            GridRow {
                Text("Wall transparency")
                Slider(value: $settings.wallTransparency, in: TunnelSettings.wallTransparencyRange, step: 0.05) {
                    Text("Wall transparency")
                }
                .labelsHidden()
                .accessibilityHint("Lets you see farther bends through the walls.")
                Text(settings.wallTransparency, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
        }
    }

    private func detailSlider(_ title: LocalizedStringKey, value: Binding<Double>) -> some View {
        GridRow {
            Text(title)
            Slider(value: value, in: TunnelSettings.detailAmountRange, step: 0.05) {
                Text(title)
            }
            .labelsHidden()
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
        }
    }
}
