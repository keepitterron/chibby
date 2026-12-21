import ChibbyCore
import SwiftUI

/// Main screen: the connection state, the dash as the bike shows it, and the handlebar
/// buttons to tap. With no bike around it is a preview of the same pages.
struct HomeView: View {
    @EnvironmentObject private var client: SABClient
    @EnvironmentObject private var dash: DashModel
    @Environment(\.scenePhase) private var scenePhase

    private let wake = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                StatusRow(status: client.status)
                DashMirrorView(state: dash.state,
                               onTap: dash.tap,
                               onRequestScreen: client.ensurePhoneScreen)
                RidesCard()
                Text("Turn the key and Chibby connects by itself. Keep it in the app switcher: iOS won't relaunch an app you swipe away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
            }
            .padding(16)
        }
        .background(Backdrop(status: client.status))
        .onReceive(wake) { _ in
            if scenePhase == .active { dash.wake(fromBike: false) }
        }
    }
}

// MARK: - Status model

/// What the rider needs to know, in plain words.
struct ConnectionStatus: Equatable {
    enum Tone { case waiting, working, good, warning, bad }
    let title: String
    let detail: String
    let symbol: String
    let tone: Tone

    var color: Color {
        switch tone {
        case .waiting: return Color(white: 0.6)
        case .working: return .orange
        case .good: return .green
        case .warning: return .yellow
        case .bad: return .red
        }
    }
}

extension SABClient {
    var status: ConnectionStatus {
        switch phase {
        case .idle:
            return .init(title: "Waiting for your bike", detail: "Turn the ignition on", symbol: "key.horizontal.fill", tone: .waiting)
        case .scanning:
            return .init(title: "Looking for your bike", detail: "Keep the phone close to the bike", symbol: "dot.radiowaves.left.and.right", tone: .working)
        case .connecting:
            return .init(title: "Connecting…", detail: connectedName ?? "Honda BTU", symbol: "link", tone: .working)
        case .securing, .assigning:
            return .init(title: "Pairing…", detail: "Setting up the handlebar buttons", symbol: "lock.shield.fill", tone: .working)
        case .ready where dashMode == .phone:
            return .init(title: "Ready to ride", detail: "The dash shows Chibby", symbol: "checkmark.circle.fill", tone: .good)
        case .ready:
            return .init(title: "Connected", detail: "Dash is on its own screen. Press Mute to switch", symbol: "rectangle.on.rectangle", tone: .warning)
        case .failed:
            return .init(title: "Something went wrong", detail: "Open Diagnostics for details", symbol: "exclamationmark.triangle.fill", tone: .bad)
        }
    }
}

private struct StatusRow: View {
    let status: ConnectionStatus

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(status.color.opacity(0.18)).frame(width: 44, height: 44)
                Image(systemName: status.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(status.color)
                    .symbolEffect(.variableColor.iterative, isActive: status.tone == .working)
                    .contentTransition(.symbolEffect(.replace))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.headline)
                Text(status.detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .animation(.smooth, value: status)
    }
}

private struct Backdrop: View {
    let status: ConnectionStatus
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.11), .black], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [status.color.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 420)
                .animation(.smooth(duration: 0.8), value: status)
        }
        .ignoresSafeArea()
    }
}
