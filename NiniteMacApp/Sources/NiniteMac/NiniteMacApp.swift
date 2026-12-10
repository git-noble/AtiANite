import NiniteMacCore
import SwiftUI

@main
struct NiniteMacApp: App {
    private let viewModel = NiniteMacViewModel()

    var body: some Scene {
        WindowGroup("NiniteMac") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 980, minHeight: 660)
                .onOpenURL { url in
                    viewModel.handleIncomingURL(url)
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for NiniteMac Updates...") {
                    Task { await viewModel.checkForNiniteMacUpdate() }
                }
                .disabled(viewModel.isCheckingAppUpdate)
            }
            CommandGroup(replacing: .newItem) {
                Button("Import .ninitemac Profile...") {
                    viewModel.importProfilePanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Export Selected Profile...") {
                    viewModel.exportSelectedProfilePanel()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(viewModel.selectedAppIds.isEmpty)
            }
        }

        MenuBarExtra {
            MenuBarContentView(viewModel: viewModel)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "shippingbox.and.arrow.backward.fill")
                let outdated = viewModel.outdatedInstalledCatalogApps.count
                if outdated > 0 {
                    Text("\(outdated)")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarContentView: View {
    @Bindable var viewModel: NiniteMacViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("NiniteMac", systemImage: "shippingbox.fill")
                    .font(.headline)
                Spacer()
                Text(CaskResolver.currentArchitecture)
                    .font(.caption.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

            Divider()

            let adopted = viewModel.installedByCatalogId.count
            let outdated = viewModel.outdatedInstalledCatalogApps.count

            VStack(alignment: .leading, spacing: 4) {
                Text("\(adopted) adopted apps in /Applications")
                    .font(.subheadline)
                Text(outdated == 0 ? "All checked apps are up to date" : "\(outdated) update\(outdated == 1 ? "" : "s") available")
                    .font(.caption)
                    .foregroundStyle(outdated == 0 ? .secondary : Color.orange)
            }

            HStack {
                Button {
                    Task { await viewModel.checkUpdatesForInstalledApps() }
                } label: {
                    Label("Check Updates", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isCheckingUpdates)

                Spacer()

                if outdated > 0 {
                    Button("Update All") {
                        NSApp.activate(ignoringOtherApps: true)
                        viewModel.updateAllOutdated()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            Divider()

            HStack {
                Button("Open NiniteMac") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                Button("App Updates") {
                    NSApp.activate(ignoringOtherApps: true)
                    Task { await viewModel.checkForNiniteMacUpdate() }
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}
