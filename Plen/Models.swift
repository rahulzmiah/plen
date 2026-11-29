import CoreLocation

struct Aircraft: Identifiable {
    let id: String              // ICAO 24-bit hex
    var callsign: String
    var registration: String?
    var type: String?
    var altitudeFt: Double
    var speedKt: Double?
    var track: Double?
    var verticalRate: Double?   // ft/min
    var coordinate: CLLocationCoordinate2D
    var positionTime: Date      // when the position was actually valid

    var displayName: String { callsign.isEmpty ? (registration ?? id.uppercased()) : callsign }

    /// The three-letter airline designator that prefixes airline callsigns (BAW in BAW56EC).
    /// Registrations used as callsigns (GXUMA) have no digits after the third letter, so they yield nil.
    var airlineCode: String? {
        let prefix = callsign.prefix(3)
        guard prefix.count == 3, prefix.allSatisfy(\.isLetter),
              callsign.dropFirst(3).first?.isNumber == true else { return nil }
        return String(prefix)
    }

    var typeName: String? {
        guard let type else { return nil }
        return Aircraft.typeNames[type] ?? type
    }

    /// Position dead-reckoned forward from the last report so markers glide between polls.
    func position(at now: Date) -> CLLocationCoordinate2D {
        guard let speedKt, let track else { return coordinate }
        let dt = min(max(now.timeIntervalSince(positionTime), 0), 20)
        return Geo.destination(from: coordinate, bearing: track, metres: speedKt * 0.514444 * dt)
    }

    static let typeNames: [String: String] = [
        "A20N": "A320neo", "A21N": "A321neo", "A19N": "A319neo", "A319": "A319", "A320": "A320", "A321": "A321",
        "A332": "A330-200", "A333": "A330-300", "A339": "A330neo", "A359": "A350-900", "A35K": "A350-1000",
        "A388": "A380", "B38M": "737 MAX 8", "B39M": "737 MAX 9", "B737": "737-700", "B738": "737-800",
        "B739": "737-900", "B744": "747-400", "B748": "747-8", "B752": "757-200", "B763": "767-300",
        "B772": "777-200", "B77L": "777-200LR", "B77W": "777-300ER", "B788": "787-8", "B789": "787-9",
        "B78X": "787-10", "BCS1": "A220-100", "BCS3": "A220-300", "E170": "E170", "E75L": "E175",
        "E190": "E190", "E195": "E195", "E290": "E190-E2", "E295": "E195-E2", "AT76": "ATR 72", "DH8D": "Dash 8",
    ]
}

/// Geometry of an aircraft as seen from home.
struct Sighting {
    let distanceKm: Double
    let bearing: Double      // degrees from north, where to look
    let elevation: Double    // degrees above the horizon

    init(home: CLLocationCoordinate2D, position: CLLocationCoordinate2D, altitudeFt: Double) {
        let metres = Geo.distance(home, position)
        distanceKm = metres / 1000
        bearing = Geo.bearing(from: home, to: position)
        elevation = max(0, atan2(altitudeFt * 0.3048, max(metres, 1)).degrees)
    }
}

struct Airport {
    let iata: String
    let city: String
    let coordinate: CLLocationCoordinate2D
}

struct FlightRoute {
    let airline: String?
    let origin: Airport
    let destination: Airport

    /// 0...1, how far along the great circle the aircraft is.
    func progress(at position: CLLocationCoordinate2D) -> Double {
        let done = Geo.distance(origin.coordinate, position)
        let left = Geo.distance(position, destination.coordinate)
        guard done + left > 0 else { return 0 }
        return done / (done + left)
    }
}

// MARK: - Wire formats

struct ADSBResponse: Decodable {
    let ac: [Raw]?

    struct Raw: Decodable {
        let hex: String
        let flight: String?
        let r: String?
        let t: String?
        let alt_baro: Altitude?
        let alt_geom: Double?
        let gs: Double?
        let track: Double?
        let baro_rate: Double?
        let geom_rate: Double?
        let lat: Double?
        let lon: Double?
        let seen_pos: Double?
    }

    /// `alt_baro` is a number of feet, or the string "ground".
    enum Altitude: Decodable {
        case feet(Double), ground
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let v = try? c.decode(Double.self) { self = .feet(v) } else { self = .ground }
        }
    }
}

struct RouteResponse: Decodable {
    let response: Body
    struct Body: Decodable { let flightroute: Route }
    struct Route: Decodable {
        let airline: Airline?
        let origin: Port
        let destination: Port
    }
    struct Airline: Decodable { let name: String? }
    struct Port: Decodable {
        let iata_code: String
        let municipality: String?
        let latitude: Double
        let longitude: Double
        var airport: Airport {
            Airport(iata: iata_code, city: municipality ?? "",
                    coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        }
    }
}
