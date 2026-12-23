import AppKit
import SwiftUI

struct BrowserSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var testURL = "https://github.com"
    @State private var dropTargetID: String?

    private var matchedTarget: BrowserTarget? {
        guard let url = URL(string: testURL) else { return nil }
        return Core.routeBrowser(
            url: url.absoluteString,
            rules: app.config.browser.rules,
            defaultBrowser: app.config.browser.defaultBrowser
        )
    }

    private func browserName(for target: BrowserTarget) -> String {
        guard let bundleID = target.bundleId else { return target.browser }
        return app.browser.browsers.first { $0.bundleID == bundleID }?.name
            ?? target.browser
    }

    private func icon(for browser: InstalledBrowser) -> NSImage? {
        guard let url = app.browser.appURL(for: browser.bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Enable browser routing", isOn: $app.config.browser.enabled)
                Picker(
                    "Default browser",
                    selection: Binding(
                        get: { app.config.browser.defaultBrowser ?? "" },
                        set: { app.config.browser.defaultBrowser = $0.isEmpty ? nil : $0 }
                    )
                ) {
                    Text("System default").tag("")
                    ForEach(app.browser.visibleBrowsers) { browser in
                        Text(browser.name).tag(browser.bundleID)
                    }
                    // Keep a hidden or vanished choice visible instead of
                    // showing an empty picker.
                    if let current = app.config.browser.defaultBrowser,
                       !app.browser.visibleBrowsers.contains(
                           where: { $0.bundleID == current }
                       ) {
                        Text(current).tag(current)
                    }
                }
                Button("Make Default Browser") {
                    app.browser.setAsDefaultBrowser()
                }
                if let error = app.browser.defaultBrowserError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Used when no rule matches. Making it the default lets macOS send links to this app, which routes them.")
            }

            Section {
                ForEach(app.browser.visibleBrowsers) { browser in
                    browserRow(browser)
                        // Grow the row to cover the Form cell, then give the
                        // extra height back so the row keeps its 36 pt shape.
                        // The drop area, highlight and menu all use the full
                        // cell, not just the 16 pt content line.
                        .padding(.vertical, Metrics.formRowVerticalPadding)
                        .background { dropHighlight(browser) }
                        .dropDestination(for: String.self) { items, _ in
                            guard let bundleID = items.first,
                                  let source = app.browser.browsers.first(
                                      where: { $0.bundleID == bundleID }
                                  ) else { return false }
                            withAnimation(
                                .easeOut(duration: Metrics.rowReorderSeconds)
                            ) {
                                app.browser.move(source, to: browser)
                            }
                            dropTargetID = nil
                            return true
                        } isTargeted: { targeted in
                            if targeted {
                                dropTargetID = browser.bundleID
                            } else if dropTargetID == browser.bundleID {
                                dropTargetID = nil
                            }
                        }
                        .contextMenu {
                            Button("Move Up") { move(browser, by: -1) }
                                .disabled(!canMove(browser, by: -1))
                            Button("Move Down") { move(browser, by: 1) }
                                .disabled(!canMove(browser, by: 1))
                        }
                        .accessibilityAction(named: "Move Up") { move(browser, by: -1) }
                        .accessibilityAction(named: "Move Down") { move(browser, by: 1) }
                        .padding(.vertical, -Metrics.formRowVerticalPadding)
                }

                HStack {
                    Button("Reload browsers") {
                        app.browser.refresh()
                    }
                    Button("Sort Alphabetically") {
                        withAnimation(.easeOut(duration: Metrics.rowReorderSeconds)) {
                            app.browser.sortAlphabetically()
                        }
                    }
                }
            } header: {
                Text("Detected browsers")
            } footer: {
                Text("Drag to reorder. The order and visibility apply to the menus and the picker. Hidden browsers stay available to existing rules.")
            }

            if !app.browser.hiddenBrowserIDs.isEmpty {
                Section {
                    ForEach(
                        app.browser.browsers.filter {
                            app.browser.hiddenBrowserIDs.contains($0.bundleID)
                        }
                    ) { browser in
                        browserRow(browser, reorderable: false)
                    }
                } header: {
                    Text("Hidden")
                } footer: {
                    Text("Hidden browsers are not offered in menus or the picker. Existing rules still work.")
                }
            }

            Section {
                ForEach($app.config.browser.rules) { $rule in
                    VStack(alignment: .leading, spacing: Metrics.spacingS) {
                        HStack {
                            TextField("github.com", text: $rule.pattern)
                            TextField("Bundle id or app path", text: $rule.browser)
                            Menu {
                                ForEach(app.browser.browsers) { browser in
                                    Button(browser.name) {
                                        $rule.wrappedValue.browser = browser.bundleID
                                    }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .accessibilityLabel("Choose browser")
                            Button(role: .destructive) {
                                app.config.browser.rules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove rule")
                        }

                        if app.browser.profiles(for: rule.browser).isEmpty {
                            TextField(
                                "Profile (optional, e.g. Default or Profile 1)",
                                text: Binding(
                                    get: { $rule.wrappedValue.profile ?? "" },
                                    set: { $rule.wrappedValue.profile = $0.isEmpty ? nil : $0 }
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else {
                            Picker(
                                "Profile",
                                selection: Binding(
                                    get: { $rule.wrappedValue.profile ?? "" },
                                    set: { $rule.wrappedValue.profile = $0.isEmpty ? nil : $0 }
                                )
                            ) {
                                Text("No profile").tag("")
                                ForEach(app.browser.profiles(for: rule.browser)) { profile in
                                    Text("\(profile.name) (\(profile.directory))")
                                        .tag(profile.directory)
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.vertical, Metrics.spacingXS)
                }

                if app.config.browser.rules.isEmpty {
                    Text("No rules yet. Add one to send a site to a specific browser.")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("Add rule") {
                        app.config.browser.rules.append(
                            BrowserRuleSettings(
                                pattern: "",
                                browser: app.browser.browsers.first?.bundleID ?? ""
                            )
                        )
                    }
                }
            } header: {
                Text("Rules")
            } footer: {
                Text("First match wins. Patterns match the full URL or its host, with * and ? wildcards. Profiles are passed as --profile-directory to Chromium browsers.")
            }

            Section("Test a URL") {
                HStack {
                    TextField("URL", text: $testURL)
                        .labelsHidden()
                    Button("Choose…") {
                        guard let url = URL(string: testURL) else { return }
                        BrowserPickerWindowController.shared.show(
                            url: url,
                            browsers: app.browser.visibleBrowsers
                        ) { browser, remember in
                            if remember, let host = url.host {
                                app.rememberBrowser(browser, for: host)
                            }
                            app.browser.open(url: url, in: browser)
                        }
                    }
                    .disabled(app.browser.visibleBrowsers.isEmpty)
                    Button("Open") {
                        if let url = URL(string: testURL) {
                            app.browser.open(url: url, settings: app.config.browser)
                        }
                    }
                }
                if let target = matchedTarget {
                    Label(
                        "Opens in \(browserName(for: target))",
                        systemImage: "arrow.up.forward.app"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Label(
                        "Opens in the system default browser",
                        systemImage: "safari"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Full-row drop target, drawn like a selected list row: rounded corners,
    /// accent tint and a hairline accent border.
    private func dropHighlight(_ browser: InstalledBrowser) -> some View {
        let targeted = dropTargetID == browser.bundleID
        return RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
            .fill(Color.accentColor.opacity(Metrics.dropTargetFillOpacity))
            .overlay {
                RoundedRectangle(
                    cornerRadius: Metrics.rowCorner,
                    style: .continuous
                )
                .strokeBorder(
                    Color.accentColor.opacity(Metrics.dropTargetStrokeOpacity),
                    lineWidth: Metrics.dropTargetStrokeWidth
                )
            }
            .opacity(targeted ? 1 : 0)
            .animation(
                .easeOut(duration: Metrics.dropTargetFadeSeconds),
                value: targeted
            )
            .allowsHitTesting(false)
    }

    /// Move a visible browser one place, for the menu and accessibility
    /// actions that stand in for dragging.
    private func canMove(_ browser: InstalledBrowser, by offset: Int) -> Bool {
        let list = app.browser.visibleBrowsers
        guard let index = list.firstIndex(of: browser) else { return false }
        return list.indices.contains(index + offset)
    }

    private func move(_ browser: InstalledBrowser, by offset: Int) {
        let list = app.browser.visibleBrowsers
        guard let index = list.firstIndex(of: browser),
              list.indices.contains(index + offset) else { return }
        withAnimation(.easeOut(duration: Metrics.rowReorderSeconds)) {
            // Visible browsers are the prefix of the stored order, so the
            // list index is also the index in `browsers`.
            app.browser.move(
                fromOffsets: IndexSet(integer: index),
                toOffset: offset > 0 ? index + 2 : index - 1
            )
        }
    }

    private func browserRow(
        _ browser: InstalledBrowser,
        reorderable: Bool = true
    ) -> some View {
        HStack(spacing: Metrics.spacingS) {
            leadingContent(browser, reorderable: reorderable)

            Spacer()

            Button {
                withAnimation(.snappy) {
                    app.browser.setHidden(
                        browser,
                        hidden: !app.browser.hiddenBrowserIDs.contains(browser.bundleID)
                    )
                }
            } label: {
                Image(
                    systemName: app.browser.hiddenBrowserIDs.contains(browser.bundleID)
                        ? "eye.slash"
                        : "eye"
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show or hide \(browser.name)")
        }
        // Inset the content from the row edge so the drop highlight keeps
        // the same breathing room as a selected row in a native list.
        .padding(.horizontal, Metrics.spacingS)
    }

    /// Handle, icon and name. Dragging starts here, not on the whole row:
    /// the drag image is anchored to the centre of the source view.
    @ViewBuilder
    private func leadingContent(
        _ browser: InstalledBrowser,
        reorderable: Bool
    ) -> some View {
        if reorderable {
            leadingBase(browser, showsHandle: true)
                .contentShape(Rectangle())
                .draggable(browser.bundleID) {
                    dragPreview(browser)
                }
        } else {
            leadingBase(browser, showsHandle: false)
        }
    }

    /// Lifted row shown under the cursor while dragging.
    private func dragPreview(_ browser: InstalledBrowser) -> some View {
        HStack(spacing: Metrics.spacingS) {
            if let icon = icon(for: browser) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
            }
            Text(browser.name)
        }
        .padding(.horizontal, Metrics.spacingM)
        .padding(.vertical, Metrics.spacingS)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
        )
        .fixedSize()
    }

    private func leadingBase(
        _ browser: InstalledBrowser,
        showsHandle: Bool
    ) -> some View {
        HStack(spacing: Metrics.spacingS) {
            if showsHandle {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
                    .help("Drag to reorder")
                    .accessibilityHidden(true)
            } else {
                // Same width so hidden rows keep the icon aligned.
                Color.clear
                    .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
            }

            if let icon = icon(for: browser) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
            }

            Text(browser.name)
        }
    }
}

