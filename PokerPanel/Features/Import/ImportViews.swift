import SwiftUI

struct ImportProgressView: View {
    let progress: AppModel.ImportProgress

    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: progress.fraction)
                .frame(width: 220)
            Text(progress.total > 0 ? "\(progress.done) of \(progress.total) files" : "Preparing…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
    }
}

struct ImportReportView: View {
    let report: ImportReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import finished").font(.title2.bold())

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                row("Files read", report.files)
                row("Files already imported", report.skippedFiles.count)
                row("Hands in files", report.parsedHands)
                row("New hands", report.inserted)
                row("Duplicates", report.duplicates)
                row("Rejected (not NLHE cash)", report.rejected)
                row("With parser warnings", report.withWarnings)
            }

            if !report.unreadableFiles.isEmpty {
                section("Couldn't read", report.unreadableFiles)
            }
            if !report.warningSamples.isEmpty {
                section("Warnings", report.warningSamples)
            }

            HStack {
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .macFrame(minWidth: 420)
    }

    private func row(_ title: LocalizedStringKey, _ value: Int) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(Format.integer(value)).monospacedDigit().gridColumnAlignment(.trailing)
        }
    }

    private func section(_ title: LocalizedStringKey, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            ScrollView {
                Text(lines.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 140)
        }
    }
}
