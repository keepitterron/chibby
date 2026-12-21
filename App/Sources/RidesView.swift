import Charts
import ChibbyCore
import MapKit
import SwiftUI

// MARK: - Home screen card

/// The way into the ride log from the home screen: the ride being recorded, or the last one.
struct RidesCard: View {
    @EnvironmentObject private var rides: RideModel

    var body: some View {
        NavigationLink {
            RidesView()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: rides.live == nil ? "map.fill" : "record.circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(rides.live == nil ? Color.orange : Color.red)
                    .symbolEffect(.pulse, isActive: rides.live != nil)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private var title: String {
        rides.live == nil ? "Rides" : "Recording"
    }

    private var detail: String {
        if let live = rides.live { return live.caption }
        if !rides.locationAllowed { return "Allow location to record rides" }
        guard let last = rides.rides.first(where: { $0.summary != nil }), let summary = last.summary else {
            return "Recorded while the bike is connected"
        }
        return "Last: \(RideFormat.distance(summary.distanceMeters)) · \(RideFormat.day(summary.startMillis))"
    }
}

private extension LiveRide {
    var caption: String {
        switch status {
        case .waitingForFix: return "Waiting for GPS"
        case .recording: return RideFormat.distance(distanceMeters)
        case .locationUnavailable: return "Location is off"
        }
    }
}

// MARK: - The log

struct RidesView: View {
    @EnvironmentObject private var rides: RideModel

    var body: some View {
        List {
            if !rides.alwaysAllowed {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Rides are recorded with the phone locked only if Chibby may use location always.")
                            .font(.subheadline)
                        Button("Allow location always") { rides.requestAlwaysLocation() }
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
            if let live = rides.live {
                Section("Now") {
                    Label(live.caption, systemImage: "record.circle").foregroundStyle(.red)
                }
            }
            Section {
                ForEach(rides.rides.filter { $0.summary != nil }) { ride in
                    NavigationLink {
                        RideDetailView(rideId: ride.id)
                    } label: {
                        RideRow(ride: ride)
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { rides.delete(ride.id) }
                    }
                }
            }
        }
        .overlay {
            if rides.rides.allSatisfy({ $0.summary == nil }) && rides.live == nil {
                ContentUnavailableView("No rides yet", systemImage: "map",
                                       description: Text("A ride is recorded whenever the bike is connected."))
            }
        }
        .navigationTitle("Rides")
    }
}

private struct RideRow: View {
    let ride: RideDocument

    var body: some View {
        if let summary = ride.summary {
            HStack(spacing: 12) {
                RouteShape(points: RoutePreview.decode(summary.preview))
                    .stroke(.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 54, height: 54)
                    .padding(6)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(ride.title ?? RideFormat.dayAndTime(summary.startMillis)).font(.headline).lineLimit(1)
                        if ride.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                    }
                    Text("\(RideFormat.distance(summary.distanceMeters)) · \(RideFormat.duration(summary.movingMillis)) moving")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The route's outline, fitted to the frame with north up.
private struct RouteShape: Shape {
    let points: [LatLon]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1,
              let minLat = points.map(\.latitude).min(), let maxLat = points.map(\.latitude).max(),
              let minLon = points.map(\.longitude).min(), let maxLon = points.map(\.longitude).max()
        else { return path }
        // A degree of longitude is shorter than one of latitude away from the equator.
        let squeeze = cos((minLat + maxLat) / 2 * .pi / 180)
        let width = max((maxLon - minLon) * squeeze, 1e-9), height = max(maxLat - minLat, 1e-9)
        let scale = min(rect.width / width, rect.height / height)
        let dx = rect.midX - width * scale / 2, dy = rect.midY - height * scale / 2
        for (index, point) in points.enumerated() {
            let spot = CGPoint(x: dx + (point.longitude - minLon) * squeeze * scale,
                               y: dy + (maxLat - point.latitude) * scale)
            if index == 0 { path.move(to: spot) } else { path.addLine(to: spot) }
        }
        return path
    }
}

// MARK: - One ride

struct RideDetailView: View {
    let rideId: String
    @EnvironmentObject private var rides: RideModel
    @Environment(\.dismiss) private var dismiss
    @State private var ride: LoadedRide?
    @State private var export: URL?
    @State private var confirmDelete = false

    private var document: RideDocument? {
        rides.rides.first { $0.id == rideId } ?? ride?.document
    }

    var body: some View {
        ScrollView {
            if let document, let summary = document.summary {
                VStack(spacing: 16) {
                    map
                    StatsGrid(summary: summary)
                    if let ride {
                        SpeedChart(samples: SpeedSample.of(ride))
                    }
                    if !summary.stops.isEmpty {
                        StopsList(stops: summary.stops)
                    }
                }
                .padding(16)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .navigationTitle(document.flatMap { $0.title ?? $0.summary.map { RideFormat.dayAndTime($0.startMillis) } } ?? "Ride")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let document {
                    Button("Favourite", systemImage: document.favorite ? "star.fill" : "star") {
                        rides.setFavorite(rideId, !document.favorite)
                    }
                }
                if let export {
                    ShareLink(item: export) { Image(systemName: "square.and.arrow.up") }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .confirmationDialog("Delete this ride?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                rides.delete(rideId)
                dismiss()
            }
        }
        .task {
            let loaded = await rides.load(rideId)
            ride = loaded
            export = loaded.flatMap(rides.exportGpx)
        }
    }

    @ViewBuilder private var map: some View {
        if let ride {
            Map {
                ForEach(Array(ride.segments.enumerated()), id: \.offset) { _, segment in
                    MapPolyline(coordinates: segment.fixes.map {
                        CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    })
                    .stroke(.orange, lineWidth: 4)
                }
            }
            .frame(height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.06)).frame(height: 280)
        }
    }
}

private struct StatsGrid: View {
    let summary: RideSummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            stat("Distance", RideFormat.distance(summary.distanceMeters), "point.topleft.down.to.point.bottomright.curvepath")
            stat("Moving time", RideFormat.duration(summary.movingMillis), "timer")
            stat("Total time", RideFormat.duration(summary.durationMillis), "clock")
            if let speed = summary.averageMovingSpeedMps { stat("Average", RideFormat.speed(speed), "speedometer") }
            if let speed = summary.maxSpeedMps { stat("Top speed", RideFormat.speed(speed), "gauge.with.dots.needle.100percent") }
            if let gain = summary.elevation.gainMeters, let loss = summary.elevation.lossMeters {
                stat("Climb / descent", "\(Int(gain.rounded())) m / \(Int(loss.rounded())) m", "mountain.2.fill")
            }
            if let left = summary.maxLeanLeftDegrees, let right = summary.maxLeanRightDegrees {
                stat("Lean left / right", "\(Int(left.rounded()))° / \(Int(right.rounded()))°", "angle")
            }
            stat("Curves left / right", "\(summary.curves.left) / \(summary.curves.right)", "arrow.triangle.turn.up.right.diamond")
            if let weather = summary.weather {
                stat("Temperature", "\(Int(weather.minCelsius.rounded()))° to \(Int(weather.maxCelsius.rounded()))°C", "thermometer.medium")
            }
        }
    }

    private func stat(_ name: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(name, systemImage: symbol).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct SpeedSample: Identifiable {
    let id: Int
    let time: Date
    let kmh: Double

    /// At most a few hundred points, enough for the width of a phone.
    static func of(_ ride: LoadedRide) -> [SpeedSample] {
        let fixes = ride.segments.flatMap(\.fixes).filter { $0.speedMps != nil }
        let step = max(1, fixes.count / 300)
        return stride(from: 0, to: fixes.count, by: step).map { index in
            SpeedSample(id: index,
                        time: Date(timeIntervalSince1970: Double(fixes[index].timeMillis) / 1000),
                        kmh: (fixes[index].speedMps ?? 0) * 3.6)
        }
    }
}

private struct SpeedChart: View {
    let samples: [SpeedSample]

    var body: some View {
        if samples.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("SPEED").font(.caption.weight(.semibold)).foregroundStyle(.secondary).tracking(1.2)
                Chart(samples) { sample in
                    LineMark(x: .value("Time", sample.time), y: .value("km/h", sample.kmh))
                        .foregroundStyle(.orange)
                }
                .frame(height: 160)
            }
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct StopsList: View {
    let stops: [ChibbyCore.Stop]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STOPS").font(.caption.weight(.semibold)).foregroundStyle(.secondary).tracking(1.2)
            ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                HStack {
                    Image(systemName: stop.kind == .ignitionOff ? "key.horizontal" : "pause.circle")
                    Text(RideFormat.time(stop.startMillis))
                    Spacer()
                    Text(RideFormat.duration(stop.durationMillis)).foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Formatting

enum RideFormat {
    static func distance(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters.rounded())) m" : String(format: "%.1f km", meters / 1000)
    }

    static func speed(_ mps: Double) -> String {
        "\(Int((mps * 3.6).rounded())) km/h"
    }

    static func duration(_ millis: Int64) -> String {
        let minutes = Int(millis / 60_000)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func day(_ millis: Int64) -> String {
        date(millis).formatted(.dateTime.day().month(.abbreviated))
    }

    static func dayAndTime(_ millis: Int64) -> String {
        date(millis).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    static func time(_ millis: Int64) -> String {
        date(millis).formatted(.dateTime.hour().minute())
    }

    private static func date(_ millis: Int64) -> Date {
        Date(timeIntervalSince1970: Double(millis) / 1000)
    }
}
