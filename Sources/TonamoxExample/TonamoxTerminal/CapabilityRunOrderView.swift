import SwiftUI
import TerminalBridgeKit

/// «Orden de ejecución»: per level of the picker's choice, its probes in the order a run executes them, dragged to
/// reorder, each with its checkmark. Area rows above the probes check or uncheck a whole area; they stay outside
/// the movable rows, since the execution order crosses areas. A sampled level lists its pool by area, without a
/// custom order, and marks the stored sample. Locked while a run goes.
struct CapabilityRunOrderView: View {
    @ObservedObject var runner: CapabilityRunner
    let levels: [CapabilityLevel]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                summarySection
                ForEach(levels, id: \.self) { level in
                    if level.isSampled {
                        sampledSection(level)
                    } else {
                        levelSection(level)
                    }
                }
            }
            // Always in edit mode, so the drag handles show without an Editar button.
            .environment(\.editMode, .constant(.active))
            .navigationTitle(CapabilityText.runOrder)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                        .accessibilityIdentifier("probes.runOrder.done")
                }
            }
            .disabled(!runner.canEditRunPlan)
        }
    }

    private var summarySection: some View {
        Section {
            let count = runner.runPlan.includedCount(in: levels)
            Label(CapabilityText.runSummary(included: count.included, total: count.total),
                  systemImage: CapabilityText.checkedSymbol)
                .accessibilityIdentifier("probes.runOrder.summary")
            if let warning = CapabilityText.plannedSafetyIncomplete(runner.runPlan.excludedSafetyProbes(in: levels)) {
                Label(warning, systemImage: CapabilityText.excludedSymbol)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("probes.runOrder.safetyIncomplete")
            }
        }
    }

    private func levelSection(_ level: CapabilityLevel) -> some View {
        Section {
            ForEach(level.areas, id: \.self) { area in
                areaRow(area, in: level)
            }
            ForEach(Array(runner.runPlan.order(of: level).enumerated()), id: \.element.id) { item in
                row(item.element, position: item.offset + 1)
            }
            .onMove { source, destination in
                runner.moveProbes(in: level, fromOffsets: source, toOffset: destination)
            }
            Button(CapabilityText.resetOrder, systemImage: "arrow.counterclockwise") {
                runner.resetOrder(of: level)
            }
            .disabled(!runner.runPlan.hasCustomOrder(level))
            .accessibilityIdentifier(CapabilityText.resetOrderIdentifier + "." + level.rawValue)
            resetSelectionButton(level)
        } header: {
            Text(verbatim: level.label)
        } footer: {
            Text(verbatim: AppLanguage.current.sentences([CapabilityText.areasFooter, CapabilityText.runOrderFooter]))
        }
    }

    private func sampledSection(_ level: CapabilityLevel) -> some View {
        let sampled = Set(runner.runPlan.sample(of: level).map(\.id))
        return Section {
            ForEach(level.areas, id: \.self) { area in
                areaRow(area, in: level)
                ForEach(Array(level.probes.filter { $0.area == area }.enumerated()), id: \.element.id) { item in
                    row(item.element, position: item.offset + 1, inSample: sampled.contains(item.element.id))
                }
                .moveDisabled(true)
            }
            Button(CapabilityText.redrawSample, systemImage: CapabilityText.redrawSampleSymbol) {
                runner.redrawSample(of: level)
            }
            .disabled(runner.runPlan.excludesEverything(in: level))
            .accessibilityIdentifier(CapabilityText.redrawSampleIdentifier + "." + level.rawValue)
            resetSelectionButton(level)
        } header: {
            Text(verbatim: level.label)
        } footer: {
            Text(verbatim: AppLanguage.current.sentences([CapabilityText.areasFooter, CapabilityText.sampleFooter]))
        }
    }

    private func resetSelectionButton(_ level: CapabilityLevel) -> some View {
        Button(CapabilityText.resetSelection, systemImage: CapabilityText.resetSelectionSymbol) {
            runner.resetSelection(in: level)
        }
        .disabled(runner.runPlan.excludedIDs(in: level).isEmpty)
        .accessibilityIdentifier(CapabilityText.resetSelectionIdentifier + "." + level.rawValue)
    }

    private func areaRow(_ area: Capability, in level: CapabilityLevel) -> some View {
        let selection = runner.runPlan.areaSelection(area, in: level)
        return Button {
            runner.toggleArea(area, in: level)
        } label: {
            Label {
                Text(verbatim: CapabilityText.areaCount(area, in: level, plan: runner.runPlan))
                    .font(.callout.weight(.semibold))
            } icon: {
                Image(systemName: CapabilityText.areaSymbol(selection))
            }
        }
        .accessibilityAddTraits(selection == .all ? .isSelected : [])
        .accessibilityIdentifier(CapabilityText.runOrderAreaIdentifier(area, in: level))
    }

    private func row(_ probe: CapabilityProbe, position: Int, inSample: Bool = false) -> some View {
        let isExcluded = runner.runPlan.isExcluded(probe.id)
        let caption = isExcluded ? CapabilityText.excluded
            : inSample ? probe.area.title + " · " + CapabilityText.inSample : probe.area.title
        return Button {
            runner.setExcluded(!isExcluded, probeID: probe.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isExcluded ? CapabilityText.uncheckedSymbol : CapabilityText.checkedSymbol)
                    .imageScale(.large)
                    .foregroundStyle(isExcluded ? Color.secondary : Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(position). \(probe.title)")
                        .strikethrough(isExcluded)
                    Text(verbatim: caption)
                        .font(.caption)
                        .foregroundStyle(inSample ? Color.accentColor : Color.secondary)
                }
            }
        }
        .foregroundStyle(isExcluded ? .secondary : .primary)
        .accessibilityAddTraits(isExcluded ? [] : .isSelected)
        .accessibilityHint(Text(verbatim: isExcluded ? CapabilityText.includeProbe : CapabilityText.excludeProbe))
        .accessibilityIdentifier(CapabilityText.runOrderRowIdentifier(probe.id))
    }
}
