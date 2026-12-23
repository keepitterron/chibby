import ChibbyCore
import SwiftUI

/// The dash, mirrored: the page the bike shows (or would show), and under it the handlebar
/// buttons that do something on that page. A tap sends the same press the handlebar would.
struct DashMirrorView: View {
    let state: MirrorState
    let onTap: (MirrorAction) -> Void
    let onRequestScreen: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            screen
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 2))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
            if let projection = state.projection {
                Label(projection.delivery.caption, systemImage: projection.delivery.symbol)
                    .font(.footnote)
                    .foregroundStyle(projection.delivery.isProblem ? Color.yellow : Color.secondary)
                ButtonPad(actions: projection.popUp?.actions ?? projection.page.actions, onTap: onTap)
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .animation(.snappy(duration: 0.2), value: state)
    }

    @ViewBuilder private var screen: some View {
        switch state {
        case .idle:
            ZStack { Color.black; ProgressView() }
        case .clusterOwnsScreen(let pending, let overdue):
            ZStack {
                Color.black
                VStack(spacing: 10) {
                    Image(systemName: "gauge.with.dots.needle.67percent").font(.largeTitle).foregroundStyle(.secondary)
                    Text("The bike is showing its own screen").font(.subheadline.weight(.medium))
                    if overdue {
                        Text("The dash kept its screen. Press Mode on the handlebar.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button(pending ? "Asking…" : "Show Chibby on the dash", action: onRequestScreen)
                        .buttonStyle(.borderedProminent)
                        .disabled(pending)
                }
                .multilineTextAlignment(.center)
                .padding()
            }
        case .projecting(let projection):
            PageView(page: projection.page)
                .overlay {
                    if let popUp = projection.popUp { PopUpView(popUp: popUp) }
                }
        }
    }
}

// MARK: - The page

private struct PageView: View {
    let page: MirrorPage

    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.height / 10
            VStack(spacing: 0) {
                Text(page.title ?? "")
                    .font(.system(size: unit * 1.1, weight: .semibold))
                    .foregroundStyle(page.headerTextColor?.color ?? .white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: unit * 2)
                    .background(page.accent.color)
                Group {
                    switch page.kind {
                    case .live: live(unit)
                    case .menu: menu(unit)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(page.bodyColor.color)
            }
        }
    }

    private func live(_ unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.4) {
            block(page.leftBlock, unit)
            content(unit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(page.contentColor?.color ?? .clear, in: RoundedRectangle(cornerRadius: unit * 0.5))
            block(page.rightBlock, unit)
        }
        .padding(unit * 0.4)
    }

    @ViewBuilder private func block(_ block: MirrorActionBlock?, _ unit: CGFloat) -> some View {
        if let block {
            VStack(spacing: unit * 0.5) {
                Image(systemName: block.arrow.symbol)
                    .font(.system(size: unit * 0.8, weight: .bold))
                    .foregroundStyle(block.arrowTint?.color ?? .white)
                if let icon = block.icon {
                    Image(systemName: icon.symbol)
                        .font(.system(size: unit * 1.4, weight: .semibold))
                        .foregroundStyle(block.iconTint?.color ?? .white)
                }
            }
            .frame(width: unit * 2.6)
            .frame(maxHeight: .infinity)
            .background(block.background?.color ?? .clear, in: RoundedRectangle(cornerRadius: unit * 0.5))
        } else {
            Color.clear.frame(width: unit * 2.6)
        }
    }

    private func menu(_ unit: CGFloat) -> some View {
        let arrows = page.menuArrows
        let tint = arrows?.tint?.color ?? .white
        return VStack(spacing: 0) {
            arrow(arrows?.up, tint, unit)
            HStack(spacing: 0) {
                arrow(arrows?.left, tint, unit).frame(width: unit * 1.6)
                content(unit).frame(maxWidth: .infinity)
                arrow(arrows?.right, tint, unit).frame(width: unit * 1.6)
            }
            .frame(maxHeight: .infinity)
            arrow(arrows?.down, tint, unit)
        }
        .padding(unit * 0.3)
        .overlay(alignment: .bottomTrailing) {
            if let position = page.menuPosition, position.count > 1 {
                Text("\(position.index + 1)/\(position.count)")
                    .font(.system(size: unit * 0.6, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(unit * 0.4)
            }
        }
    }

    private func arrow(_ icon: IconId?, _ tint: Color, _ unit: CGFloat) -> some View {
        Image(systemName: icon?.symbol ?? "circle")
            .font(.system(size: unit * 0.8, weight: .bold))
            .foregroundStyle(tint)
            .opacity(icon == nil ? 0 : 1)
            .frame(height: unit)
    }

    private func content(_ unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.6) {
            if let icon = page.contentIcon {
                Image(systemName: icon.symbol)
                    .font(.system(size: unit * 2.2))
                    .foregroundStyle(page.contentIconTint?.color ?? .white)
            }
            VStack(alignment: page.contentIcon == nil ? .center : .leading, spacing: unit * 0.2) {
                ForEach(Array(page.lines.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(.system(size: index == 0 ? unit * 1.2 : unit * 0.9, weight: index == 0 ? .semibold : .regular))
                        .foregroundStyle((page.lineColors.indices.contains(index) ? page.lineColors[index]?.color : nil) ?? .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .padding(.horizontal, unit * 0.4)
    }
}

private struct PopUpView: View {
    let popUp: MirrorPopUp

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
            VStack(spacing: 8) {
                Image(systemName: popUp.icon.symbol).font(.title)
                Text(popUp.message).font(.headline).multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(ColorId.greyDark.color, in: RoundedRectangle(cornerRadius: 14))
            .padding(24)
        }
    }
}

// MARK: - The buttons

/// The page's actions laid out like a handlebar pad: up and down in the middle column,
/// left, primary and right across, and the way back to the carousel in the corner.
private struct ButtonPad: View {
    let actions: [MirrorAction]
    let onTap: (MirrorAction) -> Void

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow { cell(.header); cell(.up); cell(nil) }
            GridRow { cell(.left); cell(.primary); cell(.right) }
            GridRow { cell(nil); cell(.down); cell(nil) }
        }
    }

    @ViewBuilder private func cell(_ slot: MirrorSlot?) -> some View {
        if let slot, let action = actions.first(where: { $0.slot == slot }) {
            Button { onTap(action) } label: {
                VStack(spacing: 4) {
                    Image(systemName: action.token.symbol).font(.title3.weight(.semibold))
                    Text(action.token.label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(ButtonFunction(rawValue: action.functionId.rawValue)?.label ?? "")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!action.enabled)
            .opacity(action.enabled ? 1 : 0.4)
        } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: 64)
        }
    }
}

// MARK: - Words, symbols and colours

private extension MirrorDelivery {
    var caption: String {
        switch self {
        case .preview: return "Preview. Connect the bike to see this on the dash"
        case .inFlight: return "Sending to the dash…"
        case .confirmed: return "On the dash"
        case .handoverUnconfirmed: return "Sent. Waiting for the dash to switch screens"
        case .rejected(let status, _): return "The dash refused this screen (status \(status))"
        case .timedOut: return "No answer from the dash"
        }
    }

    var symbol: String {
        switch self {
        case .preview: return "iphone"
        case .inFlight, .handoverUnconfirmed: return "arrow.up.circle"
        case .confirmed: return "checkmark.circle"
        case .rejected, .timedOut: return "exclamationmark.triangle"
        }
    }

    var isProblem: Bool {
        switch self {
        case .rejected, .timedOut: return true
        default: return false
        }
    }
}

private extension MirrorActionToken {
    var label: String {
        switch self {
        case .carouselPrevious: return "Previous"
        case .carouselNext: return "Next"
        case .open: return "Open"
        case .goBack: return "Back"
        case .openRootMenu: return "Home"
        case .play: return "Play"
        case .pause: return "Pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .volumeMute: return "Mute"
        case .refreshWeather: return "Refresh"
        case .playPlaylist: return "Play"
        case .dismiss: return "Dismiss"
        }
    }

    var symbol: String {
        switch self {
        case .carouselPrevious: return "chevron.up"
        case .carouselNext: return "chevron.down"
        case .open: return "arrow.right.circle.fill"
        case .goBack: return "arrow.uturn.backward"
        case .openRootMenu: return "house.fill"
        case .play: return "play.fill"
        case .pause: return "pause.fill"
        case .nextTrack: return "forward.end.fill"
        case .previousTrack: return "backward.end.fill"
        case .volumeUp: return "speaker.plus.fill"
        case .volumeDown: return "speaker.minus.fill"
        case .volumeMute: return "speaker.slash.fill"
        case .refreshWeather: return "arrow.clockwise"
        case .playPlaylist: return "play.circle.fill"
        case .dismiss: return "xmark"
        }
    }
}

private extension IconId {
    /// The closest SF Symbol to the icon the dash draws.
    var symbol: String {
        if name.contains("ARROW_LEFT") { return "chevron.left" }
        if name.contains("ARROW_RIGHT") { return "chevron.right" }
        if name.contains("ARROW_UP") { return "chevron.up" }
        if name.contains("ARROW_DOWN") { return "chevron.down" }
        switch name {
        case "MUSIC", "ACTIVE_MUSIC": return "music.note"
        case "VOLUME", "VOLUME_STATIC": return "speaker.wave.2.fill"
        case "CALL": return "phone.fill"
        case "NAVIGATION": return "location.north.fill"
        case "MESSAGE": return "message.fill"
        case "WEATHER_SUNNY": return "sun.max.fill"
        case "WEATHER_CLEAR": return "moon.stars.fill"
        case "WEATHER_SUN_AND_CLOUD": return "cloud.sun.fill"
        case "WEATHER_CLOUDY": return "cloud.fill"
        case "WEATHER_RAIN": return "cloud.rain.fill"
        case "WEATHER_STORM": return "cloud.bolt.rain.fill"
        case "WEATHER_SNOW": return "cloud.snow.fill"
        case "WEATHER_FOG": return "cloud.fog.fill"
        case "FORECAST": return "calendar"
        case "NO_WEATHER": return "icloud.slash"
        case "LIVE_PLAY", "POPUP_PLAY": return "play.fill"
        case "LIVE_PAUSE", "POPUP_PAUSE": return "pause.fill"
        case "LIVE_NEXT", "POPUP_NEXT": return "forward.end.fill"
        case "LIVE_RETRY", "POPUP_RETRY": return "arrow.clockwise"
        case "LIVE_VOLUME_UP", "POPUP_VOLUME_UP": return "speaker.plus.fill"
        case "LIVE_VOLUME_DOWN", "POPUP_VOLUME_DOWN": return "speaker.minus.fill"
        case "LIVE_ACCEPT", "POPUP_ACCEPT": return "checkmark"
        case "LIVE_CANCEL_ONE_BUTTON", "LIVE_CANCEL_TWO_BUTTONS", "LIVE_NEGATIVE", "POPUP_CANCEL": return "xmark"
        default: return "square.dashed"
        }
    }
}

private extension ColorId {
    var color: Color {
        let rgb = defaultRgb
        return Color(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }
}
