import Foundation
import Testing

/// Checks the app's string catalog from the outside: every text exists in English and in
/// European Portuguese, and every text the code asks for is in the catalog.
struct LocalizationTests {
    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let app = repository.appendingPathComponent("MacDeepClean")

    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable {
                struct Unit: Decodable { let state: String; let value: String }
                let stringUnit: Unit
            }
            let localizations: [String: Localization]
        }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private func catalog() throws -> Catalog {
        let file = Self.app.appendingPathComponent("Localization/Localizable.xcstrings")
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
    }

    private func placeholders(in text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:lld|@|d|%)")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { String(text[Range($0.range, in: text)!]) }
    }

    @Test func everyTextExistsInBothLanguages() throws {
        let catalog = try catalog()
        #expect(catalog.sourceLanguage == "en")
        #expect(catalog.strings.count > 300)
        for (key, entry) in catalog.strings {
            for language in ["en", "pt-PT"] {
                let unit = entry.localizations[language]?.stringUnit
                #expect(unit != nil, "\(key) has no \(language) text")
                #expect(unit?.state == "translated", "\(key) is not marked translated in \(language)")
                #expect(unit?.value.isEmpty == false, "\(key) is empty in \(language)")
                #expect(placeholders(in: unit?.value ?? "") == placeholders(in: key), "\(key) has different placeholders in \(language)")
            }
        }
    }

    @Test func portugueseIsEuropean() throws {
        let words = ["arquivo", "arquivos", "tela", "telas", "configurações", "configuração", "deletar", "salvar", "usuário",
                     "usuários", "aplicativo", "aplicativos", "lixeira", "baixar", "excluir permanentemente", "você", "mouse",
                     "gerenciador", "gerenciar", "cadastro", "senha", "senhas", "compartilhar", "escanear", "escaneamento"]
        let pattern = try NSRegularExpression(pattern: "(?<![\\p{L}])(" + words.joined(separator: "|") + ")(?![\\p{L}])",
                                              options: [.caseInsensitive])
        for (key, entry) in try catalog().strings {
            let text = entry.localizations["pt-PT"]?.stringUnit.value ?? ""
            let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            #expect(match == nil, "\(key) uses a Brazilian term: \(text)")
        }
    }

    @Test func everyTextTheCodeUsesIsInTheCatalog() throws {
        let known = Set(try catalog().strings.keys)
        let pattern = try NSRegularExpression(pattern: "\\bL\\(\"((?:[^\"\\\\]|\\\\.)*)\"")
        var used = Set<String>()
        let files = FileManager.default.enumerator(at: Self.app, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                used.insert(String(source[Range(match.range(at: 1), in: source)!]))
            }
        }
        #expect(used.count > 300)
        let missing = used.subtracting(known).sorted()
        #expect(missing.isEmpty, "Not in the catalog: \(missing)")
        let unused = known.subtracting(used).sorted()
        #expect(unused.isEmpty, "In the catalog but never used: \(unused)")
    }
}
