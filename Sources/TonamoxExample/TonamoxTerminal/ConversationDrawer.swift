import SwiftUI
import TerminalBridgeKit

/// The leading toolbar button that opens the drawer; a dot shows when the web server is on or has a problem, or the
/// Bluetooth keyboard is on and cannot type.
struct DrawerButton: View {
    let webServer: WebServerController
    @ObservedObject var keyboard: BluetoothKeyboard
    let action: () -> Void

    var body: some View {
        let status = webServer.status
        let readiness = keyboard.readiness
        Button(action: action) {
            // Not a `Label`: the toolbar keeps only a label's symbol and drops its overlay.
            ZStack(alignment: .topTrailing) {
                Image(systemName: TerminalHistoryText.openDrawerSymbol)
                if let dot = DrawerStatus.drawerButtonDot(webServer: status, keyboard: readiness) {
                    StatusDotView(dot: dot)
                        .offset(x: 5, y: -5)
                }
            }
        }
        .accessibilityLabel(Text(verbatim: TerminalHistoryText.openDrawer))
        .accessibilityValue(Text(verbatim: DrawerStatus.drawerButtonAccessibilityValue(webServer: status,
                                                                                       keyboard: readiness)))
        .accessibilityIdentifier("terminal.drawer.button")
    }
}

/// Green while something works, orange when it needs the user.
struct StatusDotView: View {
    let dot: StatusDot

