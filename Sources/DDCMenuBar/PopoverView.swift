import SwiftUI

struct PopoverView: View {
    @ObservedObject var controller: DDCController
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            headerCard
            brightnessCard
            volumeCard
            inputsCard
            powerRow
            footerRow
        }
        .padding(14)
        .frame(width: 312)
        .background(.ultraThinMaterial)
    }

    // MARK: - Header

    private var headerCard: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                Image(systemName: "display")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.monitorName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(controller.isConnected ? Color.green : Color.orange)
                        .frame(width: 6.5, height: 6.5)
                    Text(inputDisplayLabel(controller.currentInput))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(action: { controller.refreshMonitorInfo() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Obnoviť stav monitora")
        }
    }

    // MARK: - Brightness Card (macOS Control Center + Auto Sync)

    private var brightnessCard: some View {
        ControlCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Jas")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Text("\(controller.brightness) %")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                MacControlSlider(
                    value: Binding(
                        get: { Double(controller.brightness) },
                        set: { controller.setBrightnessFromUser(Int($0.rounded())) }
                    ),
                    icon: controller.brightness == 0 ? "sun.min.fill" : "sun.max.fill",
                    iconRotation: Double(controller.brightness) * 0.6,
                    onIconTap: nil
                )

                Divider()
                    .opacity(0.45)

                HStack(spacing: 8) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(controller.autoSyncEnabled ? Color.accentColor : Color.secondary)
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Automaticky podľa Macu")
                            .font(.system(size: 11.5, weight: .medium))

                        HStack(spacing: 6) {
                            Text(autoSyncSubtitle)
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(.secondary)

                            if controller.autoSyncEnabled && controller.brightnessOffset != 0 {
                                Button("Reset") {
                                    controller.resetBrightnessOffset()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                        }
                    }

                    Spacer()

                    Toggle("", isOn: $controller.autoSyncEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    private var autoSyncSubtitle: String {
        guard controller.autoSyncEnabled else {
            return "Manuálne ovládanie"
        }
        guard let mac = controller.macBrightness else {
            return "Čakám na displej Macu"
        }
        if controller.brightnessOffset == 0 {
            return "Synchronizované s Macom (\(mac) %)"
        }
        let sign = controller.brightnessOffset > 0 ? "+" : ""
        return "Mac \(mac) % (posun \(sign)\(controller.brightnessOffset) %)"
    }

    // MARK: - Volume Card (macOS Control Center style)

    private var volumeCard: some View {
        ControlCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Zvuk")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Text(controller.volume == 0 ? "Stlmené" : "\(controller.volume) %")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                MacControlSlider(
                    value: Binding(
                        get: { Double(controller.volume) },
                        set: { controller.setVolume(Int($0.rounded())) }
                    ),
                    icon: volumeIconName(controller.volume),
                    iconRotation: 0,
                    onIconTap: { controller.toggleMute() }
                )
            }
        }
    }

    // MARK: - Inputs Card

    private var inputsCard: some View {
        ControlCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Vstup")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.9))

                HStack(spacing: 8) {
                    InputTileButton(
                        title: "DisplayPort 2",
                        subtitle: "DP2",
                        icon: "display",
                        isActive: controller.currentInput == "dp2",
                        action: { controller.switchInput("dp2") }
                    )

                    InputTileButton(
                        title: "HDMI 1",
                        subtitle: "HDMI",
                        icon: "cable.connector",
                        isActive: controller.currentInput == "hdmi1",
                        action: { controller.switchInput("hdmi1") }
                    )
                }
            }
        }
    }

    // MARK: - Power Row

    private var powerRow: some View {
        HStack(spacing: 8) {
            ActionTileButton(
                title: "Zapnúť",
                icon: "sun.max.circle.fill",
                tint: .orange,
                action: { controller.powerOn() }
            )

            ActionTileButton(
                title: "Vypnúť",
                icon: "moon.zzz.fill",
                tint: .indigo,
                action: { controller.powerOff() }
            )
        }
    }

    // MARK: - Footer

    private var footerRow: some View {
        HStack {
            Text("DDCMenuBar")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
            Spacer()
            Button(action: onQuit) {
                HStack(spacing: 4) {
                    Image(systemName: "power")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Ukončiť")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func volumeIconName(_ vol: Int) -> String {
        switch vol {
        case 0: return "speaker.slash.fill"
        case 1...33: return "speaker.wave.1.fill"
        case 34...66: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    private func inputDisplayLabel(_ code: String) -> String {
        switch code {
        case "dp2": return "Aktívny: DisplayPort 2"
        case "dp1": return "Aktívny: DisplayPort 1"
        case "hdmi1": return "Aktívny: HDMI 1"
        case "hdmi2": return "Aktívny: HDMI 2"
        case "usbc": return "Aktívny: USB-C"
        default: return "Vstup: \(code)"
        }
    }
}

// MARK: - macOS Control Center Pill Slider

private struct MacControlSlider: View {
    @Binding var value: Double
    let icon: String
    let iconRotation: Double
    let onIconTap: (() -> Void)?

    @State private var isDragging = false

    private let trackHeight: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let width = max(trackHeight, geo.size.width)
            let progress = max(0, min(1, value / 100.0))
            let fillWidth = trackHeight + (width - trackHeight) * progress

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.11))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )

                Capsule()
                    .fill(Color.white.opacity(0.95))
                    .shadow(color: Color.black.opacity(isDragging ? 0.18 : 0.10), radius: isDragging ? 4 : 2, x: 0, y: 1)
                    .frame(width: fillWidth, height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.16), radius: 2, x: -0.5, y: 0)
                    .frame(width: trackHeight - 2, height: trackHeight - 2)
                    .offset(x: fillWidth - trackHeight + 1)

                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.68))
                    .rotationEffect(.degrees(iconRotation))
                    .frame(width: trackHeight, height: trackHeight)
                    .contentShape(Circle())
                    .onTapGesture {
                        onIconTap?()
                    }
            }
            .frame(height: trackHeight)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let usableWidth = max(1, width - trackHeight)
                        let clampedX = max(0, min(usableWidth, gesture.location.x - trackHeight / 2))
                        let newValue = (clampedX / usableWidth) * 100.0
                        value = newValue
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.85), value: isDragging)
        }
        .frame(height: trackHeight)
    }
}

// MARK: - Reusable Glass Cards & Tiles

private struct ControlCard<Content: View>: View {
    var padding: CGFloat = 11
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }
}

private struct InputTileButton: View {
    let title: String
    let subtitle: String
    let icon: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(isActive ? Color.white.opacity(0.24) : Color.primary.opacity(0.08))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.8))
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white : Color.primary)
                        .lineLimit(1)
                    Text(isActive ? "Aktívny" : subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isActive ? Color.white.opacity(0.8) : Color.secondary)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isActive
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(Color.primary.opacity(isHovered ? 0.10 : 0.055))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isActive ? Color.white.opacity(0.22) : Color.primary.opacity(0.07), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct ActionTileButton: View {
    let title: String
    let icon: String
    let tint: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.11 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
