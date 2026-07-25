//
//  ShareProgramView.swift
//  fit numbers
//
//  The other half of importing: this is the screen the other person points
//  their camera at, so the QR code is the whole point and gets the space to
//  prove it. The text code stays underneath for anyone who would rather send
//  it in a message.
//

import SwiftUI

struct ShareProgramView: View {
    let program: Program
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    /// `nil` when the program is bigger than a code can carry;
    /// `capacityProblem` then says why.
    private var code: String? { try? program.shareCode }

    private var capacityProblem: ShareCapacityError? {
        ShareCodec.capacityError(in: SharedProgram(from: program))
    }

    private var blockCount: Int { program.blocks.count }
    private var exerciseCount: Int { program.blocks.reduce(0) { $0 + $1.items.count } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.xl) {
                    header

                    if let code {
                        codeSection(code)
                    } else {
                        tooLargeSection
                    }
                }
                .padding(DS.l)
            }
            .navigationTitle("Share")
            .inlineNavTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .appSurface()
        }
    }

    private var header: some View {
        VStack(spacing: DS.m) {
            Text(program.name)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)

            HStack(spacing: DS.xl) {
                stat(blockCount, blockCount == 1 ? "block" : "blocks")
                stat(exerciseCount, exerciseCount == 1 ? "exercise" : "exercises")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ value: Int, _ caption: String) -> some View {
        VStack(spacing: 0) {
            Text("\(value)")
                .font(.system(size: 34, weight: .semibold))
                .dsNumeric()
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func codeSection(_ code: String) -> some View {
        if let qr = QRCode.image(from: code) {
            // The code stays on white whatever the appearance — inverting a QR
            // in dark mode is the classic way to make it unscannable.
            qr
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 260, maxHeight: 260)
                .padding(DS.l)
                .background(.white, in: .rect(cornerRadius: DS.cardCorner))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.cardCorner)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                }
                .accessibilityLabel("QR code for this program")

            Text("Have them open Import and point their camera here.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }

        VStack(spacing: DS.m) {
            Text(code)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Button {
                Clipboard.copy(code)
                withAnimation(.snappy) { copied = true }
            } label: {
                Label(copied ? "Copied" : "Copy code",
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(DS.l)
        .glassCard()

        Text("Notes stay on your device and aren't shared.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private var tooLargeSection: some View {
        VStack(spacing: DS.m) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36, weight: .light))
                .accessibilityHidden(true)

            Text("Too big to share as a code")
                .font(.headline)

            Text(capacityProblem?.message
                 ?? "This program is larger than a share code can carry.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Text("Split it into smaller programs and share those separately.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(DS.xl)
        .frame(maxWidth: .infinity)
        .glassCard()
    }
}
