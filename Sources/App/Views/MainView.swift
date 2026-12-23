import SwiftUI

struct MainView: View
{
    @Environment(Navigation.self) private var navigation

    var body: some View
    {
        @Bindable var navigation = navigation
        NavigationSplitView
        {
            List(MainPage.allCases, selection: $navigation.page)
            { page in
                Label(page.name, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
        }
        detail:
        {
            let page = navigation.page ?? .fans
            Group
            {
                switch page
                {
                case .fans:
                    FansPage()
                case .sensors:
                    SensorsPage()
                case .settings:
                    SettingsPage()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(page.name)
        }
    }
}
