import SwiftData
import SwiftUI

/// Placeholder do M3: a UI de importação e o dashboard entram no M4.
struct ContentView: View {
    @Query(sort: \SessionRecord.start, order: .reverse) private var sessions: [SessionRecord]

    var body: some View {
        NavigationStack {
            List(sessions) { session in
                VStack(alignment: .leading) {
                    Text(session.start, format: .dateTime.day().month().year().hour().minute())
                    Text("\(session.handCount) mãos · \(session.tables.count) mesas")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView("Nenhuma sessão", systemImage: "tray", description: Text("A importação chega no M4."))
                }
            }
            .navigationTitle("PokerPanel")
        }
        .frame(minWidth: 480, minHeight: 360)
    }
}
