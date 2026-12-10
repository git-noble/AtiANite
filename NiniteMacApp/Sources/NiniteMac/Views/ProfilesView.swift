import NiniteMacCore
import SwiftUI

struct ProfilesView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Machine Profiles & Presets")
                            .font(.title2.bold())
                        Text("Save reusable .ninitemac setups or share ninitemac:// deep links to configure a new Mac in one click.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.exportMacSnapshotPanel()
                    } label: {
                        Label("Snapshot My Mac", systemImage: "camera.aperture")
                    }
                    .disabled(viewModel.installedByCatalogId.isEmpty)

                    Button {
                        viewModel.importProfilePanel()
                    } label: {
                        Label("Import .ninitemac", systemImage: "square.and.arrow.down")
                    }
                }

                // Save Current Selection Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Save Current Selection (\(viewModel.selectedAppIds.count) apps)")
                        .font(.headline)
                    HStack(spacing: 10) {
                        TextField("Profile name (e.g., Work MacBook)", text: $viewModel.draftProfileName)
                            .textFieldStyle(.roundedBorder)
                        TextField("Short note (optional)", text: $viewModel.draftProfileDescription)
                            .textFieldStyle(.roundedBorder)
                        Button("Save Profile") {
                            viewModel.saveCurrentSelectionAsProfile(
                                name: viewModel.draftProfileName,
                                description: viewModel.draftProfileDescription
                            )
                            viewModel.draftProfileName = ""
                            viewModel.draftProfileDescription = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.draftProfileName.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.selectedAppIds.isEmpty)
                    }
                }
                .padding(14)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))

                // Saved User Profiles
                if !viewModel.savedProfiles.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your Saved Profiles")
                            .font(.headline)
                        ForEach(viewModel.savedProfiles) { profile in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(profile.name)
                                        .font(.headline)
                                    Text(profile.description.isEmpty ? "\(profile.appIds.count) apps" : "\(profile.description) · \(profile.appIds.count) apps")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Load") {
                                    viewModel.applyProfile(profile)
                                }
                                Button("Install Now") {
                                    viewModel.applyProfile(profile)
                                    viewModel.startInstallBatch()
                                }
                                .buttonStyle(.borderedProminent)
                                Button(role: .destructive) {
                                    viewModel.deleteProfile(profile)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(12)
                            .background(.background, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                        }
                    }
                }

                // Built-in Machine Presets
                VStack(alignment: .leading, spacing: 10) {
                    Text("Built-In Starter Presets")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 14)], spacing: 14) {
                        ForEach(viewModel.manifest.presets) { preset in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: preset.icon)
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                    Text(preset.name)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(preset.appIds.count) apps")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(preset.subtitle)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Text(preset.appIds.joined(separator: ", "))
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)

                                Spacer(minLength: 4)

                                HStack {
                                    Button("Select in Picker") {
                                        viewModel.applyPreset(preset)
                                        viewModel.selectedSection = .picker
                                    }
                                    Spacer()
                                    Button("Install Preset") {
                                        viewModel.applyPreset(preset)
                                        viewModel.startInstallBatch()
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            .padding(14)
                            .background(.background, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}
