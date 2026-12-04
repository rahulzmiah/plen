import CoreLocation
import ServiceManagement
import SwiftUI

struct SettingsMenu: View {
    @Environment(FlightStore.self) private var store
    let mapCentre: CLLocationCoordinate2D?
    let mapHeading: Double
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var store = store
        @Bindable var updater = Updater.shared
        Menu {
            Picker("Radius", selection: $store.radiusKm) {
                ForEach(FlightStore.radiusOptions, id: \.self) { Text("\(Int($0)) km").tag($0) }
            }
            Divider()
            Button("Set Home to Map Centre") {
                if let mapCentre { store.setHome(mapCentre, source: .manual) }
            }
            .disabled(mapCentre == nil)
            Button("Use My Location") { store.useCurrentLocation() }
            Divider()
            Picker("I'm Facing", selection: $store.facing) {
                Text("North Up (Off)").tag(Double?.none)
                Divider()
                ForEach(Array(["North", "North-East", "East", "South-East", "South", "South-West", "West", "North-West"].enumerated()), id: \.offset) { i, name in
                    Text(name).tag(Double?.some(Double(i) * 45))
                }
                if let facing = store.facing, facing.truncatingRemainder(dividingBy: 45) != 0 {
                    Text("Custom (\(Int(facing.rounded()))°)").tag(Double?.some(facing))
                }
            }
            Button("Set Facing to Current Map Rotation") { store.facing = mapHeading.rounded() }
            Divider()
            Toggle("Launch at Login", isOn: $launchAtLogin)
            Divider()
            Toggle("Update Automatically", isOn: $updater.automatic)
            Button(updater.menuTitle) { updater.act() }.disabled(updater.busy)
            Divider()
            Button("Quit Plen") { NSApplication.shared.terminate(nil) }
        } label: {
            GlassIcon(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onChange(of: launchAtLogin) { _, enabled in
            do {
                if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }
}
