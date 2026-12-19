import Foundation
import Testing
@testable import PokerCore

enum Fixtures {
    static var root: URL {
        guard let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            fatalError("Pasta Fixtures não encontrada no bundle de testes")
        }
        return url
    }

    static func text(_ relativePath: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    static func files(in folder: String) throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static let parser = GGParser(options: .init(timeZone: TimeZone(identifier: "America/Sao_Paulo")!))

    /// Parseia um arquivo de caso especial com uma única mão.
    static func singleHand(_ name: String) throws -> ParsedHand {
        let output = parser.parse(try text("edge-cases/\(name).txt"))
        try #require(output.hands.count == 1)
        return output.hands[0]
    }

    static func cents(_ value: Int64) -> Cents { Cents(value) }
}
