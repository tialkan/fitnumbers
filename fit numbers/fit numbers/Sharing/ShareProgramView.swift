//
//  ShareProgramView.swift
//  fit numbers
//
//  Shows a program's share code as copyable text and a QR image, or explains
//  why the program is too big for one.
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

    private var summary: String {
        let blocks = program.blocks.count
        let exercises = program.blocks.reduce(0) { $0 + $1.items.count }
        let b = blocks == 1 ? "1 block" : "\(blocks) blocks"
        let e = exercises == 1 ? "1 exercise" : "\(exercises) exercises"
        return "\(b) · \(e)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.xl) {
                    // Summary header
                    VStack(spacing: DS.xs) {
                        Text(program.name)
                            .font(.title2.weight(.semibold))
                            .multilineTextAlignment(.center)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, DS.s)

                    if let code {
                        codeSection(code)
                    } else {
                        tooLargeSection
                    }
                }
                .padding()
            }
            .navigationTitle("Share \(program.name)")
            .inlineNavTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func codeSection(_ code: String) -> some View {
        if let qr = QRCode.image(from: code) {
            qr
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .padding(DS.l)
                .background(.white)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardCorner, style: .continuous))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                .accessibilityLabel("QR code for this program")
        }

        Text(code)
            .font(.system(.footnote, design: .monospaced))
            .textSelection(.enabled)
            .multilineTextAlignment(.center)
            .padding(DS.m)
            .frame(maxWidth: .infinity)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: DS.cardCorner))

        Button {
            Clipboard.copy(code)
            withAnimation { copied = true }
        } label: {
            Label(copied ? "Copied" : "Copy code",
                  systemImage: copied ? "checkmark" : "doc.on.doc")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)

        Text("Send this code by message. The other person pastes it into Fit Numbers to rebuild the program. Notes stay on your device and aren't shared.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private var tooLargeSection: some View {
        VStack(spacing: DS.m) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36))
                .foregroundStyle(.orange)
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
        .padding(DS.l)
        .frame(maxWidth: .infinity)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: DS.cardCorner))
    }
}
