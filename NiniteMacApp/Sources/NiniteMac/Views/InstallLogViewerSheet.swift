import AppKit
import NiniteMacCore
import SwiftUI

struct InstallLogViewerSheet: View {
    let app: CatalogApp
    @Bindable var viewModel: NiniteMacViewModel

    private var activeSnapshot: AppLogSnapshot? {
        if let id = viewModel.selectedLogSnapshotId,
           let match = viewModel.logViewerSnapshots.first(where: { $0.id == id }) {
            return match
        }
        return viewModel.logViewerSnapshots.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Install & Vendor Logs — \(app.name)")
                        .font(.title3.bold())
                    Text("Reads NiniteMac install transcripts, vendor setup logs in ~/Library, and crash reports.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    viewModel.refreshLogInspector()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            if viewModel.logViewerSnapshots.isEmpty {
                ContentUnavailableView(
                    "No Log Files Found Yet",
                    systemImage: "doc.questionmark",
                    description: Text("No NiniteMac or vendor log files exist for \(app.name) yet. Run an install or launch the app once, then click Refresh.")
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                Picker("Log Source", selection: $viewModel.selectedLogSnapshotId) {
                    ForEach(viewModel.logViewerSnapshots) { snap in
                        Text(snap.title).tag(Optional(snap.id))
                    }
                }
                .pickerStyle(.menu)

                if let snap = activeSnapshot {
                    HStack {
                        Text(snap.path.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([snap.path])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Copy Output") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(snap.content, forType: .string)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ScrollView {
                        Text(snap.content)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(minHeight: 300, maxHeight: 420)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                Button {
                    viewModel.logViewerApp = nil
                    viewModel.quitAndCleanReinstall(app: app)
                } label: {
                    Label("Clean & Reinstall \(app.name)", systemImage: "sparkles.rectangle.stack")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isRunningBatch)

                Spacer()

                Button("Close") {
                    viewModel.logViewerApp = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}
