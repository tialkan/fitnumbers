//
//  SettingsView.swift
//  fit numbers
//
//  About, how the catalogue is put together, and what the ads mean for
//  privacy. The catalogue wording is read from the database's own metadata so
//  it travels with the data rather than drifting from it in app code.
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.catalog) private var catalog
    @Environment(\.dismiss) private var dismiss
    @State private var catalogNote = ""
    @State private var rightsNote = ""
    @State private var exerciseCount = 0

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    /// Re-opens Google's consent form so the user can change their mind, which
    /// GDPR requires wherever the form was shown in the first place.
    private func showPrivacyOptions() async {
        #if os(iOS)
        await AdConsent.shared.presentPrivacyOptions()
        #endif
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
                    Text("Your programs, blocks and notes stay on this device. Fit Numbers has no account and no server of its own, and nothing you create is uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("The camera is used only to read a program QR code, and only while that screen is open. No image is stored or sent anywhere.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("The app is free because it shows a banner ad. Ads are served by Google, which contacts its own servers and receives device and ad-interaction data.")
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
                    if !catalogNote.isEmpty {
                        Text(catalogNote).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !rightsNote.isEmpty {
                        Text(rightsNote).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Exercise catalogue").dsSectionHeader()
                }
                .glassListSection()
            }
            .task {
                exerciseCount = await catalog?.exerciseCount() ?? 0
                catalogNote = await catalog?.metadata("curation_note") ?? ""
                rightsNote = await catalog?.metadata("rights_note") ?? ""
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
