import SwiftUI

/// Everything about the aircraft in focus, plus where to look for it.
struct DetailCard: View {
    @Environment(FlightStore.self) private var store
    let aircraft: Aircraft
    let now: Date

    var body: some View {
        let sighting = store.sighting(of: aircraft, at: now)
        let route = store.routes[aircraft.callsign]
        let info = store.info[aircraft.id]
        let pinned = store.pinnedID == aircraft.id
        let hasLogo = AirlineLogo.has(aircraft.airlineCode)

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    if hasLogo { AirlineLogo(code: aircraft.airlineCode) }
                    DotText(aircraft.displayName, cell: min(4.6, 210 / CGFloat(aircraft.displayName.count * 6)))
                    Text(route?.airline ?? info?.owner ?? aircraft.typeName ?? "Unknown operator")
                        .font(.system(size: 14, weight: .light))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        TrendPill(rate: aircraft.verticalRate, hovering: aircraft.isHovering)
                        if pinned {
                            Button { store.pinnedID = nil } label: {
                                HStack(spacing: 4) {
                                    Text("Pinned").font(.system(size: 10.5))
                                    Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                                }
                                .foregroundStyle(Theme.amber)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Theme.amber.opacity(0.12), in: Capsule())
                                .overlay(Capsule().stroke(Theme.amber.opacity(0.3), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .help("Go back to following the nearest aircraft")
                        }
                    }
                }
                Spacer(minLength: 8)
                LookGauge(bearing: sighting.bearing, elevation: sighting.elevation, facing: store.facing)
                    .frame(width: 104, height: 104)
            }

            if let route {
                RouteStrip(route: route, progress: route.progress(at: aircraft.position(at: now)))
            } else if aircraft.isHelicopter || aircraft.role != nil {
                AirframeStrip(aircraft: aircraft, info: info)
            } else {
                Text("No route on file for this flight").caption(Theme.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            }

            HStack(alignment: .top, spacing: 0) {
                Stat(value: Int(aircraft.altitudeFt.rounded()).formatted(.number.grouping(.automatic)), label: "Feet")
                Stat(value: aircraft.speedKt.map { String(Int($0.rounded())) } ?? "-", label: "Knots")
                Stat(value: String(format: "%.1f", sighting.distanceKm), label: "Km away")
            }
        }
    }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 7) {
            DotText(value, cell: 2.6)
            Text(label).font(.system(size: 11, weight: .light)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TrendPill: View {
    let rate: Double?
    var hovering = false

    var body: some View {
        let r = rate ?? 0
        let (symbol, word): (String, String) =
            r > 250 ? ("arrow.up.right", "Climbing") : r < -250 ? ("arrow.down.right", "Descending")
            : hovering ? ("smallcircle.filled.circle", "Hovering") : ("arrow.right", "Level")
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 8, weight: .semibold))
            Text(abs(r) > 250 ? "\(word) \(Int(abs(r).rounded())) ft/min" : word)
                .font(.system(size: 10.5, weight: .regular))
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
    }
}

/// A compass ring: the lit arc is the direction to look, the number is how far above the horizon.
struct LookGauge: View {
    let bearing: Double
    let elevation: Double
    /// When set, the top of the ring is straight ahead rather than north.
    var facing: Double? = nil

    private var label: String {
        facing.map { Geo.relative(bearing, facing: $0) } ?? "Look \(Geo.compass(bearing))"
    }

