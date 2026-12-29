import SwiftUI

struct PanelView: View {
    @Environment(FlightStore.self) private var store
    private let mapHeight: CGFloat = 290
    private let overlap: CGFloat = 46
    /// The menu bar keeps the panel's window alive after it closes, and SwiftUI carries on driving the map,
    /// the pulse and the clocks inside it. Building them only while the panel is showing lets the app go idle.
    @State private var visible = true

    var body: some View {
        ZStack(alignment: .top) {
            if visible {
                RadarMap().frame(height: mapHeight)

                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    sheet(now: timeline.date)
                }
                .padding(.top, mapHeight - overlap)
            }
        }
        .frame(width: 380, height: 606 + CGFloat(min(max(store.aircraft.count - 1, 0), 3)) * 50)
        .background(Theme.background)
        .preferredColorScheme(.dark)
        .onAppear { visible = true; store.panelOpen = true }
        .onDisappear { visible = false; store.panelOpen = false }
    }

    private func sheet(now: Date) -> some View {
        let focus = store.focus
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Text(tagline(for: focus)).font(.system(size: 11, weight: .light)).foregroundStyle(.white.opacity(0.75))
            }
            .frame(height: SheetShape.drop)
            .padding(.trailing, 20)

            if let focus {
                DetailCard(aircraft: focus, now: now)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                others(excluding: focus, now: now)
            } else {
                emptyState
            }
            footer(now: now)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            SheetShape()
                .fill(LinearGradient(colors: [Theme.card, Theme.background], startPoint: .top, endPoint: .bottom))
                .overlay(SheetShape().stroke(.white.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 18, y: -6)
        }
    }

    private func tagline(for aircraft: Aircraft?) -> String {
        guard let aircraft else { return "Clear skies" }
        return [aircraft.typeName, aircraft.registration].compactMap { $0 }.joined(separator: " · ")
    }

    private func others(excluding focus: Aircraft, now: Date) -> some View {
        let rest = store.aircraft.filter { $0.id != focus.id }
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(rest) { aircraft in
                    AircraftRow(aircraft: aircraft, now: now)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.never)
        .padding(.top, 14)
        .overlay(alignment: .top) {
            if !rest.isEmpty {
                Rectangle().fill(.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 20).padding(.top, 8)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            DotText("CLEAR SKIES", cell: 3.6)
            Text("Nothing is flying within \(Int(store.radiusKm)) km of you right now.")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footer(now: Date) -> some View {
        HStack(spacing: 6) {
            Circle().fill(store.errorMessage == nil ? Color.green.opacity(0.8) : Theme.amber).frame(width: 5, height: 5)
            Text(status(now: now)).caption(Theme.tertiary)
            Spacer()
            if store.homeSource == .fallback {
                Text("Approximate home · set it in ···").caption(Theme.amber.opacity(0.8))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func status(now: Date) -> String {
        if let error = store.errorMessage { return error }
        guard let updated = store.lastUpdated else { return "Connecting" }
        let age = Int(now.timeIntervalSince(updated))
        return age < 10 ? "Live" : "Updated \(age)s ago"
    }
}

private struct AircraftRow: View {
    @Environment(FlightStore.self) private var store
    let aircraft: Aircraft
    let now: Date
    @State private var hovering = false

    var body: some View {
        let sighting = store.sighting(of: aircraft, at: now)
        let route = store.routes[aircraft.callsign]
        let kind = [aircraft.role, aircraft.typeName].compactMap { $0 }.joined(separator: " · ")
        Button { store.pinnedID = aircraft.id } label: {
            HStack(spacing: 12) {
                CraftGlyph(helicopter: aircraft.isHelicopter, size: 11)
                    .rotationEffect(.degrees((aircraft.track ?? 90) - 90))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.07), in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    DotText(aircraft.displayName, cell: 1.9)
                    Text(route.map { "\($0.origin.iata) → \($0.destination.iata)" } ?? (kind.isEmpty ? "Unknown" : kind))
                        .font(.system(size: 10.5, weight: .light))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "%.1f km %@", sighting.distanceKm, Geo.compass(sighting.bearing)))
                        .font(.system(size: 11.5, weight: .regular))
                    Text("\(Int(aircraft.altitudeFt.rounded()).formatted()) ft")
                        .font(.system(size: 10.5, weight: .light))
                        .foregroundStyle(Theme.secondary)
                }
                .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(.white.opacity(hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The sheet's top edge: low on the left, swelling up to a shoulder on the right.
private struct SheetShape: Shape {
    static let drop: CGFloat = 30

    func path(in rect: CGRect) -> Path {
        let drop = Self.drop, corner: CGFloat = 26
        let rise = rect.width * 0.34, crest = rect.width * 0.6
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        p.addLine(to: CGPoint(x: 0, y: drop + corner))
        p.addQuadCurve(to: CGPoint(x: corner, y: drop), control: CGPoint(x: 0, y: drop))
        p.addLine(to: CGPoint(x: rise, y: drop))
        p.addCurve(to: CGPoint(x: crest, y: 0),
                   control1: CGPoint(x: (rise + crest) / 2, y: drop),
                   control2: CGPoint(x: (rise + crest) / 2, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX - corner, y: 0))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: corner), control: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
