import AppKit
import SwiftUI

@MainActor
final class UpdateDialog: NSObject, NSWindowDelegate
{
    private let updater: Updater
    private var panel: NSPanel?

    init(updater: Updater)
    {
        self.updater = updater
        super.init()
    }

    func show(_ release: Release, takingKeyboard: Bool)
    {
        let isNew = panel?.isVisible != true
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let content = NSHostingView(rootView: UpdateQuestion(release: release, current: updater.rules.current)
        { [weak self] choice in
            self?.choose(choice, release)
        })
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        if isNew
        {
            panel.center()
        }
        if takingKeyboard
        {
            panel.makeKeyAndOrderFront(nil)
            NSApp.comeForward()
        }
        else
        {
            panel.orderFrontRegardless()
        }
    }

    func windowWillClose(_ notification: Notification)
    {
        updater.keepOffering()
    }

    private func choose(_ choice: UpdateQuestion.Choice, _ release: Release)
    {
        if choice == .seeWhatIsNew
        {
            NSWorkspace.shared.open(release.page)
            return
        }
        panel?.close()
        if choice == .download
        {
            NSWorkspace.shared.open(release.download)
        }
        else if choice == .skip
        {
            updater.skip(release)
        }
    }

    private func makePanel() -> NSPanel
    {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "New version of Tundra"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = .moveToActiveSpace
        panel.delegate = self
        return panel
    }
}

struct UpdateQuestion: View
{
    enum Choice
    {
        case download
        case notNow
        case skip
        case seeWhatIsNew
    }

    let release: Release
    let current: ReleaseVersion
    let choose: (Choice) -> Void

    var body: some View
    {
        VStack(alignment: .leading, spacing: 20)
        {
            HStack(alignment: .top, spacing: 16)
            {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6)
                {
                    Text("\(UpdateWords.title(release.version)).")
                        .font(.headline)
                    Text("\(UpdateWords.have(current)) \(UpdateWords.question)")
                    Text(UpdateWords.whatHappens)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("See what is new") { choose(.seeWhatIsNew) }
                        .buttonStyle(.link)
                        .font(.callout)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack
            {
                Button("Skip This Version") { choose(.skip) }
                Spacer(minLength: 40)
                Button("Not Now") { choose(.notNow) }
                    .keyboardShortcut(.cancelAction)
                Button("Download") { choose(.download) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
