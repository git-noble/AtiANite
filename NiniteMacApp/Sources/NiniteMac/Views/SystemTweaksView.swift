import NiniteMacCore
import SwiftUI

struct SystemTweaksView: View {
    @Bindable var viewModel: NiniteMacViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Fresh-Mac Tweaks")
                            .font(.title2.bold())
                        Text("OPTIONAL POWER PACK")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.purple.opacity(0.16), in: Capsule())
                            .foregroundStyle(.purple)
                    }
                    Text("Safe, one-click macOS Finder, Dock, and runtime defaults — every Finder & Dock tweak is cleanly reversible to Apple defaults.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    viewModel.refreshSystemTweaks()
                } label: {
                    Label("Refresh Status", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.runningTweakId != nil)
            }
            .padding(16)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(SystemTweakCategory.allCases, id: \.self) { category in
                        let items = viewModel.systemTweaks.filter { $0.category == category }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(category.rawValue)
                                    .font(.headline)

                                VStack(spacing: 8) {
                                    ForEach(items) { tweak in
                                        tweakRow(tweak)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .task {
            if viewModel.systemTweaks.isEmpty {
                viewModel.refreshSystemTweaks()
            }
        }
    }

    @ViewBuilder
    private func tweakRow(_ tweak: SystemTweakItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: tweak.icon)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(tweak.isApplied ? .green : .accentColor)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tweak.title)
                        .font(.headline)
                    Text(tweak.isApplied ? "Applied" : "Apple Default")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background((tweak.isApplied ? Color.green : Color.secondary).opacity(0.15), in: Capsule())
                        .foregroundStyle(tweak.isApplied ? .green : .secondary)
                }
                Text(tweak.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.runningTweakId == tweak.id {
                ProgressView()
                    .controlSize(.small)
            } else {
                if tweak.isApplied && tweak.isReversibleDefault {
                    Button("Reset to Default") {
                        viewModel.resetSystemTweak(tweak.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.runningTweakId != nil)
                }

                Button(tweak.isApplied ? (tweak.isReversibleDefault ? "Re-Apply" : "Installed") : "Apply") {
                    viewModel.applySystemTweak(tweak.id)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.runningTweakId != nil || (tweak.isApplied && !tweak.isReversibleDefault))
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }
}
