import SwiftUI

struct ImportProgressView: View {
    let progress: AppModel.ImportProgress

    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: progress.fraction)
                .frame(width: 220)
            Text(progress.total > 0 ? "\(progress.done) de \(progress.total) arquivos" : "Preparando…")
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
            Text("Importação concluída").font(.title2.bold())

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                row("Arquivos lidos", report.files)
                row("Arquivos já importados", report.skippedFiles.count)
                row("Mãos no arquivo", report.parsedHands)
                row("Mãos novas", report.inserted)
                row("Duplicadas", report.duplicates)
                row("Rejeitadas (não NLHE cash)", report.rejected)
                row("Com avisos do parser", report.withWarnings)
            }

            if !report.unreadableFiles.isEmpty {
                section("Não foi possível ler", report.unreadableFiles)
            }
            if !report.warningSamples.isEmpty {
                section("Avisos", report.warningSamples)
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

    private func row(_ title: String, _ value: Int) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(Format.integer(value)).monospacedDigit().gridColumnAlignment(.trailing)
        }
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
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
