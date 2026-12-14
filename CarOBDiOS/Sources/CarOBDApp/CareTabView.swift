import SwiftUI
import CarOBDCore

struct CareTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var mode = 0 // 0=Programmed, 1=Completed
    @State private var searchText = ""
    @State private var showAddKit = false
    
    private var filteredItems: [MaintenanceItem] {
        vm.maintenanceItems.filter { item in
            (mode == 0 ? !item.isCompleted : item.isCompleted) &&
            (searchText.isEmpty || item.title.localizedCaseInsensitiveContains(searchText))
        }
    }
    
    var body: some View {
        let odo = vm.effectiveOdometerKm
        let scheduled = vm.maintenanceItems.filter { !$0.isCompleted }
        let overdue = scheduled.filter { $0.isOverdue(currentOdometerKm: odo) }
        let completed = vm.maintenanceItems.filter { $0.isCompleted }
        let oilThisYear = completed.filter {
            $0.title.localizedCaseInsensitiveContains("Oil") &&
            Calendar.current.isDate($0.completedDate ?? Date.distantPast, equalTo: Date(), toGranularity: .year)
        }.count
        
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 10) {
                TextField("Search maintenance...", text: $searchText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(CSTheme.surface)
                    .cornerRadius(12)
                    .foregroundColor(CSTheme.textPrimary)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CSTheme.border, lineWidth: 1))
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                
                Picker("Mode", selection: $mode) {
                    Text("Programmed").tag(0)
                    Text("Completed").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                
                ScrollView {
                    VStack(spacing: 12) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            careKPICard(icon: "calendar", title: "Scheduled", count: scheduled.count, sub: "Odometer: \(Int(odo)) km")
                            careKPICard(icon: "exclamationmark.circle", title: "Overdue", count: overdue.count, sub: overdue.isEmpty ? "No overdue services" : "Attention needed")
                            careKPICard(icon: "checkmark.circle", title: "Completed", count: completed.count, sub: "Logged services")
                            careKPICard(icon: "drop.fill", title: "Oil Changes This Year", count: oilThisYear, sub: "i20 1.0 T-GDI")
                        }
                        
                        if filteredItems.isEmpty {
                            Text(mode == 0 ? "No scheduled services." : "No completed services logged yet.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(24)
                                .frame(maxWidth: .infinity)
                                .csCard()
                        } else {
                            ForEach(filteredItems) { item in
                                careItemCard(item, currentOdo: odo)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("Care")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddKit = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(CSTheme.amber)
                }
            }
        }
        .sheet(isPresented: $showAddKit) {
            SelectServiceKitSheet()
        }
    private func careKPICard(icon: String, title: String, count: Int, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(CSTheme.textFont(size: 14, weight: .semibold))
                    .foregroundColor(CSTheme.amber)
                    .frame(width: 28, height: 28)
                    .background(CSTheme.amberSoft)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(1)
                    Text("\(count)")
                        .font(CSTheme.headFont(size: 18, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                }
                Spacer()
            }
            Text(sub)
                .font(CSTheme.textFont(size: 10.5, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(11)
        .csCard()
    }
    
    private func careItemCard(_ item: MaintenanceItem, currentOdo: Double) -> some View {
        let remKm = item.remainingKm(currentOdometerKm: currentOdo)
        let ratio = item.progressRatio(currentOdometerKm: currentOdo)
        let overdue = item.isOverdue(currentOdometerKm: currentOdo)
        
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(CSTheme.textFont(size: 14, weight: .regular))
                    .foregroundColor(CSTheme.amber)
                    .frame(width: 32, height: 32)
                    .background(CSTheme.amberSoft)
                    .clipShape(Circle())
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(CSTheme.textFont(size: 15, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text(item.vehicleName)
                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    if item.isCompleted {
                        Text("DONE")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.connectGreen)
                    } else {
                        Text(String(format: "%.0f km", remKm))
                            .font(CSTheme.headFont(size: 14, weight: .bold))
                            .foregroundColor(overdue ? CSTheme.disconnectRed : CSTheme.textPrimary)
                        Text(String(format: "%.0f km due", item.nextDueOdometerKm))
                            .font(CSTheme.textFont(size: 10.5, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                }
            }
            
            if !item.subTasks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.subTasks, id: \.self) { task in
                            Text(task)
                                .font(CSTheme.textFont(size: 10.5, weight: .medium))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)
                        }
                    }
                }
            }
            
            if !item.isCompleted {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(CSTheme.textPrimary.opacity(0.08))
                        Capsule()
                            .fill(overdue ? CSTheme.disconnectRed : CSTheme.amber)
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 8)
            }
            
            HStack {
                if !item.isCompleted {
                    Button("Mark Completed") {
                        vm.completeMaintenanceItem(id: item.id, odometerKm: currentOdo)
                    }
                    .font(CSTheme.textFont(size: 12, weight: .bold))
                    .foregroundColor(CSTheme.amber)
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    vm.deleteMaintenanceItem(id: item.id)
                }
                .font(CSTheme.textFont(size: 12, weight: .bold))
                .foregroundColor(CSTheme.disconnectRed)
            }
        }
        .padding(12)
        .csCard()
    }
}

    }

