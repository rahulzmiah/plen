import CoreLocation

enum Geo {
    static let earthRadius = 6_371_000.0

    /// Great-circle distance in metres.
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let dLat = (b.latitude - a.latitude).radians
        let dLon = (b.longitude - a.longitude).radians
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude.radians) * cos(b.latitude.radians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, degrees clockwise from north, 0..<360.
    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let dLon = (b.longitude - a.longitude).radians
        let y = sin(dLon) * cos(b.latitude.radians)
        let x = cos(a.latitude.radians) * sin(b.latitude.radians)
            - sin(a.latitude.radians) * cos(b.latitude.radians) * cos(dLon)
        return (atan2(y, x).degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    static func destination(from a: CLLocationCoordinate2D, bearing: Double, metres: Double) -> CLLocationCoordinate2D {
        let d = metres / earthRadius
        let b = bearing.radians
        let lat1 = a.latitude.radians
        let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b))
        let lon2 = a.longitude.radians + atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
        return CLLocationCoordinate2D(latitude: lat2.degrees, longitude: lon2.degrees)
    }

    /// A pie slice centred on `a`, `width` degrees wide and pointing along `bearing`.
    static func sector(from a: CLLocationCoordinate2D, bearing: Double, width: Double, metres: Double) -> [CLLocationCoordinate2D] {
        let steps = 24
        return [a] + (0...steps).map {
            destination(from: a, bearing: bearing - width / 2 + width * Double($0) / Double(steps), metres: metres)
        }
    }

    /// Where a bearing lies relative to the way you're facing.
    static func relative(_ bearing: Double, facing: Double) -> String {
        let names = ["Ahead", "Front right", "Right", "Back right", "Behind", "Back left", "Left", "Front left"]
        let turn = (bearing - facing + 720).truncatingRemainder(dividingBy: 360)
        return names[Int((turn + 22.5) / 45) % 8]
    }

    static func compass(_ bearing: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return names[Int((bearing + 22.5) / 45) % 8]
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
