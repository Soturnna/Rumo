import Foundation

/// Registro do que foi enviado ao Gemini (fica no cofre, gaveta "registro").
struct RegistroEnvio: Codable, Identifiable {
    var id = UUID()
    var data: Date
    var modelo: String
    /// A frase como saiu do iPhone (com os nomes trocados por códigos, se ligado).
    var fraseEnviada: String
    var quantidadeCompras: Int
    var nomesEscondidos: Bool
}

/// Segunda opinião, só quando o intérprete local não entende e há chave do Gemini.
///
/// O que vai: a frase, a lista de compras do mês (loja e valor, sem cartão nem data)
/// e as pessoas como P1, P2… (ou os nomes, se a opção estiver desligada).
/// O que volta: só um JSON com códigos (e3, P1), conferido aqui antes de virar
/// proposta. A resposta nunca altera nada sozinha: a pessoa confirma na tela.
struct GeminiInterpreter {
    var familiares: [Familiar]
    var lancamentos: [Lancamento]
    var esconderNomes: Bool

    private struct Resposta: Decodable {
        var acao: String
        var gasto: String?
        var pessoas: [String]?
        var percentuais: [Int]?
        var valores: [Double]?
    }

    func interpretar(_ frase: String) async throws -> Interpretacao {
        let compras = Array(lancamentos.prefix(60))
        let codPessoa = Dictionary(uniqueKeysWithValues: familiares.enumerated().map { ("P\($0.offset + 1)", $0.element) })
        let codCompra = Dictionary(uniqueKeysWithValues: compras.enumerated().map { ("e\($0.offset + 1)", $0.element) })

        var fraseEnviada = frase
        if esconderNomes {
            for (cod, f) in codPessoa where !f.ehTitular {
                fraseEnviada = fraseEnviada.replacingOccurrences(of: f.nome, with: cod, options: [.caseInsensitive, .diacriticInsensitive])
            }
        }

        let pessoasTxt = codPessoa.keys.sorted { Int($0.dropFirst())! < Int($1.dropFirst())! }.map { cod -> String in
            let f = codPessoa[cod]!
            let nome = f.ehTitular ? "a usuária (eu/mim/comigo)" : (esconderNomes ? cod : f.nome)
            return "\(cod): \(nome)"
        }.joined(separator: "\n")
        let comprasTxt = codCompra.keys.sorted { Int($0.dropFirst())! < Int($1.dropFirst())! }.map { cod -> String in
            let l = codCompra[cod]!
            return "\(cod): \(l.descricao) — \(Fmt.reais(l.valorCentavos))"
        }.joined(separator: "\n")

        let instrucao = """
        Você interpreta pedidos de uma senhora sobre a fatura do cartão. Responda SÓ com JSON:
        {"acao":"dividir"|"consulta"|"desfazer"|"nenhuma","gasto":"eN ou null","pessoas":["Pn",...],"percentuais":[...] ou null,"valores":[reais,...] ou null}
        - "dividir": uma pessoa = a compra é só dela; várias = dividir (iguais, salvo percentuais/valores na mesma ordem de "pessoas").
        - "consulta": quanto alguém deve; "pessoas" com quem (vazio = total).
        - Use só códigos das listas. Se não tiver certeza da compra, "gasto": null.
        Pessoas:
        \(pessoasTxt)
        Compras do mês:
        \(comprasTxt)
        """
        let corpo: [String: Any] = [
            "systemInstruction": ["parts": [["text": instrucao]]] as [String: Any],
            "contents": [["role": "user", "parts": [["text": fraseEnviada]]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0] as [String: Any]
        ]
        let dados = try JSONSerialization.data(withJSONObject: corpo)

        var ultimoErro: Error = GeminiError.invalidResponse
        for modelo in AgentModelChoice.current.candidates {
            do {
                let bruto = try await GeminiClient().generate(model: modelo, body: dados)
                Self.registrar(RegistroEnvio(data: Date(), modelo: modelo, fraseEnviada: fraseEnviada,
                                             quantidadeCompras: compras.count, nomesEscondidos: esconderNomes))
                return try traduzir(bruto, codPessoa: codPessoa, codCompra: codCompra)
            } catch let e as GeminiError where e.allowsAnotherModel {
                ultimoErro = e
            }
        }
        throw ultimoErro
    }

    /// Confere a resposta: só códigos conhecidos, números que fecham.
    private func traduzir(_ bruto: Data, codPessoa: [String: Familiar], codCompra: [String: Lancamento]) throws -> Interpretacao {
        guard let raiz = try JSONSerialization.jsonObject(with: bruto) as? [String: Any],
              let candidatos = raiz["candidates"] as? [[String: Any]],
              let conteudo = candidatos.first?["content"] as? [String: Any],
              let partes = conteudo["parts"] as? [[String: Any]] else { throw GeminiError.invalidResponse }
        let texto = partes.compactMap { $0["text"] as? String }.joined()
        guard let r = try? JSONDecoder().decode(Resposta.self, from: Data(texto.utf8)) else {
            throw GeminiError.invalidResponse
        }
        let pessoas = (r.pessoas ?? []).compactMap { codPessoa[$0]?.id }.uniqued()
        switch r.acao {
        case "desfazer":
            return .desfazer
        case "consulta":
            let parente = pessoas.first { id in codPessoa.values.first { $0.id == id }?.ehTitular == false }
            return .consulta(parente, cartaoID: nil)
        case "dividir":
            guard !pessoas.isEmpty, pessoas.count == (r.pessoas ?? []).count else { break }
            var tipo = TipoPedido.iguais
            if let p = r.percentuais, p.count == pessoas.count, p.reduce(0, +) == 100, p.allSatisfy({ $0 >= 0 }) {
                tipo = .percentuais(p)
            } else if let v = r.valores, v.count == pessoas.count, v.allSatisfy({ $0 >= 0 && $0 < 1_000_000 }) {
                tipo = .valores(v.map { Int(($0 * 100).rounded()) })
            }
            let compra = r.gasto.flatMap { codCompra[$0] }
            return .dividir(PedidoDivisao(pessoas: pessoas, tipo: tipo), candidatos: compra.map { [$0] } ?? [])
        default:
            break
        }
        return .naoEntendi("Não consegui entender. Tente assim: \u{201C}Divida o mercado entre João e Maria\u{201D}.")
    }

    // MARK: Registro

    static func registros() -> [RegistroEnvio] {
        Vault.load([RegistroEnvio].self, from: .auditLog) ?? []
    }

    /// A conversa ao vivo também entra no registro (sem o conteúdo da fala).
    static func registrarAoVivo(modelo: String, compras: Int) {
        registrar(RegistroEnvio(data: Date(), modelo: modelo, fraseEnviada: "(conversa ao vivo por voz)",
                                quantidadeCompras: compras, nomesEscondidos: false))
    }

    private static func registrar(_ r: RegistroEnvio) {
        var todos = registros()
        todos.append(r)
        if todos.count > 100 { todos.removeFirst(todos.count - 100) }
        try? Vault.save(todos, in: .auditLog)
    }
}
