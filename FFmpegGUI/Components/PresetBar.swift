import SwiftUI
import FFmpegCore

/// Shared preset selector and "Save Preset..." popover.
struct PresetBar: View {
    let presets: [SavedPreset]
    let selectedPresetID: UUID?
    let onSelectPreset: (SavedPreset) -> Void
    let onSavePreset: (String) -> Void

    @State private var showSavePopover = false
    @State private var newPresetName = ""

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                let builtIn = presets.filter(\.isBuiltIn)
                let custom = presets.filter { !$0.isBuiltIn }

                if !builtIn.isEmpty {
                    Section("Built-In Presets") {
                        ForEach(builtIn) { preset in
                            Button {
                                onSelectPreset(preset)
                            } label: {
                                Text(preset.name)
                            }
                        }
                    }
                }

                if !custom.isEmpty {
                    Section("My Presets") {
                        ForEach(custom) { preset in
                            Button {
                                onSelectPreset(preset)
                            } label: {
                                Text(preset.name)
                            }
                        }
                    }
                }
            } label: {
                let currentName = presets.first(where: { $0.id == selectedPresetID })?.name ?? "All Presets…"
                Label(currentName, systemImage: "star")
                    .symbolRenderingMode(.hierarchical)
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()

            if let current = presets.first(where: { $0.id == selectedPresetID }), !current.subtitle.isEmpty {
                Text(current.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                newPresetName = ""
                showSavePopover = true
            } label: {
                Label("Save Preset…", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showSavePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Save Current Settings")
                        .font(.headline)
                    TextField("Preset name", text: $newPresetName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                    HStack {
                        Spacer()
                        Button("Cancel") {
                            showSavePopover = false
                        }
                        Button("Save") {
                            let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                onSavePreset(trimmed)
                                showSavePopover = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding()
            }
        }
    }
}
