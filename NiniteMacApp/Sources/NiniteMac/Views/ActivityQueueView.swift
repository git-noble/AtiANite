import AppKit
import NiniteMacCore
import SwiftUI

struct ActivityQueueView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Unattended Install Queue")
                        .font(.title2.bold())
                    Text("Shows real bundle verification, stub-launcher alerts, install/vendor log files, and one-click Clean & Reinstall recovery.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isRunningBatch {
                    Button(role: .destructive) {
                        viewModel.cancelBatch()
                    } label: {
                        Label("Cancel Batch", systemImage: "stop.circle.fill")
                    }
                }
            }
            .padding(16)
            .background(.bar)

            Divider()

            if viewModel.tasks.isEmpty {
                ContentUnavailableView(
                    "No Active Batch",
                    systemImage: "bolt.horizontal.circle",
                    description: Text("Select apps in the App Picker and click \"Install / Update Selected\" to start an unattended run.")
                )
            } else {
                List(viewModel.tasks) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 10) {
                            phaseIcon(for: item.phase)
                                .font(.title3)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.app.name)
                                        .font(.headline)
                                    if case .completed(_, _, let verification) = item.phase,
                                       verification.isStubBootstrapper {
                                        Text("FIRST-RUN SETUP NEEDED")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.orange.opacity(0.18), in: Capsule())
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Text(item.phase.shortLabel)
                                    .font(.callout)
                                    .foregroundStyle(phaseColor(for: item.phase))
                            }

                            Spacer()

                            if case .downloading(let progress, let received, let total) = item.phase {
                                VStack(alignment: .trailing, spacing: 3) {
                                    ProgressView(value: progress)
                                        .frame(width: 150)
                                    Text(formatTransfer(received: received, total: total))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            } else if !item.phase.isTerminal && item.phase != .queued {
                                ProgressView()
                                    .controlSize(.small)
                            }

                            if !item.logs.isEmpty {
                                Button {
                                    if viewModel.expandedLogTaskIds.contains(item.id) {
                                        viewModel.expandedLogTaskIds.remove(item.id)
                                    } else {
                                        viewModel.expandedLogTaskIds.insert(item.id)
                                    }
                                } label: {
                                    Label("Transcript", systemImage: viewModel.expandedLogTaskIds.contains(item.id) ? "chevron.up" : "chevron.down")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        // Stub-launcher warning note (e.g. Discord online setup)
                        if case .completed(_, _, let verification) = item.phase,
                           verification.isStubBootstrapper,
                           let reason = verification.stubReason {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(.orange)
                                Text(reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        }

                        // Recovery & Log Actions (always available once task finishes, skips, waits, or fails)
                        if item.phase.isTerminal {
                            HStack(spacing: 8) {
                                if case .waitingAppQuit = item.phase {
                                    Button {
                                        viewModel.quitAndCleanReinstall(app: item.app)
                                    } label: {
                                        Label("Quit & Clean Reinstall", systemImage: "arrow.triangle.2.circlepath")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(viewModel.isRunningBatch)
                                }

                                if case .completed = item.phase {
                                    Button {
                                        viewModel.openInstalledApp(for: item.app)
                                    } label: {
                                        Label("Open App", systemImage: "arrow.up.forward.app")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                Button {
                                    viewModel.openLogInspector(for: item.app)
                                } label: {
                                    Label("Read Log Files", systemImage: "doc.text.magnifyingglass")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    viewModel.quitAndCleanReinstall(app: item.app)
                                } label: {
                                    Label("Clean & Reinstall", systemImage: "sparkles.rectangle.stack")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningBatch)

                                Button(role: .destructive) {
                                    viewModel.prepareCleanUninstall(forCatalogApp: item.app)
                                } label: {
                                    Label("Clean Up / Remove", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningBatch)

                                Spacer()
                            }
                            .padding(.leading, 34)
                        }

                        if viewModel.expandedLogTaskIds.contains(item.id) {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(item.logs, id: \.self) { line in
                                    Text(line)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.inset)
            }
        }
    }

    @ViewBuilder
    private func phaseIcon(for phase: InstallPhase) -> some View {
        switch phase {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .completed(_, _, let verification):
            if verification.isStubBootstrapper {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .skippedUpToDate:
            Image(systemName: "checkmark.circle").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .waitingAppQuit, .queuedForAdminBatch, .cleaningPrevious:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        default:
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
        }
    }

    private func phaseColor(for phase: InstallPhase) -> Color {
        switch phase {
        case .completed(_, _, let verification):
            return verification.isStubBootstrapper ? .orange : .green
        case .skippedUpToDate:
            return .green
        case .failed:
            return .red
        case .waitingAppQuit, .queuedForAdminBatch, .cleaningPrevious:
            return .orange
        default:
            return .secondary
        }
    }

    private func formatTransfer(received: Int64, total: Int64) -> String {
        let r = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
        if total > 0 {
            let t = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            return "\(r) / \(t)"
        }
        return r
    }
}
