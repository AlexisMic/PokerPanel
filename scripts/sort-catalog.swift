// Regrava um .xcstrings na ordem do editor do Xcode (localizedStandardCompare), sem quebra de linha final.
// O xcstringstool ordena por code point, diferente do Xcode, por isso este passo existe.
import Foundation

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")

guard let start = lines.firstIndex(of: "  \"strings\" : {"),
      let end = lines[start...].firstIndex(where: { $0 == "  }," || $0 == "  }" }) else {
    fatalError("Formato inesperado: \(url.path)")
}

var entries: [(key: String, lines: [String])] = []
for line in lines[(start + 1)..<end] {
    if line.hasPrefix("    \""), let separator = line.range(of: "\" : {", options: .backwards) {
        let literal = line[..<separator.lowerBound].dropFirst(4) + "\""
        entries.append((try JSONDecoder().decode(String.self, from: Data(literal.utf8)), [line]))
    } else {
        entries[entries.count - 1].lines.append(line)
    }
}

entries.sort { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
for index in entries.indices {
    let isLast = index == entries.count - 1
    entries[index].lines[entries[index].lines.count - 1] = isLast ? "    }" : "    },"
}

var output = Array(lines[...start]) + entries.flatMap(\.lines) + Array(lines[end...])
while output.last == "" { output.removeLast() }
try Data(output.joined(separator: "\n").utf8).write(to: url, options: .atomic)
