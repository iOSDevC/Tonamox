import SwiftUI
import TerminalBridgeKit

/// The battery's temperature on a 0,0–1,2 slider, with the setting's explanation and an info sheet. The whole run
/// and «Repetir fallidas» use it.
struct BatteryTemperatureControls: View {
    @Binding var storedValue: Double
    let isEnabled: Bool
    @State private var showsInfo = false

    private var value: Double { TemperatureText.snapped(storedValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(TemperatureText.title(value), systemImage: "thermometer.medium")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .accessibilityHidden(true)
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
                .accessibilityIdentifier("probes.temperatureInfo")
            }
            Slider(value: $storedValue, in: TemperatureText.range, step: TemperatureText.step) {
                Text(verbatim: TemperatureText.sliderAccessibilityLabel)
            } minimumValueLabel: {
                Text(verbatim: TemperatureText.valueText(TemperatureText.range.lowerBound)).font(.caption).accessibilityHidden(true)
            } maximumValueLabel: {
                Text(verbatim: TemperatureText.valueText(TemperatureText.range.upperBound)).font(.caption).accessibilityHidden(true)
            }
            .accessibilityValue(TemperatureText.valueText(value))
            .accessibilityHint(TemperatureText.explanation(value))
            .disabled(!isEnabled)
            .accessibilityIdentifier("probes.temperatureSlider")
            Text(verbatim: TemperatureText.explanation(value))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("probes.temperatureExplanation")
            if let note = TemperatureText.batteryDefaultNote(value) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: TemperatureText.runNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $showsInfo) {
            TemperatureInfoSheet()
        }
    }
}