    var body: some View {
        Circle()
            .fill(dot == .problem ? Color.orange : Color.green)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

/// The top-right menu: a new or a temporary conversation, the same actions as the drawer's first rows.
struct NewConversationMenu: View {
    @ObservedObject var chat: TerminalChatViewModel

    var body: some View {
        let canSwitch = chat.canSwitchConversation
        Menu {
            ForEach(NewConversationChoice.allCases, id: \.self) { choice in
                Button {
                    chat.startNewConversation(temporary: choice.isTemporary)
                } label: {
                    Label(choice.title, systemImage: choice.symbol)
                }
                .disabled(!canSwitch)
                .accessibilityIdentifier(choice.menuItemIdentifier)
            }
        } label: {
            Label(TerminalHistoryText.newConversation, systemImage: "ellipsis.message")
                // Explicit colour: a toolbar item would take the app's blue tint.
                .foregroundStyle(Color.primary)
        }
        .tint(.primary)
        .accessibilityHint(Text(verbatim: NewConversationChoice.menuAccessibilityHint(canSwitch: canSwitch)))
        .accessibilityIdentifier(NewConversationChoice.menuIdentifier)
    }
}

/// Side drawer: downloads in progress, the saved history by day, and every setting pinned at the bottom. New and
/// temporary conversations start from the top-right menu.
struct ConversationDrawerPanel: View {
    @ObservedObject var chat: TerminalChatViewModel
    let webServer: WebServerController
    /// Closes the drawer, then runs the action, so a push or sheet never starts under the sliding panel.
    let close: (_ then: (() -> Void)?) -> Void
    let openSetting: (SettingsMenuEntry) -> Void
    let askDelete: (HistoryRow) -> Void
    let askDeleteAll: () -> Void
    @ObservedObject var keyboard: BluetoothKeyboard
    let screenSwitch: ChatScreenAwakeController
    @AccessibilityFocusState private var focusesClose: Bool
    @State private var panelHeight: CGFloat = 0
    @State private var settingsHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Scales with Dynamic Type so one row still fits at xLarge to xxxLarge.
    @ScaledMetric(relativeTo: .body) private var pinnedDownloadsHeight: CGFloat = 120

    var body: some View {
        let canSwitch = chat.canSwitchConversation
        // At accessibility sizes the pinned parts would leave no room for the history, so everything scrolls.
        let pins = !typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            if pins {
                header
                switchBlockedNote(canSwitch: canSwitch)
                // Room for one row (the center runs one download); more scroll, so the history stays reachable.
                downloads(maxPinnedHeight: pinnedDownloadsHeight)
                Divider()
            }
            history(canSwitch: canSwitch, scrollsEverything: !pins)
            if pins {
                Divider()
                ScrollView {
                    settings(canSwitch: canSwitch)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { settingsHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                // Never more than half the panel, so the history stays reachable.
                .frame(height: min(settingsHeight, max(panelHeight * 0.5, 120)))
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { panelHeight = $0 }
        .onAppear { focusesClose = true }
        .tint(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close(nil) }
        .accessibilityIdentifier("terminal.drawer.panel")
    }

    private var header: some View {
        HStack {
            Text(verbatim: TerminalHistoryText.drawerTitle)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                close(nil)
            } label: {
                Label(TerminalHistoryText.closeDrawer, systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityFocused($focusesClose)
            .accessibilityIdentifier("terminal.drawer.close")
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private func downloads(maxPinnedHeight: CGFloat?) -> some View {
        DrawerDownloadsSection(isBlocked: chat.isRunningCapabilityTests, maxPinnedHeight: maxPinnedHeight) {
            close { openSetting(.downloads) }
        }
    }

    /// History rows cannot open while a reply runs; says why once, under the title.
    @ViewBuilder
    private func switchBlockedNote(canSwitch: Bool) -> some View {
        if !canSwitch {
            Text(verbatim: TerminalHistoryText.switchBlocked)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .accessibilityIdentifier("terminal.drawer.switchBlocked")
        }
    }

    @ViewBuilder
    private func history(canSwitch: Bool, scrollsEverything: Bool) -> some View {
        let listing = chat.drawerListing
        let sections = HistoryGrouping.sections(listing?.rows ?? [], now: .now, calendar: .current)
        List {
            if scrollsEverything {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    switchBlockedNote(canSwitch: canSwitch)
                    downloads(maxPinnedHeight: nil)
                }
                // Several buttons in one row: without this a tap would fire all of them.
                .buttonStyle(.borderless)
                .listRowInsets(EdgeInsets())
            }
            if sections.isEmpty {
                Text(verbatim: TerminalHistoryText.empty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("terminal.drawer.empty")
            }
            ForEach(sections, id: \.period) { section in
                Section {
                    ForEach(section.rows) { row in
                        historyEntry(row, canSwitch: canSwitch)
                    }
                } header: {
                    Text(verbatim: section.period.title)
                }
            }
            if let unreadable = listing?.unreadable, !unreadable.isEmpty {
                Text(verbatim: TerminalHistoryText.unreadableNote(unreadable.count))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("terminal.drawer.unreadable")
            }
            if scrollsEverything {
                settings(canSwitch: canSwitch)
                    .buttonStyle(.borderless)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("terminal.drawer.history")
    }

    private func historyEntry(_ row: HistoryRow, canSwitch: Bool) -> some View {
        let actions = ConversationDrawerRules.rowActions(rowID: row.id, currentID: chat.conversation.id,
                                                         canSwitch: canSwitch)
        return Button {
            guard actions.canOpen || actions.isCurrent else { return }
            chat.openConversation(row.id)
            close(nil)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title)
                    .font(actions.isCurrent ? .body.weight(.semibold) : .body)
                    .lineLimit(2)
                if let modelName = row.modelName {
                    Text(verbatim: modelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        // Not `.disabled`: that would also switch off the row's delete swipe.
        .foregroundStyle(actions.canOpen || actions.isCurrent ? Color.primary : Color.secondary)
        .listRowBackground(actions.isCurrent ? Color.primary.opacity(0.08) : Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            deleteButton(row, isEnabled: actions.canDelete)
        }
        .contextMenu {
            deleteButton(row, isEnabled: actions.canDelete)
        }
        .accessibilityValue(Text(verbatim: actions.isCurrent ? TerminalHistoryText.currentConversation : ""))
        .accessibilityHint(Text(verbatim: actions.accessibilityHint ?? ""))
        .accessibilityIdentifier("terminal.drawer.row")
    }

    private func deleteButton(_ row: HistoryRow, isEnabled: Bool) -> some View {
        Button(role: .destructive) {
            askDelete(row)
        } label: {
            Label(TerminalHistoryText.deleteOne, systemImage: TerminalHistoryText.deleteOneSymbol)
        }
        .disabled(!isEnabled)
    }

    private func settings(canSwitch: Bool) -> some View {
        let status = webServer.status
        let readiness = keyboard.readiness
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: SettingsMenuEntry.menuTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            ForEach(SettingsMenuEntry.MenuSection.allCases, id: \.self) { section in
                ForEach(section.entries, id: \.self) { entry in
                    settingRow(entry, status: status, readiness: readiness)
                }
                Divider()
            }
            Button(role: .destructive, action: askDeleteAll) {
                Label(TerminalHistoryText.deleteAll, systemImage: TerminalHistoryText.deleteOneSymbol)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(!ConversationDrawerRules.canDeleteAll(listing: chat.drawerListing,
                                                            isTemporary: chat.conversation.isTemporary,
                                                            canSwitch: canSwitch))
            .accessibilityIdentifier("terminal.drawer.deleteAll")
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func settingRow(_ entry: SettingsMenuEntry, status: WebServerStatus,
                            readiness: KeyboardReadiness) -> some View {
        if entry == .testMode {
            // A toggle, not a page: the drawer stays open.
            Toggle(isOn: Binding(get: { chat.isTestModeOn }, set: { _ in openSetting(entry) })) {
                Label(entry.title, systemImage: entry.symbol)
            }
            .tint(.green)
            .frame(minHeight: 44)
            .accessibilityIdentifier(entry.identifier)
        } else if entry == .keepScreenOn {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: Binding(get: { screenSwitch.isEnabled }, set: { screenSwitch.isEnabled = $0 })) {
                    Label(entry.title, systemImage: entry.symbol)
                }
                .tint(.green)
                .frame(minHeight: 44)
                .accessibilityHint(Text(verbatim: ChatScreenAwake.caption))
                .accessibilityIdentifier(entry.identifier)
                Text(verbatim: ChatScreenAwake.caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    // Already the toggle's hint; read once.
                    .accessibilityHidden(true)
            }
            .padding(.bottom, 8)
        } else {
            Button {
                close { openSetting(entry) }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Label(entry.title, systemImage: entry.symbol)
                        if entry == .keyboard, let dot = DrawerStatus.keyboardRowDot(readiness) {
                            StatusDotView(dot: dot)
                        }
                    }
                    if let caption = settingCaption(entry, status: status, readiness: readiness) {
                        Text(verbatim: caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            // The keyboard's state is the row's accessibility value; read once, not twice.
                            .accessibilityHidden(entry == .keyboard)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
            }
            // A delete or "Try it" mid-run would evict or swap the battery's weights.
            .disabled(entry == .downloads && chat.isRunningCapabilityTests)
            .accessibilityValue(Text(verbatim: entry == .keyboard
                ? DrawerStatus.keyboardRowAccessibilityValue(readiness) : ""))
            .accessibilityIdentifier(entry.identifier)
        }
    }

    private func settingCaption(_ entry: SettingsMenuEntry, status: WebServerStatus,
                                readiness: KeyboardReadiness) -> String? {
        switch entry {
        case .webServer: status.isActive || status.isProblem ? status.title : nil
        case .keyboard: DrawerStatus.keyboardRowCaption(readiness)
        default: nil
        }
    }
}

/// Shown above the transcript while a temporary conversation is open (G9).
struct TemporaryChatBanner: View {
    /// Height of the scrolling notice at accessibility sizes, about four lines there.
    private static let accessibilityMaxHeight: CGFloat = 160
    @State private var contentHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Full text size; at accessibility sizes the notice scrolls inside a bounded height so the transcript stays.
        ScrollView {
            Label {
                Text(verbatim: TerminalHistoryText.temporaryBanner)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: TerminalHistoryText.temporarySymbol)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
        .frame(height: typeSize.isAccessibilitySize ? min(contentHeight, Self.accessibilityMaxHeight) : contentHeight)
        .background(Color.purple.opacity(0.1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("terminal.temporaryBanner")
    }
}

/// Hides a temporary conversation whenever the scene is not active, so the app-switcher snapshot shows only the
/// cover (G2). Applied to the root and to the sheet, which the root overlay does not reach.
struct TemporaryPrivacyCover: ViewModifier {
    let isTemporary: Bool
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.overlay {
            if ConversationDrawerRules.showsPrivacyCover(isTemporary: isTemporary, isSceneActive: phase == .active) {
                ZStack {
                    // Opaque: `.background` resolves to the see-through material inside a sheet.
                    Color(uiColor: .systemBackground)
                    Label(TerminalHistoryText.privacyCoverMessage, systemImage: TerminalHistoryText.temporarySymbol)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
                .ignoresSafeArea()
                .accessibilityIdentifier("terminal.privacyCover")
            }
        }
    }
}
