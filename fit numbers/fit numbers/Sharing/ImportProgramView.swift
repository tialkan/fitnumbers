//
//  ImportProgramView.swift
//  fit numbers
//
//  Bring in someone else's program. Scanning their QR code is the headline
//  route — they open Share, you point your camera at their screen — with a
//  photo picker for a screenshot they messaged you, and pasting the text code
//  as the fallback that always works.
//
//  Whichever route produced it, the code lands in `codeText` and is decoded by
//  exactly one path, so there is only one place that can get decoding wrong.
//

import SwiftUI
import SwiftData
import PhotosUI

struct ImportProgramView: View {
    private enum Route: String, CaseIterable, Identifiable {
        case scan, photo, paste

        var id: String { rawValue }
        var label: String {
            switch self {
            case .scan:  return "Scan"
            case .photo: return "Photo"
            case .paste: return "Paste"
            }
        }
        var icon: String {
            switch self {
            case .scan:  return "qrcode.viewfinder"
            case .photo: return "photo.on.rectangle"
            case .paste: return "doc.on.clipboard"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.catalog) private var catalog
    @Environment(\.dismiss) private var dismiss
    @Query private var existingPrograms: [Program]

    @State private var route: Route = .scan
    @State private var codeText = ""
    @State private var decoded: SharedProgram?
    @State private var errorMessage: String?
    @State private var resolved: [Int: CatalogExercise] = [:]
    @State private var pendingImport: SharedProgram?
    @State private var conflictingPrograms: [Program] = []
    @State private var showNameConflict = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoFailed = false
    #if os(iOS)
    @State private var cameraAccess = CameraAccess.current
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.l) {
                    routePicker

                    Group {
                        switch route {
                        case .scan:  scanPane
                        case .photo: photoPane
                        case .paste: pastePane
                        }
                    }

                    if let errorMessage {
                        noticeCard(errorMessage, icon: "exclamationmark.triangle")
                    }

                    if let decoded {
                        previewCard(decoded)
                    }
                }
                .padding(DS.l)
            }
            .navigationTitle("Import Program")
            .inlineNavTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { addProgram() }
                        .buttonStyle(.glassProminent)
                        .disabled(decoded == nil)
                }
            }
            .appSurface()
            .task(id: codeText) {
                // Debounced so a long pasted code isn't decoded and looked up
                // once per keystroke.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                await decodeCurrent()
            }
            .task(id: photoItem) { await loadPickedPhoto() }
            .confirmationDialog(
                "A program named “\(requestedName(for: pendingImport))” already exists.",
                isPresented: $showNameConflict,
                titleVisibility: .visible
            ) {
                Button("Replace Existing", role: .destructive) { replaceAndImport() }
                Button("Keep Both") { importKeepingBoth() }
                Button("Cancel", role: .cancel) { clearPendingImport() }
            } message: {
                Text("Choose whether to replace the existing program or save this one with a unique name.")
            }
        }
    }

    // MARK: - Route picker

    private var routePicker: some View {
        GlassEffectContainer(spacing: DS.s) {
            HStack(spacing: DS.s) {
                ForEach(Route.allCases) { option in
                    Button {
                        withAnimation(.snappy) { route = option }
                    } label: {
                        Label(option.label, systemImage: option.icon)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.m)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(route == option ? .primary : .secondary)
                    .glassEffect(
                        route == option ? .regular.interactive() : .clear,
                        in: .rect(cornerRadius: DS.rowCorner)
                    )
                    .accessibilityAddTraits(route == option ? [.isSelected] : [])
                }
            }
        }
    }

    // MARK: - Scan

    @ViewBuilder
    private var scanPane: some View {
        #if os(iOS)
        switch cameraAccess {
        case .authorised:
            viewfinder
        case .notDetermined:
            permissionCard(
                title: "Point your camera at their code",
                message: "Ask the other person to open Share on their program, then scan the QR code they show you.",
                action: "Allow Camera"
            ) {
                cameraAccess = await CameraAccess.request()
            }
        case .denied:
            noticeCard(
                "Camera access is off for Fit Numbers. Turn it on in Settings, or import from a photo instead.",
                icon: "video.slash"
            )
        case .unavailable:
            noticeCard(
                "This device has no camera available. Import from a photo or paste the code instead.",
                icon: "camera.metering.unknown"
            )
        }
        #else
        noticeCard("Scanning needs a camera. Paste the code instead.", icon: "desktopcomputer")
        #endif
    }

    #if os(iOS)
    private var viewfinder: some View {
        CameraScannerView { code in
            guard codeText != code else { return }
            codeText = code
        }
        .frame(height: 320)
        .clipShape(.rect(cornerRadius: DS.cardCorner))
        .overlay {
            RoundedRectangle(cornerRadius: DS.cardCorner)
                .strokeBorder(.white.opacity(0.35), lineWidth: 1)
        }
        .overlay(alignment: .bottom) {
            Text("Looking for a Fit Numbers code…")
                .glassPill()
                .padding(DS.m)
        }
        .accessibilityLabel("Camera viewfinder looking for a program QR code")
    }
    #endif

    // MARK: - Photo

    private var photoPane: some View {
        VStack(spacing: DS.m) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                VStack(spacing: DS.s) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 34, weight: .light))
                    Text("Choose a screenshot")
                        .font(.subheadline.weight(.medium))
                    Text("Pick the QR image someone sent you.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.xl)
            }
            .buttonStyle(.plain)
            .glassCard()

            if photoFailed {
                noticeCard("No Fit Numbers code found in that image.", icon: "questionmark.square.dashed")
            }
        }
    }

    private func loadPickedPhoto() async {
        guard let photoItem else { return }
        photoFailed = false
        guard let data = try? await photoItem.loadTransferable(type: Data.self),
              let found = await QRScanner.code(in: data) else {
            photoFailed = true
            return
        }
        codeText = found
    }

    // MARK: - Paste

    private var pastePane: some View {
        VStack(alignment: .leading, spacing: DS.m) {
            Text("Paste code").dsSectionHeader()
            TextField("FN1-…", text: $codeText, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .lineLimit(2...6)
                .textFieldStyle(.plain)

            Button {
                if let clipboard = Clipboard.contents { codeText = clipboard }
            } label: {
                Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    .font(.subheadline)
            }
            .buttonStyle(.glass)
        }
        .padding(DS.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    // MARK: - Preview

    private func previewCard(_ program: SharedProgram) -> some View {
        let unknown = unknownCount(program)
        return VStack(alignment: .leading, spacing: DS.m) {
            Text("Preview").dsSectionHeader()

            Text(program.name ?? "Imported Program")
                .font(.title3.weight(.semibold))

            HStack(spacing: DS.xl) {
                stat("\(program.blocks.count)", "blocks")
                stat("\(program.totalExercises)", "exercises")
            }

            if program.catalogVersion > CatalogInfo.version {
                inlineNote("This program uses a newer exercise catalog. Some exercises may appear as placeholders.")
            }
            if unknown > 0 {
                inlineNote("\(unknown) exercise\(unknown == 1 ? "" : "s") not in your catalog — they'll import as placeholders.")
            }

            Divider().opacity(0.4)

            ForEach(Array(program.blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: DS.xs) {
                    Text(blockHeader(block))
                        .font(.subheadline.weight(.semibold))
                    ForEach(Array(block.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: DS.s) {
                            Text(resolved[item.catalogExerciseId]?.name
                                 ?? "Unknown exercise (#\(item.catalogExerciseId))")
                                .font(.footnote)
                            Spacer(minLength: DS.s)
                            let summary = item.prescriptionSummary
                            if !summary.isEmpty {
                                Text(summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .dsNumeric()
                            }
                        }
                    }
                }
                .padding(.top, DS.xs)
            }
        }
        .padding(DS.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 30, weight: .semibold))
                .dsNumeric()
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func inlineNote(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func noticeCard(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(DS.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
    }

    private func permissionCard(title: String,
                                message: String,
                                action: String,
                                perform: @escaping () async -> Void) -> some View {
        VStack(spacing: DS.m) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 40, weight: .light))
            Text(title).font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action) { Task { await perform() } }
                .buttonStyle(.glassProminent)
        }
        .padding(DS.xl)
        .frame(maxWidth: .infinity)
        .glassCard()
    }

    private func blockHeader(_ block: SharedBlock) -> String {
        var title = block.label ?? "Block"
        if let wd = block.weekday, (0...6).contains(wd) {
            title += " · " + ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][wd]
        }
        return title
    }

    // MARK: - Decode & import

    private func decodeCurrent() async {
        let trimmed = codeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { decoded = nil; errorMessage = nil; return }
        do {
            let program = try ShareCodec.decode(trimmed)
            let ids = Array(Set(program.blocks.flatMap { $0.items.map(\.catalogExerciseId) }))
            let names = await catalog?.exercises(ids: ids) ?? [:]
            guard !Task.isCancelled else { return }
            decoded = program
            errorMessage = nil
            resolved = names
        } catch let e as ShareCodecError {
            decoded = nil
            errorMessage = e.message
        } catch {
            decoded = nil
            errorMessage = "The code couldn't be read."
        }
    }

    private func unknownCount(_ program: SharedProgram) -> Int {
        program.blocks.flatMap { $0.items }.filter { resolved[$0.catalogExerciseId] == nil }.count
    }

    private func addProgram() {
        guard let decoded else { return }
        let requested = requestedName(for: decoded)
        let matches = existingPrograms.filter {
            $0.name.compare(
                requested,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        }
        guard !matches.isEmpty else {
            commit { decoded.insert(into: context, nameOverride: requested) }
            return
        }

        pendingImport = decoded
        conflictingPrograms = matches
        showNameConflict = true
    }

    private func replaceAndImport() {
        guard let pendingImport else { return }
        let name = requestedName(for: pendingImport)
        let doomed = conflictingPrograms
        clearPendingImport()
        commit {
            for program in doomed { context.delete(program) }
            pendingImport.insert(into: context, nameOverride: name)
        }
    }

    private func importKeepingBoth() {
        guard let pendingImport else { return }
        let name = uniqueImportedName(for: requestedName(for: pendingImport))
        clearPendingImport()
        commit { pendingImport.insert(into: context, nameOverride: name) }
    }

    /// Applies an import and commits it in one step. Replacing deletes the old
    /// program before inserting the new one, so a failed save must not leave
    /// the sheet dismissed and the original gone — roll back and say why.
    private func commit(_ work: () -> Void) {
        work()
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            errorMessage = "The program couldn't be saved: \(error.localizedDescription)"
        }
    }

    private func requestedName(for program: SharedProgram?) -> String {
        let trimmed = program?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Imported Program" : trimmed
    }

    private func uniqueImportedName(for base: String) -> String {
        let names = Set(existingPrograms.map {
            $0.name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
        })
        var candidate = "\(base) (Imported)"
        var suffix = 2
        while names.contains(candidate.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        )) {
            candidate = "\(base) (Imported \(suffix))"
            suffix += 1
        }
        return candidate
    }

    private func clearPendingImport() {
        pendingImport = nil
        conflictingPrograms = []
    }
}

extension SharedItem {
    /// Human summary for the import preview, e.g. "4 × 8–10 · 90s · RPE 8".
    var prescriptionSummary: String {
        var parts: [String] = []
        if let sets {
            if let lo = repsLow {
                let reps = (repsHigh != nil && repsHigh != lo) ? "\(lo)–\(repsHigh!)" : "\(lo)"
                parts.append("\(sets) × \(reps)")
            } else {
                parts.append("\(sets) sets")
            }
        }
        if let restSec { parts.append(restSec % 60 == 0 ? "\(restSec / 60)m" : "\(restSec)s") }
        if let rpeTimes10 {
            let v = Double(rpeTimes10) / 10
            parts.append("RPE \(v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v))")
        }
        if groupType != .none { parts.append(groupType.label) }
        return parts.joined(separator: " · ")
    }
}
