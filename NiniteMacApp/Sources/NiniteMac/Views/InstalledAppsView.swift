import AppKit
import NiniteMacCore
import SwiftUI

struct InstalledAppsView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Installed & Updates")
                        .font(.title2.bold())
                    Text("Compare currently installed versions against latest releases, read vendor release notes, or cleanly repair/uninstall.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Toggle("Adopted Only", isOn: $viewModel.showOnlyAdoptedApps)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Menu {
                    Button {
                        viewModel.exportMacSnapshotPanel()
                    } label: {
                        Label("Export .ninitemac Snapshot...", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        viewModel.copyMacSnapshotDeepLink()
                    } label: {
                        Label("Copy 1-Click Clone Link", systemImage: "link")
                    }
                    Button {
                        viewModel.saveMacSnapshotAsProfile()
                    } label: {
                        Label("Save Snapshot to Machine Profiles", systemImage: "bookmark.fill")
                    }
                } label: {
                    Label("Snapshot My Mac", systemImage: "camera.aperture")
                }
                .help("Export all adopted apps on this Mac to clone your setup on another Mac")
                .disabled(viewModel.installedByCatalogId.isEmpty)

                Button {
                    Task { await viewModel.checkUpdatesForInstalledApps() }
                } label: {
                    Label("Check Updates", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isCheckingUpdates)

                Button {
                    viewModel.updateAllOutdated()
                } label: {
                    let count = viewModel.outdatedInstalledCatalogApps.count
                    Label(count > 0 ? "Update All (\(count))" : "Update All", systemImage: "arrow.up.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isRunningBatch || viewModel.installedByCatalogId.isEmpty)
            }
            .padding(16)
            .background(.bar)

            Divider()

            let list = viewModel.showOnlyAdoptedApps
                ? viewModel.installedApps.filter { $0.matchedCatalogId != nil }
                : viewModel.installedApps

            if list.isEmpty {
                ContentUnavailableView(
                    "No Matching Applications",
                    systemImage: "app.dashed",
                    description: Text("Apps discovered in /Applications and ~/Applications will appear here.")
                )
            } else {
                List(list) { app in
                    let catalogApp = app.matchedCatalogId.flatMap { cid in
                        viewModel.allKnownApps.first(where: { $0.id == cid })
                    }
                    let latestVersion = app.matchedCatalogId.flatMap { viewModel.latestVersionsByCatalogId[$0] }
                    let hasUpdate = latestVersion.map { VersionComparator.isNewer(latest: $0, than: app.version) } ?? false
                    let vendorURL = catalogApp.flatMap { viewModel.vendorWebsiteURL(for: $0) }

                    HStack(spacing: 12) {
                        Image(nsImage: viewModel.appIcon(forPath: app.path))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 32, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 7))

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(app.name)
                                    .font(.headline)
                                if app.isRunning {
                                    Text("Running")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(.blue.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.blue)
                                }
                                if catalogApp != nil {
                                    Text("Adopted")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(.green.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                            }

                            HStack(spacing: 8) {
                                Text(app.bundleId ?? app.path.path)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                if let url = vendorURL {
                                    Button {
                                        NSWorkspace.shared.open(url)
                                    } label: {
                                        Label("Vendor Site & Release Notes", systemImage: "arrow.up.right.square")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.link)
                                    .help("Open \(url.absoluteString) to read updates and release notes")
                                }
                            }
                        }

                        Spacer()

                        // Clear Current vs. New/Latest Version Display
                        VStack(alignment: .trailing, spacing: 3) {
                            HStack(spacing: 4) {
                                Text("Installed:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("v\(app.version)")
                                    .font(.callout.monospaced().weight(.medium))
                            }

                            if catalogApp != nil {
                                if let latest = latestVersion {
                                    if hasUpdate {
                                        HStack(spacing: 4) {
                                            Text("New:")
                                                .font(.caption.bold())
                                                .foregroundStyle(.orange)
                                            Text("v\(latest)")
                                                .font(.caption.monospaced().bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(.orange.opacity(0.16), in: Capsule())
                                                .foregroundStyle(.orange)
                                        }
                                    } else {
                                        HStack(spacing: 4) {
                                            Text("Latest:")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text("v\(latest) (Up to date)")
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.green)
                                        }
                                    }
                                } else if viewModel.isCheckingUpdates {
                                    HStack(spacing: 4) {
                                        ProgressView()
                                            .controlSize(.mini)
                                        Text("Checking latest...")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } else {
                                    Text("Latest: click Check Updates")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .padding(.trailing, 4)

                        if let catalogApp = catalogApp {
                            if hasUpdate {
                                Button("Update") {
                                    viewModel.startInstallBatch(apps: [catalogApp], mode: .smartSync)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            Button {
                                viewModel.openLogInspector(for: catalogApp)
                            } label: {
                                Label("Logs", systemImage: "doc.text.magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                viewModel.quitAndCleanReinstall(app: catalogApp)
                            } label: {
                                Label("Clean & Reinstall", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.isRunningBatch)
                        }

                        Button(role: .destructive) {
                            viewModel.prepareCleanUninstall(for: app)
                        } label: {
                            Label("Clean Uninstall", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
        .task {
            if viewModel.latestVersionsByCatalogId.isEmpty && !viewModel.installedByCatalogId.isEmpty {
                await viewModel.checkUpdatesForInstalledApps()
            }
        }
    }
}
