import AppKit
import LogoLightCore

/// A compact, centered About panel, separate from update and hardware controls.
@MainActor
final class StudioAboutPanel: NSObject {
    let window: NSWindow
    let iconView = NSImageView()
    let nameLabel = NSTextField(labelWithString: "GlowLogoStudio")
    let versionLabel: NSTextField
    let descriptionLabel = NSTextField(labelWithString: StudioL10n.t("适用于 MacBook Pro 的 Logo 灯光控制工具", "Logo lighting utility for MacBook Pro"))
    let creditsLabel = NSTextField(labelWithString: StudioL10n.t("基于 Ark0N / LogoLight · MIT License", "Based on Ark0N / LogoLight · MIT License"))
    let disclaimerLabel = NSTextField(labelWithString: StudioL10n.t("与 Apple Inc. 无关联", "Not affiliated with Apple Inc."))
    let repositoryLabel: NSTextField
    private let projectURL: URL?
    private let licenseURL: URL?
    private let closeButton = NSButton(title: StudioL10n.t("关闭", "Close"), target: nil, action: nil)
    private let licenseButton = NSButton(title: StudioL10n.t("许可协议", "License"), target: nil, action: nil)

    init(version: String, source: StudioUpdateSource?, icon: NSImage?, licenseURL: URL?) {
        versionLabel = NSTextField(labelWithString: StudioL10n.t("版本 \(version)", "Version \(version)"))
        repositoryLabel = NSTextField(labelWithString: source.map { "GitHub: \($0.repository)" }
            ?? StudioL10n.t("GitHub 开源仓库：待公开", "GitHub repository: not published"))
        projectURL = source?.projectURL
        self.licenseURL = licenseURL
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 386, height: 350),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = StudioL10n.t("关于", "About")
        window.isReleasedWhenClosed = false
        // A menu-bar utility is an accessory app; activation is cooperative.
        // NSPanel defaults to hiding upon deactivation, so the About view may
        // vanish immediately as menu tracking hands focus back to another app.
        window.hidesOnDeactivate = false
        window.level = .normal
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        iconView.image = icon ?? NSImage(systemSymbolName: "lightbulb.fill", accessibilityDescription: nil)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.widthAnchor.constraint(equalToConstant: 112).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 112).isActive = true
        iconView.setAccessibilityLabel(StudioL10n.t("GlowLogoStudio 应用图标", "GlowLogoStudio app icon"))

        nameLabel.font = .systemFont(ofSize: 25, weight: .semibold)
        versionLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        versionLabel.textColor = .secondaryLabelColor
        descriptionLabel.font = .systemFont(ofSize: 13, weight: .medium)
        for field in [nameLabel, versionLabel, descriptionLabel, creditsLabel, disclaimerLabel, repositoryLabel] {
            field.alignment = .center
            field.lineBreakMode = .byTruncatingTail
        }
        for field in [creditsLabel, disclaimerLabel, repositoryLabel] {
            field.font = .systemFont(ofSize: 11)
            field.textColor = .secondaryLabelColor
        }
        repositoryLabel.toolTip = repositoryLabel.stringValue

        let heading = NSStackView(views: [nameLabel, versionLabel, descriptionLabel])
        heading.orientation = .vertical
        heading.alignment = .centerX
        heading.spacing = 7

        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 306).isActive = true
        let footer = NSStackView(views: [creditsLabel, repositoryLabel, disclaimerLabel])
        footer.orientation = .vertical
        footer.alignment = .centerX
        footer.spacing = 5
        for field in [creditsLabel, repositoryLabel, disclaimerLabel] {
            field.widthAnchor.constraint(lessThanOrEqualToConstant: 342).isActive = true
        }

        licenseButton.target = self; licenseButton.action = #selector(openLicense)
        licenseButton.bezelStyle = .rounded
        licenseButton.isEnabled = licenseURL != nil
        closeButton.target = self; closeButton.action = #selector(closePressed)
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\r"
        var actions: [NSView] = [licenseButton]
        if projectURL != nil {
            let projectButton = NSButton(title: StudioL10n.t("GitHub 项目", "GitHub project"), target: self, action: #selector(openProject))
            projectButton.bezelStyle = .rounded
            actions.append(projectButton)
        }
        actions.append(closeButton)
        let buttons = NSStackView(views: actions)
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.alignment = .centerY

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 386, height: 350))
        let stack = NSStackView(views: [iconView, heading, separator, footer, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 17
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.widthAnchor.constraint(equalToConstant: 350),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16)
        ])
        window.contentView = content
        window.setContentSize(NSSize(width: 386, height: max(336, stack.fittingSize.height + 32)))
    }

    func show(requestActivation: () -> Void = { NSApp.activate() }) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if !window.isVisible || !window.isOnActiveSpace {
            // The menu may be on an external display. Center on that screen, not
            // an old desktop or disconnected monitor.
            if let display = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
                let area = display.visibleFrame
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2,
                                              y: area.midY - window.frame.height / 2))
            } else {
                window.center()
            }
        }
        // Explicit user selection: order the window forward even if the
        // frontmost application does not yield activation to this accessory.
        window.makeKeyAndOrderFront(nil)
        if !NSApp.isActive { window.orderFrontRegardless() }
        requestActivation()
    }

    func close() { window.orderOut(nil) }
    @objc private func closePressed() { close() }
    @objc private func openLicense() { if let licenseURL { NSWorkspace.shared.open(licenseURL) } }
    @objc private func openProject() { if let projectURL { NSWorkspace.shared.open(projectURL) } }

    #if DEBUG
    func verifyLayout(expectedVersion: String) {
        precondition(nameLabel.stringValue == "GlowLogoStudio")
        precondition(versionLabel.stringValue == StudioL10n.t("版本 \(expectedVersion)", "Version \(expectedVersion)"))
        precondition(descriptionLabel.stringValue == StudioL10n.t("适用于 MacBook Pro 的 Logo 灯光控制工具", "Logo lighting utility for MacBook Pro"))
        precondition(creditsLabel.stringValue.contains("MIT") && disclaimerLabel.stringValue.contains("Apple Inc."))
        precondition(iconView.image != nil)
        window.contentView?.layoutSubtreeIfNeeded()
        if let content = window.contentView {
            for view in [iconView, nameLabel, versionLabel, descriptionLabel, creditsLabel, repositoryLabel, disclaimerLabel, closeButton] as [NSView] {
                let rect = view.convert(view.bounds, to: content)
                precondition(rect.minX >= 0 && rect.maxX <= content.bounds.width + 1 &&
                             rect.minY >= -1 && rect.maxY <= content.bounds.height + 1, "About layout overflow")
            }
        }
    }
    /// Simulate an accessory app being denied activation without taking focus
    /// from whatever application the user is working in.
    func verifyPresentation() {
        precondition(!window.hidesOnDeactivate && !window.isReleasedWhenClosed)
        precondition(window.canBecomeKey && window.collectionBehavior.contains(.moveToActiveSpace))
        let identity = ObjectIdentifier(window)
        for attempt in 0..<6 {
            show(requestActivation: {})
            precondition(window.isVisible, "About must appear even without activation")
            show(requestActivation: {})
            precondition(window.isVisible && ObjectIdentifier(window) == identity, "Repeated About must reuse its window")
            if attempt.isMultiple(of: 2) {
                window.performClose(nil)
            } else {
                closeButton.performClick(nil)
            }
            precondition(!window.isVisible, "Both close paths must hide About")
        }
        print("About presentation: standard window, no deactivate hiding, current desktop, six open/reopen/close cycles OK without activation")
    }
    func render(to output: URL) {
        window.appearance = NSAppearance(named: .darkAqua)
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        guard let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: output)
    }
    #endif
}
