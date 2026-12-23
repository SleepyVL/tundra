import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject
{
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: AppModel
    private let preferences: Preferences
    private let updater: Updater
    private var changes: AnyCancellable?

    init(model: AppModel, preferences: Preferences, updater: Updater, openWindow: @escaping (MainPage) -> Void)
    {
        self.model = model
        self.preferences = preferences
        self.updater = updater
        super.init()

        let popover = self.popover
        let panel = PanelView
        { page in
            popover.close()
            openWindow(page)
        }
        let content = NSHostingController(rootView: panel.environmentObject(model).environmentObject(preferences)
            .environmentObject(updater))
        if #available(macOS 13.0, *)
        {
            content.sizingOptions = .preferredContentSize
        }
        popover.contentViewController = content
        popover.behavior = .transient

        item.autosaveName = "TundraItem"
        if let button = item.button
        {
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(clicked)
        }
        follow()
    }

    var isPanelOpen: Bool
    {
        popover.isShown
    }

    @objc private func clicked()
    {
        if popover.isShown
        {
            popover.close()
        }
        else
        {
            openPanel()
        }
    }

    func openPanel()
    {
        guard let button = item.button else
        {
            return
        }
        NSApp.comeForward()
        fitPanel()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        Task { await model.refresh() }
    }

    private func follow()
    {
        draw()
        changes = model.objectWillChange.merge(with: preferences.objectWillChange, updater.objectWillChange).receive(on: DispatchQueue.main).sink
        { [weak self] in
            MainActor.assumeIsolated
            {
                self?.draw()
                self?.fitPanel()
            }
        }
    }

    private func fitPanel()
    {
        if #available(macOS 13.0, *)
        {
            return
        }
        if let size = popover.contentViewController?.view.fittingSize, size != popover.contentSize
        {
            popover.contentSize = size
        }
    }

    private func draw()
    {
        guard let button = item.button else
        {
            return
        }
        let text = preferences.menuBar.text(for: model.status, unit: preferences.unit)
        let summary = spokenSummary
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.title = text.isEmpty ? "" : " \(text)"
        button.toolTip = summary
        button.setAccessibilityLabel("Tundra")
        button.setAccessibilityValue(summary)
    }

    private var symbol: String
    {
        guard let status = model.status else
        {
            return Symbol.name(model.problem == nil ? "fan" : "fan.slash")
        }
        if status.fans.isEmpty
        {
            return Symbol.name("thermometer.medium")
        }
        return Symbol.name(status.settings.mode == .automatic ? "fan" : "fan.fill")
    }

    private var spokenSummary: String
    {
        guard let status = model.status else
        {
            return model.problem?.title ?? "Looking for the helper"
        }
        let core = preferences.unit.spoken(status.temperature(.hottestCore))
        if status.fans.isEmpty
        {
            return "Hottest core \(core)"
        }
        let speed = Format.speed(status.fans.compactMap(\.speed).max())
        return "\(status.settings.mode.name). Hottest core \(core), \(status.fans.count == 1 ? "fan" : "fans") \(speed)"
    }
}
