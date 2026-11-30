import SwiftUI
import TerminalBridgeKit

/// What temperature is, with the softmax formula drawn as a fraction.
struct TemperatureInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(TemperatureText.sheetParagraphs, id: \.self) { paragraph in
                        Text(verbatim: paragraph)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(verbatim: TemperatureText.formulaHeading)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        TemperatureFormula()
                            .frame(maxWidth: .infinity)
                        ScrollView(.horizontal, showsIndicators: false) {
                            TemperatureFormula()
                        }
                    }
                    Text(verbatim: TemperatureText.formulaLegend)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
            }
            .navigationTitle(TemperatureText.sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(TemperatureText.sheetDone) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TemperatureFormula: View {
    var body: some View {
        HStack(spacing: 10) {
            FormulaTerm(runs: TemperatureText.formulaLeftRuns)
            VStack(spacing: 4) {
                FormulaTerm(runs: TemperatureText.formulaNumeratorRuns)
                // The denominator is the wider term, so its width sets the fraction bar.
                FormulaTerm(runs: TemperatureText.formulaDenominatorRuns)
                    .padding(.top, 4)
                    .overlay(alignment: .top) {
                        Rectangle().frame(height: 1)
                    }
            }
        }
        .font(.system(.title3, design: .serif))
        .lineLimit(1)
        .fixedSize()
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TemperatureText.formulaAccessibilityLabel)
        .accessibilityIdentifier("temperature.formula")
    }
}

private struct FormulaTerm: View {
    let runs: [TemperatureFormulaRun]
    @ScaledMetric(relativeTo: .title3) private var subscriptDrop = 5

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(runs.enumerated()), id: \.offset) { item in
                if item.element.isSubscript {
                    Text(verbatim: item.element.text)
                        .font(.system(.footnote, design: .serif))
                        .baselineOffset(-subscriptDrop)
                } else {
                    Text(verbatim: item.element.text)
                }
            }
        }
    }
}
