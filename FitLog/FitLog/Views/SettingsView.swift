import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @AppStorage(UserDefaultsKeys.appearance) private var appearance = "system"
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var bodyweightText: String = ""
    @State private var barWeightText: String = ""
    @State private var exportData: Data? = nil
    @State private var showShareSheet = false
    @State private var showImportPicker = false
    @State private var importError: String? = nil
    @State private var showImportError = false
    @State private var importSuccess = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    displaySection
                    profileSection
                    dataSection
                }
                .padding()
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { saveBodyweight(); saveBarWeight(); dismiss() }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let data = exportData, let url = writeExportFile(data: data) {
                    ShareSheet(url: url)
                }
            }
            .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.json]) { result in
                handleImport(result: result)
            }
            .alert("Import Failed", isPresented: $showImportError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "Unknown error")
            }
            .alert("Import Successful", isPresented: $importSuccess) {
                Button("OK", role: .cancel) {}
            }
            .onAppear { loadBodyweight(); loadBarWeight() }
        }
    }

    // MARK: - Sections

    private var displaySection: some View {
        settingsCard(header: "Display") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Weight Unit")
                    .font(.subheadline)
                Picker("Weight Unit", selection: $displayUnit) {
                    Text("lbs").tag("lbs")
                    Text("kg").tag("kg")
                }
                .pickerStyle(.segmented)
            }
            .padding()

            Divider().padding(.leading)

            VStack(alignment: .leading, spacing: 8) {
                Text("Appearance")
                    .font(.subheadline)
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }
            .padding()
        }
    }

    private var profileSection: some View {
        settingsCard(header: "Profile") {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Body Weight")
                        .font(.subheadline)
                    Text("Snapshotted into new sessions")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("Optional", text: $bodyweightText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text(displayUnit)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()

            Divider().padding(.leading)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bar Weight")
                        .font(.subheadline)
                    Text("Per-side plate hints on barbell lifts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("20.41", text: $barWeightText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text(displayUnit)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    private var dataSection: some View {
        settingsCard(header: "Data") {
            Button(action: exportWorkouts) {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.blue)
                    Text("Export Workout Data")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading)

            Button(action: { showImportPicker = true }) {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                        .foregroundStyle(.blue)
                    Text("Import Workout Data")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Card layout helper

    private func settingsCard<Content: View>(
        header: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(header)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 0) {
                content()
            }
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Data helpers (logic unchanged)

    private func loadBodyweight() {
        if let kg = UserDefaults.standard.object(forKey: UserDefaultsKeys.defaultBodyweightKg) as? Double, kg > 0 {
            let display = UnitConversion.toDisplay(kg, unit: displayUnit)
            bodyweightText = display == display.rounded() ? "\(Int(display))" : "\(display)"
        }
    }

    private func saveBodyweight() {
        if let display = Double(bodyweightText), display > 0 {
            let kg = UnitConversion.fromDisplay(display, unit: displayUnit)
            UserDefaults.standard.set(kg, forKey: UserDefaultsKeys.defaultBodyweightKg)
        } else if bodyweightText.isEmpty {
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.defaultBodyweightKg)
        }
    }

    private func loadBarWeight() {
        let kg = (UserDefaults.standard.object(forKey: UserDefaultsKeys.barWeightKg) as? Double)
            ?? UserDefaultsKeys.defaultBarWeightKg
        let display = UnitConversion.toDisplay(kg, unit: displayUnit)
        barWeightText = UnitConversion.formatValue(display)
    }

    private func saveBarWeight() {
        if let display = Double(barWeightText), display > 0 {
            let kg = UnitConversion.fromDisplay(display, unit: displayUnit)
            UserDefaults.standard.set(kg, forKey: UserDefaultsKeys.barWeightKg)
        }
    }

    private func exportWorkouts() {
        let service = BackupService(context: modelContext)
        guard let data = try? service.export() else { return }
        exportData = data
        showShareSheet = true
    }

    private func writeExportFile(data: Data) -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let filename = "fitlog-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? data.write(to: url)
        return url
    }

    private func handleImport(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                let data = try Data(contentsOf: url)
                let service = BackupService(context: modelContext)
                try service.importData(from: data)
                importSuccess = true
            } catch {
                importError = error.localizedDescription
                showImportError = true
            }
        case .failure(let error):
            importError = error.localizedDescription
            showImportError = true
        }
    }
}

// MARK: - ShareSheet

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
