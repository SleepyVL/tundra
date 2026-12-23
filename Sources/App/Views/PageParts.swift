import SwiftUI

struct PageForm<Content: View>: View
{
    @ViewBuilder let content: Content

    var body: some View
    {
        if #available(macOS 13.0, *)
        {
            Form { content }
                .formStyle(.grouped)
        }
        else
        {
            ScrollView
            {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct PageSection<Content: View>: View
{
    var title: String?
    var footer: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content)
    {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View
    {
        if #available(macOS 13.0, *)
        {
            section
        }
        else
        {
            VStack(alignment: .leading, spacing: 6)
            {
                if let title
                {
                    Text(title).font(.headline)
                }
                GroupBox
                {
                    VStack(alignment: .leading, spacing: 10) { content }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let footer
                {
                    Text(footer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private var section: some View
    {
        if let title, let footer
        {
            Section { content } header: { Text(title) } footer: { Text(footer) }
        }
        else if let title
        {
            Section(title) { content }
        }
        else
        {
            Section { content }
        }
    }
}

struct PageRow<Content: View>: View
{
    let name: String
    @ViewBuilder let content: Content

    init(_ name: String, @ViewBuilder content: () -> Content)
    {
        self.name = name
        self.content = content()
    }

    var body: some View
    {
        if #available(macOS 13.0, *)
        {
            LabeledContent(name) { content }
        }
        else
        {
            HStack
            {
                Text(name)
                Spacer(minLength: 12)
                content
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension PageRow where Content == Text
{
    init(_ name: String, value: String)
    {
        self.init(name) { Text(value) }
    }
}
