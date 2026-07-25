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

    /// Re-opens Google's consent form so the user can change their mind. On
    /// platforms without the ad SDK there is nothing to show.
    private func showPrivacyOptions() async {
        #if os(iOS)
        await AdConsent.shared.presentPrivacyOptions()
        #endif
    }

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
                    LabeledContent("Exercises", value: "2,225").dsNumeric()
                }

                Section {
                    Text("Your programs, blocks and notes stay on this device. Fit Numbers has no account and no server of its own, and nothing you create is uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("The app is free because it shows a banner ad. Ads are served by Google, which contacts its own servers and receives device and ad-interaction data. You can change your ad-personalisation choice at any time below.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Ad privacy choices") { Task { await showPrivacyOptions() } }
                        .font(.footnote)
                } header: {
                    Text("Privacy").dsSectionHeader()
                } footer: {
                    Text("Nothing you build is shared. The advertising SDK is the only part of the app that uses the network.")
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
            .task { attributions = await catalog?.distinctAttributions() ?? [] }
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
