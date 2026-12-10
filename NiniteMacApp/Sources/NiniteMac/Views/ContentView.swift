import NiniteMacCore
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $viewModel.selectedSection) { section in
                HStack {
                    Label(section.rawValue, systemImage: section.icon)
                    Spacer()
                    badgeView(for: section)
                }
                .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 260)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Install Destination")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Destination", selection: $viewModel.installDestination) {
                            ForEach(InstallDestination.allCases) { dest in
                                Text(dest.rawValue).tag(dest)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)

                        if !viewModel.canWriteSystemApplications {
                            Text("Standard user detected — using ~/Applications (no admin required).")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }

                    Divider()

                    HStack(spacing: 6) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("Zero-Homebrew Engine")
                            .font(.caption.weight(.medium))
                    }
                    Text("Apple Silicon (arm64) Only · v\(AppUpdateChecker.currentAppVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(viewModel.manifest.apps.count) curated apps · Local catalog")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = viewModel.statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.blue)
                        Text(banner)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer()
                        if let release = viewModel.availableAppRelease, release.isUpdateAvailable {
                            Button("Download v\(release.latestVersion)") {
                                viewModel.openLatestAppReleasePage()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        Button {
                            viewModel.statusBanner = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.blue.opacity(0.08))
                    Divider()
                }

                Group {
                    switch viewModel.selectedSection {
                    case .picker:
                        PickerGridView(viewModel: viewModel)
                    case .exploreAll:
                        ExploreAllAppsView(viewModel: viewModel)
                    case .installed:
                        InstalledAppsView(viewModel: viewModel)
                    case .profiles:
                        ProfilesView(viewModel: viewModel)
                    case .tweaks:
                        SystemTweaksView(viewModel: viewModel)
                    case .activity:
                        ActivityQueueView(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        Task { await viewModel.checkForNiniteMacUpdate() }
                    } label: {
                        Label("NiniteMac Update", systemImage: "sparkles")
                    }
                    .help("Check GitHub Releases for a newer version of NiniteMac")
                    .disabled(viewModel.isCheckingAppUpdate)

                    Button {
                        Task { await viewModel.checkUpdatesForInstalledApps() }
                    } label: {
                        Label("Check App Updates", systemImage: "arrow.clockwise")
                    }
                    .disabled(viewModel.isCheckingUpdates)

                    Button {
                        viewModel.importProfilePanel()
                    } label: {
                        Label("Import Profile", systemImage: "square.and.arrow.down")
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.uninstallPlanTarget != nil },
            set: { if !$0 { viewModel.uninstallPlanTarget = nil } }
        )) {
            if let target = viewModel.uninstallPlanTarget {
                CleanUninstallSheet(
                    app: target.app,
                    plan: target.plan,
                    includeLeftovers: $viewModel.uninstallIncludeLeftovers,
                    onCancel: { viewModel.uninstallPlanTarget = nil },
                    onConfirm: { includeLeftovers in
                        viewModel.executeCleanUninstall(includeLeftovers: includeLeftovers)
                    }
                )
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.logViewerApp != nil },
            set: { if !$0 { viewModel.logViewerApp = nil } }
        )) {
            if let app = viewModel.logViewerApp {
                InstallLogViewerSheet(app: app, viewModel: viewModel)
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.pendingExternalInstallRequest != nil },
            set: { if !$0 { viewModel.dismissPendingExternalInstall() } }
        )) {
            if let request = viewModel.pendingExternalInstallRequest {
                ExternalInstallConfirmationSheet(
                    request: request,
                    curatedIds: Set(viewModel.manifest.apps.map(\.id)),
                    onCancel: { viewModel.dismissPendingExternalInstall() },
                    onSelectOnly: { viewModel.confirmPendingExternalInstall(startImmediately: false) },
                    onConfirmInstall: { viewModel.confirmPendingExternalInstall(startImmediately: true) }
                )
            }
        }
    }

    @ViewBuilder
    private func badgeView(for section: SidebarSection) -> some View {
        switch section {
        case .picker:
            if !viewModel.selectedAppIds.isEmpty {
                pillBadge("\(viewModel.selectedAppIds.count)", color: .accentColor)
            }
        case .installed:
            let updates = viewModel.outdatedInstalledCatalogApps.count
            if updates > 0 {
                pillBadge("\(updates)", color: .orange)
            } else if !viewModel.installedByCatalogId.isEmpty {
                pillBadge("\(viewModel.installedByCatalogId.count)", color: .secondary)
            }
        case .activity:
            if viewModel.isRunningBatch {
                ProgressView()
                    .controlSize(.small)
            } else if !viewModel.tasks.isEmpty {
                pillBadge("\(viewModel.tasks.count)", color: .secondary)
            }
        default:
            EmptyView()
        }
    }

    private func pillBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct CleanUninstallSheet: View {
    let app: InstalledAppInfo
    let plan: CleanUninstallPlan
    @Binding var includeLeftovers: Bool
    let onCancel: () -> Void
    let onConfirm: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.red)
                VStack(alignment: .leading) {
                    Text("Clean Uninstall \(app.name)")
                        .font(.title3.bold())
                    Text("Moves app bundle and selected ~/Library leftovers safely to Trash.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                Text("App Bundle:")
                    .font(.caption.bold())
                Text(plan.appPath.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Toggle("Also clean \(plan.leftoverPaths.count) leftover support/cache/preference items", isOn: $includeLeftovers)
                .toggleStyle(.checkbox)

            if !plan.leftoverPaths.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(plan.leftoverPaths, id: \.path) { url in
                            Text(url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }

            Text("Total recoverable space: \(ByteCountFormatter.string(fromByteCount: plan.totalBytes, countStyle: .file))")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                Button("Move to Trash", role: .destructive) {
                    onConfirm(includeLeftovers)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}

struct ExternalInstallConfirmationSheet: View {
    let request: DeepLinkRequest
    let curatedIds: Set<String>
    let onCancel: () -> Void
    let onSelectOnly: () -> Void
    let onConfirmInstall: () -> Void

    var body: some View {
        let uncuratedCount = request.appIds.filter { !curatedIds.contains($0) }.count

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Confirm External Install Request")
                        .font(.title3.bold())
                    Text("An external ninitemac:// link asked to install \(request.appIds.count) app\(request.appIds.count == 1 ? "" : "s"). Review carefully before continuing.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            if uncuratedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Includes \(uncuratedCount) non-curated community cask token\(uncuratedCount == 1 ? "" : "s"). Only approve links you trust.")
                        .font(.caption)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(request.appIds, id: \.self) { appId in
                        HStack {
                            Text(appId)
                                .font(.callout.monospaced())
                            Spacer()
                            if curatedIds.contains(appId) {
                                Text("Curated")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.green.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.green)
                            } else {
                                Text("COMMUNITY CASK")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.orange.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
            .padding(10)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                Spacer()
                Button("Select in Picker Only", action: onSelectOnly)
                Button("Confirm & Install", action: onConfirmInstall)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