    var body: some View {
        let bearing = (self.bearing - (facing ?? 0) + 360).truncatingRemainder(dividingBy: 360)
        ZStack {
            Canvas { context, size in
                let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2
                let count = 72
                let nearest = Int((bearing / 5).rounded()) % count
                for i in 0..<count {
                    let angle = Double(i) * 5
                    let delta = abs((angle - bearing + 540).truncatingRemainder(dividingBy: 360) - 180)
                    let isNeedle = i == nearest
                    let length: CGFloat = isNeedle ? 13 : (i % 6 == 0 ? 8 : 5)
                    let opacity = isNeedle ? 1 : max(0.13, 0.85 - delta / 55)
                    let radians = (angle - 90) * .pi / 180
                    let direction = CGPoint(x: cos(radians), y: sin(radians))
                    var tick = Path()
                    tick.move(to: CGPoint(x: centre.x + direction.x * outer, y: centre.y + direction.y * outer))
                    tick.addLine(to: CGPoint(x: centre.x + direction.x * (outer - length), y: centre.y + direction.y * (outer - length)))
                    context.stroke(tick, with: .color(isNeedle ? Theme.amber : .white.opacity(opacity)),
                                   style: StrokeStyle(lineWidth: isNeedle ? 2 : 1, lineCap: .round))
                }
            }
            VStack(spacing: 6) {
                DotText("\(Int(elevation.rounded()))°", cell: 3)
                Text(label).caption(.white.opacity(0.75))
            }
            .offset(y: 3)
        }
        .help("\(label) (\(Geo.compass(self.bearing))), about \(Int(elevation.rounded()))° above the horizon")
    }
}

/// Stands in for the route on aircraft that don't fly one: what it's for, what it is, where it's registered.
private struct AirframeStrip: View {
    let aircraft: Aircraft
    let info: AircraftInfo?

    var body: some View {
        let model = [info?.manufacturer, info?.model ?? aircraft.typeName].compactMap { $0 }.joined(separator: " ")
        let details = [aircraft.registration, info?.country].compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 12) {
            if let photo = info?.photo {
                AsyncImage(url: photo) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.white.opacity(0.06)
                }
                .frame(width: 64, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 5) {
                if let role = aircraft.role { Text(role).caption(Theme.amber) }
                Text(model.isEmpty ? "Unknown type" : model)
                    .font(.system(size: 13, weight: .regular))
                    .lineLimit(1)
                if !details.isEmpty {
                    Text(details).font(.system(size: 11, weight: .light)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }
}

struct RouteStrip: View {
    let route: FlightRoute
    let progress: Double

    var body: some View {
        HStack(spacing: 12) {
            endpoint(code: route.origin.iata, city: route.origin.city, alignment: .leading)
            GeometryReader { geo in
                let p = min(max(progress, 0.06), 0.94)
                let x = geo.size.width * p
                let y = geo.size.height / 2
                ZStack {
                    Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: geo.size.width, y: y)) }
                        .stroke(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 5]))
                    Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: x, y: y)) }
                        .stroke(LinearGradient(colors: [Theme.violet.opacity(0.2), Theme.violet], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    Image(systemName: "airplane")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .position(x: x + 3, y: y)
                }
            }
            .frame(height: 30)
            endpoint(code: route.destination.iata, city: route.destination.city, alignment: .trailing)
        }
    }

    private func endpoint(code: String, city: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            DotText(code, cell: 2.6)
            Text(city)
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .frame(width: 78, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}

/// The airline's logo from the bundled set, keyed by its three-letter designator.
/// Draws nothing for airlines we don't ship a logo for.
struct AirlineLogo: View {
    let code: String?
    var size: CGFloat = 16   // height: half the callsign's. Width follows the logo, up to 8x.

    var body: some View {
        if let code, let image = AirlineLogo.image(for: code) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: size * 8, maxHeight: size, alignment: .leading)
                .fixedSize()
        }
    }

    static func has(_ code: String?) -> Bool { code.flatMap(image(for:)) != nil }

    private static var cache: [String: NSImage?] = [:]

    private static func image(for code: String) -> NSImage? {
        if let cached = cache[code] { return cached }
        let image = Bundle.main.url(forResource: code, withExtension: "png", subdirectory: "Logos")
            .flatMap(NSImage.init(contentsOf:))
        cache[code] = image
        return image
    }
}
