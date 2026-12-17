import SwiftUI

/// PLACEHOLDER SHELL — navigation is NOT frozen.
///
/// Fred has not approved navigation options A/B/C yet
/// (docs/phase1/02-navigation-options.md). This shell exists only so the
/// foundation compiles, launches, and can be smoke-tested. The tab set is
/// configuration, not a decision: changing the ruling changes `tabs`, not
/// the app structure.
struct ShellTab: Identifiable {
    let id: String
    let title: String
    let systemImage: String
}

struct ShellConfiguration {
    var tabs: [ShellTab] = [
        ShellTab(id: "placeholder-home", title: "Home", systemImage: "house"),
        ShellTab(id: "placeholder-library", title: "Library", systemImage: "books.vertical"),
        ShellTab(id: "placeholder-more", title: "More", systemImage: "ellipsis.circle"),
    ]
}

struct PlaceholderShellView: View {
    var configuration = ShellConfiguration()

    var body: some View {
        TabView {
            ForEach(configuration.tabs) { tab in
                NavigationStack {
                    PlaceholderDestinationView(title: tab.title)
                }
                .tabItem {
                    Label(tab.title, systemImage: tab.systemImage)
                }
            }
        }
        .tint(DesignTokens.ColorToken.coralInk.color)
    }
}

private struct PlaceholderDestinationView: View {
    let title: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Knowly")
                    .font(.largeTitle.bold())
                    .foregroundColor(DesignTokens.ColorToken.ink.color)
                Text("Phase 1 foundation placeholder. Navigation is not frozen; "
                     + "this screen proves the shell, tokens, and build only.")
                    .foregroundColor(DesignTokens.ColorToken.ink.color)
                Text("CI/simulator success does not establish physical-device "
                     + "iOS 16 operation. Device validation remains outstanding.")
                    .font(.footnote)
                    .foregroundColor(DesignTokens.ColorToken.mutedInk.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(DesignTokens.ColorToken.paper.color.ignoresSafeArea())
        .navigationTitle(title)
    }
}
