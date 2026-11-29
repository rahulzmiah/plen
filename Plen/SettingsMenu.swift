import CoreLocation
import ServiceManagement
import SwiftUI

struct SettingsMenu: View {
    @Environment(FlightStore.self) private var store
    let mapCentre: CLLocationCoordinate2D?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var store = store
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
            Toggle("Launch at Login", isOn: $launchAtLogin)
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
