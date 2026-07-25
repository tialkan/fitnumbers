//
//  SettingsView.swift
//  fit numbers
//
//  About, data credits/licenses (attribution is required by the source data
//  license) and the privacy statement.
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.catalog) private var catalog
    @Environment(\.dismiss) private var dismiss
    @State private var attributions: [String] = []
    @State private var exerciseCount = 0

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("About") {
                    LabeledContent("App", value: "Fit Numbers")
                    LabeledContent("Version", value: appVersion)
                    LabeledContent("Exercises", value: exerciseCount.formatted()).dsNumeric()
                }

                Section {
                    Text("Fit Numbers works entirely on your device. It has no account, no server, no ads and no internet connection. Nothing you create is uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("The camera is used only to read a program QR code, and only while that screen is open. No image is stored or sent anywhere.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Privacy").dsSectionHeader()
                } footer: {
                    Text("No data is collected. Programs and notes are stored only on this device.")
                }
                .glassListSection()

                Section {
                    Text("The exercise catalog is compiled from open exercise databases. These sources require attribution and permit non-commercial use, which is why Fit Numbers is free and ad-free. Each exercise shows its own source on its detail screen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(attributions, id: \.self) { line in
                        Text(line).font(.footnote)
                    }
                } header: {
                    Text("Data sources & licenses")
                }
            }
            .task {
                attributions = await catalog?.distinctAttributions() ?? []
                exerciseCount = await catalog?.exerciseCount() ?? 0
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
            .inlineNavTitle()
            .appSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .buttonStyle(.glassProminent)
                }
            }
        }
    }
}
