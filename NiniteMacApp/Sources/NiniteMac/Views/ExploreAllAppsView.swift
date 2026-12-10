import NiniteMacCore
import SwiftUI

struct ExploreAllAppsView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Search 7,000+ macOS Apps")
                            .font(.title2.bold())
                        Text("Powered by Homebrew's public Cask JSON directory — no Homebrew installation required.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await viewModel.loadFullCaskIndexIfNeeded(force: true) }
                    } label: {
                        Label("Refresh Index", systemImage: "arrow.clockwise")
                    }
                    .disabled(viewModel.isLoadingCaskIndex)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search any Mac app (e.g., wireshark, notion-calendar, steam, linear)...", text: $viewModel.caskSearchQuery)
                        .textFieldStyle(.plain)
                    if !viewModel.caskSearchQuery.isEmpty {
                        Button {
                            viewModel.caskSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(16)
            .background(.bar)

            Divider()

            if viewModel.isLoadingCaskIndex {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading full macOS Cask catalog...")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.caskIndexError {
                ContentUnavailableView {
                    Label("Could Not Load Directory", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") {
                        Task { await viewModel.loadFullCaskIndexIfNeeded(force: true) }
                    }
                }
            } else {
                List(viewModel.filteredCaskEntries) { entry in
                    let isSelected = viewModel.selectedAppIds.contains(entry.token)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.name)
                                    .font(.headline)
                                Text(entry.token)
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            if !entry.desc.isEmpty {
                                Text(entry.desc)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }

                        Spacer()

                        Text("v\(entry.version)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)

                        Button {
                            if isSelected {
                                viewModel.toggleSelection(for: entry.token)
                            } else {
                                viewModel.addCommunityCask(entry)
                            }
                        } label: {
                            Label(isSelected ? "Selected" : "Add to Batch", systemImage: isSelected ? "checkmark.circle.fill" : "plus.circle")
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected ? .green : .accentColor)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
        .task {
            await viewModel.loadFullCaskIndexIfNeeded()
        }
    }
}
