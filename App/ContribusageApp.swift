import SwiftUI

@main
struct ContribusageApp: App {
    @State private var appState = AppState.live()

    init() {
        // Hover details (heatmap days, reset times; SPEC §11.2) are tooltips; AppKit's default wait is about 1 s.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 200])  // ms
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView().environment(appState)
        } label: {
            MenuBarItem().environment(appState)
        }
        .menuBarExtraStyle(.window)
        // FR-12 `perProvider`: the second provider's own item, with the same popover.
        // ponytail: two items for the two registered providers; a third provider needs a third scene.
        // Read in `body`, so a change of the setting or of the providers re-inserts or removes the item.
        MenuBarExtra(isInserted: .constant(appState.menuBarLabels(at: .now).count > 1)) {
            PopoverView().environment(appState)
        } label: {
            MenuBarItem(slot: 1).environment(appState)
        }
        .menuBarExtraStyle(.window)
        Settings { SettingsView().environment(appState) }
    }
}
