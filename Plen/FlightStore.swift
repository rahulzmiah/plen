import AppKit
import CoreLocation
import Observation
import SwiftUI

@MainActor
@Observable
final class FlightStore {
    static let shared = FlightStore()
    static let radiusOptions: [Double] = [5, 10, 20, 40]

    enum HomeSource: String { case fallback, located, manual }

    private(set) var aircraft: [Aircraft] = []           // sorted nearest first
    private(set) var trails: [String: [CLLocationCoordinate2D]] = [:]
    private(set) var routes: [String: FlightRoute] = [:]
    /// Registration records, keyed by ICAO hex. Fetched for helicopters and other special-role aircraft, which rarely have a route to show.
    private(set) var info: [String: AircraftInfo] = [:]
    private(set) var lastUpdated: Date?
    private(set) var errorMessage: String?
    private(set) var home: CLLocationCoordinate2D
    private(set) var homeSource: HomeSource
    /// Bumped whenever home or radius changes so the map can re-frame.
    private(set) var frameVersion = 0

    /// The compass heading you face at your desk. When set, the map and the look gauge turn so that
    /// "up" is straight ahead, and a plane drawn on the right really is out of the window on your right.
    /// A Mac has no compass, so this is set by hand. Nil means north-up.
    var facing: Double? {
        didSet {
            UserDefaults.standard.set(facing, forKey: "facing")
            frameVersion += 1
        }
    }

    var pinnedID: String?
    var panelOpen = false { didSet { if panelOpen { fetchNow() } } }
    var radiusKm: Double {
        didSet {
            UserDefaults.standard.set(radiusKm, forKey: "radiusKm")
            frameVersion += 1
            fetchNow()
        }
    }

