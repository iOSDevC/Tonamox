import SwiftUI
import TerminalBridgeKit

/// The chat's temperature: the model's recommendation or the user's value on the battery's 0,0–1,2 slider.
struct ChatTemperatureControls: View {
    @Binding var mode: ChatTemperatureMode
    @Binding var customValue: Double
    /// The selected model's effective values; nil with no model selected.
    let sampling: ChatSampling?
    @State private var showsInfo = false

    private var value: Double { TemperatureText.snapped(customValue) }

    var body: some View {
        if sampling?.origin == .notApplicable {
            Text(verbatim: ChatSamplingText.notApplicable)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("model.temperatureNotApplicable")
        } else {
            Picker(selection: $mode) {
                ForEach(ChatTemperatureMode.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            } label: {
                Text(verbatim: ChatSamplingText.pickerTitle)
            }
            .accessibilityIdentifier("model.temperatureMode")
            if mode == .custom {
                slider
            }
            if let sampling {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: ChatSamplingText.summary(sampling))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("model.temperatureEffective")
                    Spacer(minLength: 8)
                    Button {
                        showsInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .imageScale(.large)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(TemperatureText.infoAccessibilityLabel)
                    .accessibilityIdentifier("model.temperatureInfo")
                }
                .sheet(isPresented: $showsInfo) {
                    TemperatureInfoSheet()
                }
            }
        }
    }

    private var slider: some View {
        VStack(alignment: .leading, spacing: 6) {
            Slider(value: $customValue, in: TemperatureText.range, step: TemperatureText.step) {
                Text(verbatim: ChatSamplingText.sliderAccessibilityLabel)
            } minimumValueLabel: {
                Text(verbatim: TemperatureText.valueText(TemperatureText.range.lowerBound)).font(.caption)
                    .accessibilityHidden(true)
            } maximumValueLabel: {
                Text(verbatim: TemperatureText.valueText(TemperatureText.range.upperBound)).font(.caption)
                    .accessibilityHidden(true)
            }
            .accessibilityValue(TemperatureText.valueText(value))
            .accessibilityHint(TemperatureText.explanation(value))
            .accessibilityIdentifier("model.temperatureSlider")
            Text(verbatim: TemperatureText.explanation(value))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }
}
