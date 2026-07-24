//
//  ShareProgramView.swift
//  fit numbers
//
//  Shows a program's share code as copyable text and a QR image.
//

import SwiftUI

struct ShareProgramView: View {
    let program: Program
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var code: String { program.shareCode }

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

                    if let qr = QRCode.image(from: code) {
                        qr
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 240, maxHeight: 240)
                            .padding(DS.l)
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: DS.corner, style: .continuous))
                            .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                            .accessibilityLabel("QR code for this program")
                    }

                    Text(code)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                        .padding(DS.m)
                        .frame(maxWidth: .infinity)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: DS.corner))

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
}
