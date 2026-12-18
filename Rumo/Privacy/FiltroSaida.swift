import Foundation

/// Etapa 18 · Política única de saída (relatório e assistente).
///
/// Lista permitida: só sai o que o app monta com números, datas, códigos e nomes de categorias padrão.
/// Texto livre (descrições, notas, nomes de lojas, pessoas, credores, cartões, contas) NUNCA sai:
/// vira código aleatório, consistente dentro do mesmo documento e sem mapa exportado.
/// `ConteudoSeguro` só nasce aqui; o adaptador de rede e o compartilhador só aceitam esse tipo.
struct ConteudoSeguro: Hashable {
    let texto: String
    fileprivate init(_ texto: String) { self.texto = texto }
    var dados: Data { Data(texto.utf8) }
}

/// Códigos de um documento: o mesmo credor tem o mesmo código; a ordem dos códigos não revela nada.
final class MapaCodigos {
    enum Tipo: String, CaseIterable { case pessoa = "P", loja = "L", cartao = "C", credor = "D", conta = "A", categoria = "K", agendado = "F" }

    private var codigos: [String: String] = [:]
    private var usados: [Tipo: Set<Int>] = [:]
    private var gerador: GeradorSemente

    /// Sem semente: aleatório a cada documento. Com semente: reprodutível (testes).
    init(semente: UInt64? = nil) {
        gerador = GeradorSemente(estado: semente ?? UInt64.random(in: 1...UInt64.max))
    }

    /// `chave` é interna (ex.: UUID); nunca sai do iPhone.
    func codigo(_ tipo: Tipo, _ chave: String) -> String {
        let k = "\(tipo.rawValue)|\(chave)"
        if let c = codigos[k] { return c }
        var n: Int
        repeat { n = Int.random(in: 1...99, using: &gerador) } while usados[tipo, default: []].contains(n) && usados[tipo, default: []].count < 99
        usados[tipo, default: []].insert(n)
        let c = String(format: "%@%02d", tipo.rawValue, n)
        codigos[k] = c
        return c
    }
}

/// SplitMix64: pequeno e reprodutível a partir de uma semente.
struct GeradorSemente: RandomNumberGenerator {
    var estado: UInt64
    mutating func next() -> UInt64 {
        estado &+= 0x9E37_79B9_7F4A_7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum FiltroSaida {
    /// Nomes de categoria que podem sair como estão (os padrão do app, sem texto livre).
    static let categoriasPermitidas: Set<String> = Set(Categoria.padrao().map(\.nome))

    static func categoria(_ c: Categoria?, mapa: MapaCodigos) -> String {
        guard let c else { return "Sem categoria" }
        return categoriasPermitidas.contains(c.nome) ? c.nome : mapa.codigo(.categoria, c.id.uuidString)
    }

    /// Último filtro antes de sair: remove qualquer coisa com cara de dado pessoal que tenha escapado
    /// e neutraliza Markdown/HTML que não foi o app que escreveu. Se algo suspeito sobrar, recusa.
    static func liberar(_ texto: String) throws -> ConteudoSeguro {
        var t = texto
        for (padrao, troca) in padroesSensiveis {
            t = t.replacingOccurrences(of: padrao, with: troca, options: [.regularExpression, .caseInsensitive])
        }
        // Só caracteres imprimíveis, quebras de linha e o que o relatório usa.
        t = String(t.unicodeScalars.filter { $0 == "\n" || !CharacterSet.controlCharacters.contains($0) }.map(Character.init))
        if t.range(of: #"<\s*/?\s*[a-z]"#, options: [.regularExpression, .caseInsensitive]) != nil { throw ErroSaida.conteudoSuspeito }
        return ConteudoSeguro(t)
    }

    /// Escapa um trecho montado pelo app para não virar formatação ou link no destino.
    static func escapar(_ s: String) -> String {
        var r = ""
        for ch in s {
            if "\\`*_[]()#>|<!".contains(ch) { r.append("\\") }
            r.append(ch)
        }
        return r
    }

    static let padroesSensiveis: [(String, String)] = [
        (#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, "[removido]"),                                   // e-mail
        (#"https?://\S+"#, "[removido]"),                                                            // links
        (#"\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b"#, "[removido]"),                                        // CPF
        (#"\b\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2}\b"#, "[removido]"),                                 // CNPJ
        (#"\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#, "[removido]"),         // chave Pix aleatória/IDs
        (#"(\+?55\s?)?\(?\b\d{2}\)?\s?9?\d{4}[-\s]?\d{4}\b"#, "[removido]"),                          // telefone
        (#"\b(?:\d[ -]?){13,19}\b"#, "[removido]"),                                                  // cartão
        (#"\b\d{5,}-?\d?\b"#, "[removido]"),                                                         // conta/agência/números longos
    ]
}

enum ErroSaida: LocalizedError {
    case conteudoSuspeito, registroFalhou, bloqueadoPorPolitica
    var errorDescription: String? {
        switch self {
        case .conteudoSuspeito: return "O conteúdo não passou no filtro de privacidade. Nada saiu do iPhone."
        case .registroFalhou: return "Não foi possível registrar o envio no cofre; por segurança, nada saiu do iPhone."
        case .bloqueadoPorPolitica: return "Envio bloqueado nesta versão."
        }
    }
}

// MARK: - Registro de envios (no cofre, sem conteúdo)

struct RegistroEnvio: Codable, Hashable, Identifiable {
    enum Canal: String, Codable { case relatorioArquivo, relatorioTexto, gemini }
    enum Resultado: String, Codable { case revisado, cancelado, tentativa, erro, entregueAoCompartilhador }
    /// Identificador aleatório (não se liga a nenhum dado).
    var id: UUID = UUID()
    var quando: Date
    var canal: Canal
    /// Ex.: "2026-12" para um relatório mensal. Nunca contém texto livre.
    var escopo: String
    var resultado: Resultado

    var canalNome: String {
        switch canal {
        case .relatorioArquivo: return "Relatório (.md)"
        case .relatorioTexto: return "Relatório (texto)"
        case .gemini: return "Gemini"
        }
    }
    var resultadoNome: String {
        switch resultado {
        case .revisado: return "revisado"
        case .cancelado: return "cancelado"
        case .tentativa: return "aberto para compartilhar"
        case .erro: return "erro"
        case .entregueAoCompartilhador: return "entregue ao app escolhido"
        }
    }
}
