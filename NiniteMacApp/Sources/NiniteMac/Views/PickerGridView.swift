import NiniteMacCore
import SwiftUI

struct PickerGridView: View {
    @Bindable var viewModel: NiniteMacViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 16, alignment: .top)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Top Header + Presets + Search
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pick Your Mac Apps")
                            .font(.title2.bold())
                        Text("Check what you want — NiniteMac installs & updates them silently directly from official vendor URLs.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Filter apps...", text: $viewModel.searchQuery)
                            .textFieldStyle(.plain)
                            .frame(width: 190)
                        if !viewModel.searchQuery.isEmpty {
                            Button {
                                viewModel.searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }

                // Quick Preset Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Quick Presets:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(viewModel.manifest.presets) { preset in
                            Button {
                                viewModel.applyPreset(preset)
                            } label: {
                                Label(preset.name, systemImage: preset.icon)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.quaternary.opacity(0.5), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if !viewModel.selectedAppIds.isEmpty {
                            Button("Clear All") {
                                viewModel.clearSelection()
                            }
                            .font(.caption)
                            .foregroundStyle(.red)
                            .buttonStyle(.plain)
                            .padding(.leading, 4)
                        }
                    }
                }
            }
            .padding(16)
            .background(.bar)

            Divider()

            // Ninite-style Multi-Column Category Grid
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(filteredCategories, id: \.category.id) { group in
                        CategoryCardView(
                            category: group.category,
                            apps: group.apps,
                            viewModel: viewModel
                        )
                    }

                    if !filteredCustomApps.isEmpty {
                        CategoryCardView(
                            category: AppCategory(
                                id: "community",
                                name: "Added from Cask Search",
                                icon: "shippingbox.fill",
                                accentHex: "#FF9F0A"
                            ),
                            apps: filteredCustomApps,
                            viewModel: viewModel
                        )
                    }
                }
                .padding(16)
            }

            Divider()

            // Sticky Action Bar
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(viewModel.selectedAppIds.count) app\(viewModel.selectedAppIds.count == 1 ? "" : "s") selected · Target: \(viewModel.installDestination.rawValue)")
                            .font(.headline)
                        let adminCount = viewModel.selectedApps.filter(\.requiresAdmin).count
                        Text(adminCount > 0
                             ? "Includes \(adminCount) .pkg installer\(adminCount == 1 ? "" : "s") (batched into 1 single admin prompt)"
                             : "Zero admin prompts · Silent background install")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        viewModel.copyDeepLinkToClipboard(autostart: true)
                    } label: {
                        Label("Copy Deep Link", systemImage: "link")
                    }
                    .disabled(viewModel.selectedAppIds.isEmpty)

                    Button {
                        viewModel.exportSelectedProfilePanel()
                    } label: {
                        Label("Export .ninitemac", systemImage: "square.and.arrow.up")
                    }
                    .disabled(viewModel.selectedAppIds.isEmpty)

                    Menu {
                        Button {
                            viewModel.startInstallBatch(mode: .forceReinstall)
                        } label: {
                            Label("Force Reinstall Selected", systemImage: "arrow.clockwise.circle")
                        }
                        Button {
                            viewModel.startInstallBatch(mode: .cleanReinstall)
                        } label: {
                            Label("Clean Leftovers & Reinstall Selected", systemImage: "sparkles.rectangle.stack")
                        }
                    } label: {
                        Label("Repair / Clean", systemImage: "wrench.and.screwdriver")
                    }
                    .disabled(viewModel.selectedAppIds.isEmpty || viewModel.isRunningBatch)

                    Button {
                        viewModel.startInstallBatch(mode: .smartSync)
                    } label: {
                        Label("Install / Update Selected", systemImage: "arrow.down.circle.fill")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(viewModel.selectedAppIds.isEmpty || viewModel.isRunningBatch)
                }

                HStack {
                    Image(systemName: "doc.plaintext")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text("Apps download directly from official vendor servers and remain subject to each vendor's own license terms (right-click any app to visit its official website).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private var filteredCategories: [(category: AppCategory, apps: [CatalogApp])] {
        let q = viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return viewModel.manifest.categories.compactMap { category in
            let apps = viewModel.manifest.apps.filter { app in
                guard app.category == category.id else { return false }
                if q.isEmpty { return true }
                return app.name.lowercased().contains(q)
                    || app.summary.lowercased().contains(q)
                    || app.caskToken.lowercased().contains(q)
            }
            return apps.isEmpty ? nil : (category, apps)
        }
    }

    private var filteredCustomApps: [CatalogApp] {
        let q = viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return viewModel.customAddedApps.filter { app in
            if q.isEmpty { return true }
            return app.name.lowercased().contains(q) || app.caskToken.lowercased().contains(q)
        }
    }
}

private struct CategoryCardView: View {
    let category: AppCategory
    let apps: [CatalogApp]
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: category.icon)
                    .foregroundStyle(Color(hex: category.accentHex))
                    .font(.headline)
                Text(category.name)
                    .font(.headline)
                Spacer()
                let selectedInCategory = apps.filter { viewModel.selectedAppIds.contains($0.id) }.count
                if selectedInCategory > 0 {
                    Text("\(selectedInCategory)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: category.accentHex).opacity(0.18), in: Capsule())
                        .foregroundStyle(Color(hex: category.accentHex))
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                ForEach(apps) { app in
                    AppCheckboxRow(app: app, viewModel: viewModel)
                }
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
    }
}

private struct AppCheckboxRow: View {
    let app: CatalogApp
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        let isSelected = viewModel.selectedAppIds.contains(app.id)
        let installStatus = viewModel.status(for: app)

        Button {
            viewModel.toggleSelection(for: app.id)
        } label: {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)

                if let installed = viewModel.installedByCatalogId[app.id] {
                    Image(nsImage: viewModel.appIcon(forPath: installed.path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Image(systemName: app.iconSymbol)
                        .font(.system(size: 13))
                        .frame(width: 20)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(app.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                        if app.requiresAdmin {
                            Text("PKG")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundStyle(.orange)
                        }
                    }
                    Text(app.summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                statusTag(for: installStatus)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let homepage = app.homepage, let url = URL(string: homepage) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Visit Official Vendor Website & License", systemImage: "safari")
                }
            }
            Button {
                viewModel.openLogInspector(for: app)
            } label: {
                Label("Read Log Files", systemImage: "doc.text.magnifyingglass")
            }
            Button {
                viewModel.quitAndCleanReinstall(app: app)
            } label: {
                Label("Clean & Reinstall \(app.name)", systemImage: "sparkles.rectangle.stack")
            }
        }
    }

    @ViewBuilder
    private func statusTag(for status: AppInstallStatus) -> some View {
        switch status {
        case .notInstalled:
            EmptyView()
        case .installed(let v):
            Text("v\(v)")
                .font(.caption2.monospaced())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.green.opacity(0.14), in: Capsule())
                .foregroundStyle(.green)
        case .upToDate(let v):
            Text("✓ \(v)")
                .font(.caption2.monospaced())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.green.opacity(0.14), in: Capsule())
                .foregroundStyle(.green)
        case .updateAvailable(_, let latest):
            Text("↑ \(latest)")
                .font(.caption2.monospaced().bold())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.orange.opacity(0.18), in: Capsule())
                .foregroundStyle(.orange)
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
