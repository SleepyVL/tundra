import SwiftUI

struct MainView: View
{
    @EnvironmentObject private var navigation: Navigation

    var body: some View
    {
        if #available(macOS 13.0, *)
        {
            NavigationSplitView
            {
                pages
                    .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
            }
            detail:
            {
                page
            }
        }
        else
        {
            NavigationView
            {
                pages
                    .listStyle(.sidebar)
                    .frame(minWidth: 150, idealWidth: 170)
                page
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var pages: some View
    {
        List(MainPage.allCases, selection: $navigation.page)
        { page in
            Label(page.name, systemImage: page.symbol).tag(page)
        }
    }

    private var page: some View
    {
        Group
        {
            switch navigation.page ?? .fans
            {
            case .fans:
                FansPage()
            case .sensors:
                SensorsPage()
            case .settings:
                SettingsPage()
            }
        }
        .navigationTitle((navigation.page ?? .fans).name)
    }
}
