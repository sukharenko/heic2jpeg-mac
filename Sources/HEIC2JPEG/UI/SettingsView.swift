import SwiftUI

public struct SettingsView: View {
    @Bindable public var settings: SettingsStore
    public var launchAtLogin: LaunchAtLoginModel

    public init(
        settings: SettingsStore,
        launchAtLogin: LaunchAtLoginModel = LaunchAtLoginModel()
    ) {
        self.settings = settings
        self.launchAtLogin = launchAtLogin
    }

    public var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Dropzone Position")
                    .font(.headline)
                Text("Choose which screen edge holds the HEIC dropzone.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ScreenPositionPreview(
                selectedEdge: $settings.edge,
                selectedVertical: $settings.vertical
            )

            VStack(spacing: 12) {
                HStack {
                    Text("Screen Edge")
                        .frame(width: 110, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    Picker("Screen Edge", selection: $settings.edge) {
                        ForEach(ScreenEdge.allCases) { edge in
                            Text(edge.displayName).tag(edge)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("Vertical Position")
                        .frame(width: 110, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    Picker("Vertical Position", selection: $settings.vertical) {
                        ForEach(VerticalPosition.allCases) { vertical in
                            Text(vertical.displayName).tag(vertical)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, 8)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)

                if launchAtLogin.status == .requiresApproval {
                    HStack(spacing: 6) {
                        Text("Approval required in System Settings → Login Items.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings") {
                            launchAtLogin.openSystemSettings()
                        }
                        .controlSize(.small)
                    }
                } else if let errorMessage = launchAtLogin.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 8)
        }
        .padding(24)
        .frame(width: 390)
        .onAppear {
            launchAtLogin.refresh()
        }
    }
}

private struct ScreenPositionPreview: View {
    @Binding var selectedEdge: ScreenEdge
    @Binding var selectedVertical: VerticalPosition

    var body: some View {
        ZStack {
            // Stylized macOS display frame
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.accentColor.opacity(0.14),
                            Color.secondary.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
                }

            // Subtle menu bar silhouette
            VStack {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 12)
                Spacer()
                // Subtle dock silhouette
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 96, height: 6)
                    .padding(.bottom, 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Six interactive edge slots (Left/Right × Top/Middle/Bottom)
            HStack {
                edgeColumn(for: .left)
                Spacer()
                edgeColumn(for: .right)
            }
            .padding(.top, 18)
            .padding(.bottom, 16)
        }
        .frame(width: 260, height: 158)
    }

    private func edgeColumn(for edge: ScreenEdge) -> some View {
        VStack(spacing: 12) {
            ForEach(VerticalPosition.allCases) { vertical in
                let isSelected = (selectedEdge == edge && selectedVertical == vertical)
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        selectedEdge = edge
                        selectedVertical = vertical
                    }
                } label: {
                    let shape = edgeSlotShape(edge: edge)
                    shape
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.14))
                        .frame(width: isSelected ? 18 : 11, height: 30)
                        .overlay {
                            if isSelected {
                                Capsule()
                                    .fill(Color.white.opacity(0.85))
                                    .frame(width: 2.5, height: 12)
                            }
                        }
                        .frame(width: 28, height: 34, alignment: edge == .left ? .leading : .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(edge.displayName) — \(vertical.displayName)")
            }
        }
    }

    private func edgeSlotShape(edge: ScreenEdge) -> UnevenRoundedRectangle {
        if edge == .left {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 6,
                topTrailingRadius: 6,
                style: .continuous
            )
        } else {
            UnevenRoundedRectangle(
                topLeadingRadius: 6,
                bottomLeadingRadius: 6,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )
        }
    }
}
