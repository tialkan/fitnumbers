//
//  StoreFailureView.swift
//  fit numbers
//
//  Shown when the program store can't be opened. Explains what happened, lets
//  the user retry, and — when a throwaway store is available — lets them carry
//  on in a session that saves nothing, clearly labelled as such.
//

import SwiftUI

struct StoreFailureView: View {
    let error: Error
    let onRetry: () -> Void
    /// Non-nil when a temporary in-memory store is available as a fallback.
    let onContinueWithoutSaving: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(spacing: DS.xl) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 44))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(spacing: DS.s) {
                    Text("Your programs couldn't be opened")
                        .font(.title2.weight(.semibold))
                    Text("Fit Numbers couldn't open the file it keeps your programs in. This usually means the device is out of storage, or that file was damaged. Your programs haven't been deleted — freeing up space and trying again is the first thing to do.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: DS.m) {
                    Button("Try Again", action: onRetry)
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)

                    if let onContinueWithoutSaving {
                        Button("Continue Without Saving", action: onContinueWithoutSaving)
                            .buttonStyle(.glass)
                        Text("You can look around and try things out, but nothing you change will be kept.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }

                DisclosureGroup("Technical details") {
                    Text(String(describing: error))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, DS.s)
                }
                .font(.footnote)
            }
            .frame(maxWidth: 420)
            .padding(DS.xl)
            .frame(maxWidth: .infinity)
        }
        .appSurface()
    }
}
