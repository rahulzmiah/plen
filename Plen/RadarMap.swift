import MapKit
import SwiftUI

struct RadarMap: View {
    @Environment(FlightStore.self) private var store
    @State private var camera: MapCameraPosition = .automatic
    @State private var centre: CLLocationCoordinate2D?
    @State private var heading: Double = 0     // the map's current rotation, tracked live

    private static let airports: [(String, CLLocationCoordinate2D)] = [
        ("LHR", .init(latitude: 51.4700, longitude: -0.4543)),
        ("LGW", .init(latitude: 51.1537, longitude: -0.1821)),
        ("LCY", .init(latitude: 51.5053, longitude: 0.0553)),
    ]

    /// How wide the cone of view ahead is drawn, in degrees.
    private static let viewWidth = 90.0

    var body: some View {
        // Rebuilding the map is the costliest thing the panel does, so only tick while there's a plane to move.
        TimelineView(.periodic(from: .now, by: store.aircraft.isEmpty ? 3600 : 1)) { timeline in
            map(now: timeline.date)
        }
        .overlay {
            // Tint towards the palette and melt into the card below.
            LinearGradient(stops: [
                .init(color: Theme.background.opacity(0.75), location: 0),
                .init(color: Theme.violet.opacity(0.10), location: 0.25),
                .init(color: Theme.violet.opacity(0.06), location: 0.7),
                .init(color: Theme.background.opacity(0.9), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) { header }
        .onAppear { reframe() }
        .onChange(of: store.frameVersion) { withAnimation(.easeInOut(duration: 0.6)) { reframe() } }
    }

    private func map(now: Date) -> some View {
        let focus = store.focus
        return Map(position: $camera) {
            MapCircle(center: store.home, radius: store.radiusKm * 1000)
                .foregroundStyle(Theme.violet.opacity(0.07))
                .stroke(Color.white.opacity(0.4), lineWidth: 1)

            if let facing = store.facing {
                // The view ahead: a wedge that brightens towards home, edged where your field of view ends.
                let reach = store.radiusKm * 1000
                ForEach([1.0, 0.66, 0.33], id: \.self) { fraction in
                    MapPolygon(coordinates: Geo.sector(from: store.home, bearing: facing, width: Self.viewWidth,
                                                       metres: reach * fraction))
                        .foregroundStyle(Color.white.opacity(0.055))
                }
                MapPolyline(coordinates: [
                    Geo.destination(from: store.home, bearing: facing - Self.viewWidth / 2, metres: reach),
                    store.home,
                    Geo.destination(from: store.home, bearing: facing + Self.viewWidth / 2, metres: reach),
                ])
                .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 4]))
            }

            ForEach(Self.airports, id: \.0) { code, coordinate in
                Annotation("", coordinate: coordinate, anchor: .center) {
                    VStack(spacing: 3) {
                        Rectangle().fill(.white.opacity(0.7)).frame(width: 5, height: 5).rotationEffect(.degrees(45))
                        DotText(code, cell: 1.6, color: .white.opacity(0.7))
                    }
                    .allowsHitTesting(false)
                }
            }

            Annotation("", coordinate: store.home, anchor: .center) { HomeMarker() }

            if let focus {
                let live = focus.position(at: now)
                let trail = (store.trails[focus.id] ?? []) + [live]
                if trail.count > 1 {
                    MapPolyline(coordinates: trail)
                        .stroke(Theme.amber.opacity(0.25), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: trail)
                        .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
                if let track = focus.track, let speed = focus.speedKt {
                    // Where it will be over the next two minutes.
                    let ahead = Geo.destination(from: live, bearing: track, metres: speed * 0.514444 * 120)
                    MapPolyline(coordinates: [live, ahead])
                        .stroke(Theme.amber.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [1, 5]))
                }
            }

            ForEach(store.aircraft) { aircraft in
                Annotation("", coordinate: aircraft.position(at: now), anchor: .center) {
                    PlaneMarker(aircraft: aircraft, focused: aircraft.id == focus?.id, mapHeading: heading)
                        .onTapGesture { store.pinnedID = aircraft.id }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .continuous) {
            centre = $0.camera.centerCoordinate
            heading = $0.camera.heading
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text("PLEN").font(.system(size: 15, weight: .medium)).tracking(3)
                Text(summary).caption(.white.opacity(0.7))
            }
            Spacer()
            GlassButton(symbol: "scope", help: "Re-centre on home") {
                withAnimation(.easeInOut(duration: 0.5)) { reframe() }
            }
            SettingsMenu(mapCentre: centre, mapHeading: heading)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
    }

    private var summary: String {
        let n = store.aircraft.count
        let radius = "\(Int(store.radiusKm)) km"
        return n == 0 ? "Nothing within \(radius)" : "\(n) aircraft within \(radius)"
    }

    private func reframe() {
        let span = store.radiusKm * 1000 * 2.5
        let up = store.facing ?? 0
        // Nudge the centre towards the top so the ring clears the card that overlaps the bottom of the map.
        let centre = Geo.destination(from: store.home, bearing: up + 180, metres: span * 0.04)
        // MapKit's camera has a 30° field of view, so this distance shows `span` metres top to bottom.
        let distance = span / (2 * tan(15 * Double.pi / 180))
        camera = .camera(MapCamera(centerCoordinate: centre, distance: distance, heading: up, pitch: 0))
    }
}

private struct HomeMarker: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().stroke(Theme.violet.opacity(0.7), lineWidth: 1)
                .frame(width: 30, height: 30)
                .scaleEffect(pulse ? 1 : 0.35)
                .opacity(pulse ? 0 : 1)
            Circle().fill(Theme.violet.opacity(0.3)).frame(width: 16, height: 16)
            Circle().fill(.white).frame(width: 6, height: 6)
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false)) { pulse = true } }
    }
}

private struct PlaneMarker: View {
    let aircraft: Aircraft
    let focused: Bool
    let mapHeading: Double

    var body: some View {
        ZStack {
            if focused {
                Circle().fill(.ultraThinMaterial).frame(width: 34, height: 34)
                Circle().fill(RadialGradient(colors: [Theme.amber.opacity(0.45), .clear], center: .center,
                                             startRadius: 0, endRadius: 17))
                    .frame(width: 34, height: 34)
                Circle().stroke(Theme.amber.opacity(0.8), lineWidth: 1).frame(width: 34, height: 34)
            }
            Image(systemName: "airplane")
                .font(.system(size: focused ? 15 : 12, weight: .semibold))
                .foregroundStyle(.white.opacity(focused ? 1 : 0.8))
                .rotationEffect(.degrees((aircraft.track ?? 90) - 90 - mapHeading))   // the glyph points east
                .shadow(color: .black.opacity(0.6), radius: 2)
        }
        .frame(width: 34, height: 34)
        .contentShape(Circle())
        .help(aircraft.displayName)
    }
}

struct GlassButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { GlassIcon(symbol: symbol) }
            .buttonStyle(.plain)
            .help(help)
    }
}

struct GlassIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: 30, height: 30)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 1))
            .contentShape(Rectangle())
    }
}