    private var routeLookups: Set<String> = []
    private var infoLookups: Set<String> = []
    private var nextFetch = Date.distantPast
    private var loop: Task<Void, Never>?
    /// The loop's current wait. Cancelling it makes the loop look again straight away.
    private var nap: Task<Void, Never>?
    /// True while the displays are asleep or the screen is locked: nobody can see the menu bar, so don't poll.
    private var screensAsleep = false
    private let location = LocationProvider()
    private var observers: [NSObjectProtocol] = []
    private var wakeRelocate: Task<Void, Never>?
    /// Keeps App Nap from stalling the poll timer while the app has no visible window,
    /// which would leave a stale callsign in the menu bar.
    private var activity: NSObjectProtocol?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        return URLSession(configuration: config)
    }()

    private init() {
        let d = UserDefaults.standard
        radiusKm = d.object(forKey: "radiusKm") as? Double ?? 10
        facing = d.object(forKey: "facing") as? Double
        if let lat = d.object(forKey: "homeLat") as? Double, let lon = d.object(forKey: "homeLon") as? Double {
            home = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            homeSource = HomeSource(rawValue: d.string(forKey: "homeSource") ?? "") ?? .located
        } else {
            // Between the Heathrow and Gatwick approaches, until we know better.
            home = CLLocationCoordinate2D(latitude: 51.33, longitude: -0.27)
            homeSource = .fallback
        }
    }

    /// The aircraft the detail card shows: the pinned one while it's in range, otherwise the nearest.
    var focus: Aircraft? {
        aircraft.first { $0.id == pinnedID } ?? aircraft.first
    }

    func sighting(of a: Aircraft, at now: Date = .now) -> Sighting {
        Sighting(home: home, position: a.position(at: now), altitudeFt: a.altitudeFt)
    }

    // MARK: Home

    func start() {
        location.onFix = { [weak self] coordinate in
            guard let self, self.homeSource != .manual else { return }
            // A repeat fix from the same spot shouldn't re-frame the map under the user.
            if self.homeSource == .located,
               CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                .distance(from: CLLocation(latitude: self.home.latitude, longitude: self.home.longitude)) < 100 {
                return
            }
            self.setHome(coordinate, source: .located)
        }
        if homeSource != .manual { location.request() }

        // A laptop may have been carried somewhere new while asleep, so look again on wake.
        observe(NSWorkspace.didWakeNotification) { $0.relocateAfterWake() }
        observe(NSWorkspace.screensDidSleepNotification) { $0.screensAsleep = true }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.screensAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification) { $0.screensAsleep = false; $0.fetchNow() }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { $0.screensAsleep = false; $0.fetchNow() }

        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Polling for aircraft overhead")

        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.screensAsleep, Date.now >= self.nextFetch {
                    self.nextFetch = Date.now.addingTimeInterval(self.panelOpen ? 5 : 30)
                    await self.refresh()
                }
                // Sleep until the next poll is due rather than checking on a short tick, and give the
                // system some slack so it can line the wake-up up with others.
                let wait = self.screensAsleep ? 3600 : max(self.nextFetch.timeIntervalSinceNow, 0.05)
                let nap = Task { _ = try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait / 10)) }
                self.nap = nap
                await nap.value
            }
        }
    }

    /// Poll as soon as possible, cutting short any wait in progress.
    private func fetchNow() {
        nextFetch = .distantPast
        nap?.cancel()
    }

    private func observe(_ name: Notification.Name, _ handler: @escaping (FlightStore) -> Void) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handler(self) } }
        })
    }

    /// Wi-Fi is often still reconnecting just after wake, and a fix needs it, so try a few times.
    private func relocateAfterWake() {
        guard homeSource != .manual else { return }
        fetchNow()
        wakeRelocate?.cancel()
        wakeRelocate = Task { [weak self] in
            for delay in [3, 20, 60] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.homeSource != .manual else { return }
                self.location.request()
            }
        }
    }

    func useCurrentLocation() {
        homeSource = .fallback  // let the next fix through
        location.request()
    }

    func setHome(_ coordinate: CLLocationCoordinate2D, source: HomeSource) {
        home = coordinate
        homeSource = source
        let d = UserDefaults.standard
        d.set(coordinate.latitude, forKey: "homeLat")
        d.set(coordinate.longitude, forKey: "homeLon")
        d.set(source.rawValue, forKey: "homeSource")
        frameVersion += 1
        fetchNow()
    }

    // MARK: Fetching

    private func refresh() async {
        // Query a ~1 km-rounded point with a little slack, then filter precisely here,
        // so the exact home coordinate never leaves the machine.
        let lat = (home.latitude * 100).rounded() / 100
        let lon = (home.longitude * 100).rounded() / 100
        let nm = Int(((radiusKm + 2) / 1.852).rounded(.up))
        guard let url = URL(string: "https://api.adsb.lol/v2/point/\(lat)/\(lon)/\(nm)") else { return }

        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let decoded = try JSONDecoder().decode(ADSBResponse.self, from: data)
            apply(decoded.ac ?? [], at: .now)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            errorMessage = "Can't reach the flight feed"
        }
    }

    private func apply(_ raw: [ADSBResponse.Raw], at now: Date) {
        let fresh: [Aircraft] = raw.compactMap { r in
            guard let lat = r.lat, let lon = r.lon, case .feet(let baro)? = r.alt_baro else { return nil }
            let age = r.seen_pos ?? 0
            guard age < 30 else { return nil }
            return Aircraft(
                id: r.hex,
                callsign: (r.flight ?? "").trimmingCharacters(in: .whitespaces),
                registration: r.r,
                type: r.t,
                altitudeFt: r.alt_geom ?? baro,
                speedKt: r.gs,
                track: r.track,
                verticalRate: r.baro_rate ?? r.geom_rate,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                positionTime: now.addingTimeInterval(-age),
                isHelicopter: r.category == "A7" || r.t.map(Aircraft.helicopterTypes.contains) == true,
                isMilitary: (r.dbFlags ?? 0) & 1 != 0
            )
        }
        let inRange = fresh
            .map { ($0, Geo.distance(home, $0.coordinate)) }
            .filter { $0.1 <= radiusKm * 1000 }
            .sorted { $0.1 < $1.1 }
            .map(\.0)

        var newTrails: [String: [CLLocationCoordinate2D]] = [:]
        for a in inRange {
            var trail = trails[a.id] ?? []
            if trail.last.map({ Geo.distance($0, a.coordinate) > 30 }) ?? true { trail.append(a.coordinate) }
            newTrails[a.id] = Array(trail.suffix(200))
        }
        trails = newTrails
        aircraft = inRange
        lastUpdated = now
        if let pinnedID, !inRange.contains(where: { $0.id == pinnedID }) { self.pinnedID = nil }

        for a in inRange where !a.callsign.isEmpty && !routeLookups.contains(a.callsign) {
            routeLookups.insert(a.callsign)
            Task { await lookupRoute(a.callsign) }
        }
        for a in inRange where (a.isHelicopter || a.role != nil) && !infoLookups.contains(a.id) {
            infoLookups.insert(a.id)
            Task { await lookupInfo(a.id) }
        }
    }

    private func lookupInfo(_ hex: String) async {
        guard let url = URL(string: "https://api.adsbdb.com/v0/aircraft/\(hex)") else { return }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let r = try? JSONDecoder().decode(AircraftInfoResponse.self, from: data).response.aircraft {
                info[hex] = AircraftInfo(manufacturer: r.manufacturer, model: r.type, owner: r.registered_owner,
                                         country: r.registered_owner_country_name,
                                         photo: r.url_photo_thumbnail.flatMap(URL.init(string:)))
            } else if status != 200 && status != 404 {
                infoLookups.remove(hex)
            }
        } catch {
            infoLookups.remove(hex)
        }
    }

    private func lookupRoute(_ callsign: String) async {
        guard let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(callsign)") else { return }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let r = try? JSONDecoder().decode(RouteResponse.self, from: data).response.flightroute {
                routes[callsign] = FlightRoute(airline: r.airline?.name, origin: r.origin.airport, destination: r.destination.airport)
            } else if status != 200 && status != 404 {
                routeLookups.remove(callsign)   // transient failure: try again next poll
            }
        } catch {
            routeLookups.remove(callsign)
        }
    }
}
