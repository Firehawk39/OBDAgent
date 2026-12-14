import SwiftUI
import CoreLocation
import CarOBDCore

struct MainTabsView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showConnectionSheet = false

    var body: some View {
        TabView {
            TripsTabView()
                .tabItem {
                    Label("Trips", systemImage: "map.fill")
                }

            FuelTabView()
                .tabItem {
                    Label("Fuel", systemImage: "fuelpump.fill")
                }

            VehicleTabView(showConnectionSheet: $showConnectionSheet)
                .tabItem {
                    Label("Vehicle", systemImage: "car.fill")
                }
        }
        .sheet(isPresented: $showConnectionSheet) {
            AdapterQuickSheet()
        }
    }
}
