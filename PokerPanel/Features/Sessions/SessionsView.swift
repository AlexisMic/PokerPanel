import SwiftUI

struct SessionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.sessions) { session in
            SessionRow(session: session)
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView("Nenhuma sessão no período", systemImage: "calendar")
            }
        }
    }
}

struct SessionRow: View {
    let session: SessionSummary

    var body: some View {
        let net = Double(session.netCents) / 100
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.start, format: .dateTime.weekday(.abbreviated).day().month().year().hour().minute())
                    .font(.headline)
                Text("\(Format.integer(session.handCount)) mãos · \(session.tables.count) mesas · \(duration)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Format.usd(net))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.result(net))
        }
        .padding(.vertical, 4)
    }

    private var duration: String {
        Duration.seconds(session.end.timeIntervalSince(session.start))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
