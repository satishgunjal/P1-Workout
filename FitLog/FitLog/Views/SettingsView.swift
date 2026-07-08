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
            Form {
                Section("Display") {
                    Picker("Weight Unit", selection: $displayUnit) {
                        Text("lbs").tag("lbs")
                        Text("kg").tag("kg")
                    }
                    .pickerStyle(.segmented)
                }

                Section("Body Weight") {
                    HStack {
                        TextField("Optional", text: $bodyweightText)
                            .keyboardType(.decimalPad)
                        Text(displayUnit)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    HStack {
                        Text("Bar Weight")
                        Spacer()
                        TextField("20.41", text: $barWeightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                        Text(displayUnit)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Plate Math")
                } footer: {
                    Text("Used for the per-side plate hint on barbell lifts. You always log the total bar weight.")
                }

                Section("Data") {
                    Button("Export Workout Data") {
                        exportWorkouts()
                    }

                    Button("Import Workout Data") {
                        showImportPicker = true
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { saveBodyweight(); saveBarWeight(); dismiss() }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let data = exportData,
                   let url = writeExportFile(data: data) {
                    ShareSheet(url: url)
                }
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.json]
            ) { result in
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

    // MARK: - Helpers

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
