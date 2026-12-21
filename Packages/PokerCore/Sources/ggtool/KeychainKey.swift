import Foundation

/// Chave da API do `ggtool eval` no Keychain do login (item genérico próprio, separado do app).
///
/// O acesso passa pelo `/usr/bin/security` em vez de `SecItem*` direto: o item legado guarda na ACL o binário
/// que o criou, e um `swift run` muda a assinatura ad-hoc do ggtool a cada build, então o macOS pedia a senha
/// sempre. O `security` é assinado pela Apple e não muda, então a ACL continua valendo entre builds.
/// (Data Protection Keychain não serve aqui: exige entitlement de access group, que um executável de
/// `swift run` não tem.)
///
/// Item criado por versões antigas: a primeira leitura pede autorização uma vez ("Sempre Permitir" resolve),
/// ou rode `pbpaste | ggtool eval key` de novo para recriá-lo já com o `security` como dono.
enum KeychainKey {
    static let service = "PokerPanel ggtool"
    static let account = "anthropic-api-key"

    #if os(macOS)
    private static let tool = URL(fileURLWithPath: "/usr/bin/security")

    static func load() -> String? {
        guard let result = try? run(["find-generic-password", "-s", service, "-a", account, "-w"]),
              result.status == 0 else { return nil }
        let key = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    static func save(_ key: String) throws {
        // A chave vai pela entrada do `security -i`, não pelos argumentos (que aparecem no `ps`).
        guard !key.isEmpty, key.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) && $0 != "\"" && $0 != "\\" }) else {
            throw EvalCommand.Failure("a chave tem caracteres que o Keychain não aceita por aqui")
        }
        // Apaga antes: atualizar (-U) manteria a ACL do item antigo, presa a um binário velho do ggtool.
        try delete()
        let command = "add-generic-password -s \"\(service)\" -a \"\(account)\" -w \"\(key)\"\n"
        let result = try run(["-i"], input: command)
        // `security -i` sai com 0 mesmo quando o comando falha; confere relendo.
        guard result.status == 0, load() == key else {
            throw EvalCommand.Failure("Keychain recusou a chave: \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    static func delete() throws {
        let result = try run(["delete-generic-password", "-s", service, "-a", account])
        // 44 = errSecItemNotFound no `security`.
        guard result.status == 0 || result.status == 44 else {
            throw EvalCommand.Failure("Keychain não apagou a chave (status \(result.status))")
        }
    }

    private static func run(_ arguments: [String], input: String? = nil) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        let stdout = Pipe(), stdin = Pipe()
        process.standardOutput = stdout
        process.standardError = stdout
        process.standardInput = stdin
        try process.run()
        if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
        try stdin.fileHandleForWriting.close()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
    #else
    static func load() -> String? { nil }
    static func save(_ key: String) throws { throw EvalCommand.Failure("Keychain só existe no macOS; use ANTHROPIC_API_KEY") }
    static func delete() throws { throw EvalCommand.Failure("Keychain só existe no macOS") }
    #endif
}
