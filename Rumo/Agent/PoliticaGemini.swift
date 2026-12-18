import Foundation

/// Etapa 20 · Gemini como reserva condicional.
///
/// Nesta versão pessoal a rede do Gemini está BLOQUEADA por política de build (não é um interruptor
/// de Ajustes): a gratuidade, os termos para este uso e a autenticação segura sem servidor próprio
/// não estão verificados. O adaptador fica isolado por protocolo e testado com transporte falso.
enum PoliticaGemini {
    static let redeLiberada = false
    static let motivo = "Bloqueado nesta versão: só seria ligado com faixa gratuita sem faturamento, termos compatíveis com uso pessoal e chave guardada com segurança no iPhone. Hoje nada vai ao Gemini."
    static let limiteTexto = 200
    static let limiteResposta = 4_096
}

/// Só aceita `ConteudoSeguro`: dado bruto não chega ao adaptador de rede (o tipo não deixa).
protocol TransporteGemini {
    func enviar(_ conteudo: ConteudoSeguro) async throws -> Data
}

/// Transporte real: com a política bloqueada, recusa antes de abrir qualquer conexão.
struct TransporteGeminiReal: TransporteGemini {
    func enviar(_ conteudo: ConteudoSeguro) async throws -> Data {
        guard PoliticaGemini.redeLiberada else { throw ErroSaida.bloqueadoPorPolitica }
        guard GeminiClient.hasKey else { throw GeminiError.missingKey }
        let corpo: [String: Any] = ["contents": [["role": "user", "parts": [["text": conteudo.texto]]]]]
        return try await GeminiClient().generate(model: GeminiClient.allModels.last!, body: JSONSerialization.data(withJSONObject: corpo))
    }
}

/// Resposta sintética fixa, para a demonstração em Ajustes (sem chave, sem rede).
struct TransporteSintetico: TransporteGemini {
    var resposta = #"{"tipo":"gasto","valor":"V1","data":"D1","descricao":"E1"}"#
    func enviar(_ conteudo: ConteudoSeguro) async throws -> Data { Data(resposta.utf8) }
}

/// Intenção abstrata: valores, datas e palavras que não são do vocabulário de comando viram marcadores.
/// O texto original e os valores ficam no iPhone; só os marcadores saem.
struct IntencaoAbstrata: Hashable {
    var texto: String
    var marcadores: [String: String]

    static let vocabulario: Set<String> = [
        "gastei", "gastar", "gasto", "paguei", "pagar", "comprei", "comprar", "recebi", "receber", "ganhei",
        "vou", "vai", "irei", "preciso", "de", "do", "da", "no", "na", "em", "com", "pra", "para", "o", "a", "os", "as",
        "um", "uma", "dia", "reais", "real", "conta", "agendar", "hoje", "ontem", "amanha", "e", "que", "foi", "meu", "minha",
    ]

    static func montar(_ original: String) -> IntencaoAbstrata {
        var marcadores: [String: String] = [:]
        var v = 0, d = 0, en = 0
        var saida: [String] = []
        let tokens = original.split(whereSeparator: { $0.isWhitespace })
        for token in tokens.prefix(40) {
            let t = String(token)
            let dobrado = TextMatch.dobrar(t).trimmingCharacters(in: .punctuationCharacters)
            if t.range(of: #"^\d{1,2}/\d{1,2}(/\d{2,4})?$"#, options: .regularExpression) != nil {
                d += 1; marcadores["D\(d)"] = t; saida.append("[D\(d)]")
            } else if t.range(of: #"^(r\$)?\d[\d\.]*(,\d{1,2})?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                v += 1; marcadores["V\(v)"] = t; saida.append("[V\(v)]")
            } else if vocabulario.contains(dobrado) || dobrado == "r$" {
                saida.append(dobrado)
            } else {
                en += 1; marcadores["E\(en)"] = t; saida.append("[E\(en)]")
            }
        }
        return IntencaoAbstrata(texto: saida.joined(separator: " "), marcadores: marcadores)
    }
}

/// Lê a resposta do Gemini só por lista permitida e recompõe a proposta no iPhone.
/// A resposta não tem acesso ao cofre nem ao executor: no máximo vira uma proposta para você confirmar.
enum GeminiInterpreter {
    enum Erro: Error, Equatable { case invalida, campoInventado, referenciaDesconhecida, grande }
    static let chaves: Set<String> = ["tipo", "valor", "data", "descricao"]
    static let tipos: Set<String> = ["gasto", "entrada", "previsao_gasto", "previsao_entrada"]

    static func interpretar(_ dados: Data, intencao: IntencaoAbstrata, hoje: DiaCivil, versao: Int) throws -> PropostaAssistente {
        guard dados.count <= PoliticaGemini.limiteResposta else { throw Erro.grande }
        guard var obj = try? JSONSerialization.jsonObject(with: dados) as? [String: Any] else { throw Erro.invalida }
        // Envelope da API (candidates → content → parts → text): extrai o texto e lê de novo.
        if let c = obj["candidates"] as? [[String: Any]], let content = c.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]], let texto = parts.first?["text"] as? String,
           let interno = try? JSONSerialization.jsonObject(with: Data(texto.utf8)) as? [String: Any] {
            obj = interno
        }
        guard Set(obj.keys).isSubset(of: chaves) else { throw Erro.campoInventado }
        guard let tipo = obj["tipo"] as? String, tipos.contains(tipo) else { throw Erro.invalida }
        func ref(_ k: String) throws -> String? {
            guard let r = obj[k] as? String else { return nil }
            guard let v = intencao.marcadores[r] else { throw Erro.referenciaDesconhecida }
            return v
        }
        let direcao: Direcao = tipo.hasSuffix("entrada") ? .entrada : .saida
        var p = PropostaAssistente(tipo: tipo.hasPrefix("previsao") ? .previsao(direcao) : .lancamento(direcao), versaoEstado: versao)
        if let v = try ref("valor") {
            p.valor = Dinheiro.ler(v.lowercased().replacingOccurrences(of: "r$", with: ""))
        }
        if let rd = obj["data"] as? String {
            switch rd {
            case "hoje": p.dia = hoje
            case "ontem": p.dia = hoje.somandoDias(-1)
            case "amanha": p.dia = hoje.somandoDias(1)
            default:
                let t = try ref("data") ?? ""
                let partes = t.split(separator: "/").compactMap { Int($0) }
                if partes.count >= 2, (1...12).contains(partes[1]) {
                    let ano = partes.count == 3 ? (partes[2] < 100 ? 2000 + partes[2] : partes[2]) : hoje.ano
                    p.dia = Competencia(ano: ano, mes: partes[1]).dia(partes[0])
                }
            }
        }
        if let d = try ref("descricao") { p.descricao = String(d.prefix(80)) }
        return p
    }
}

/// Fluxo completo, testável: política → consentimento → intenção abstrata → filtro → transporte → leitura.
struct AssistenteGemini {
    enum Saida: Equatable {
        case bloqueadoPorPolitica, semConsentimento, cancelado
        case proposta(PropostaAssistente)
        case falhou(String)
    }

    var transporte: TransporteGemini
    var politicaLiberada: Bool = PoliticaGemini.redeLiberada

    func tentar(_ texto: String, consentido: Bool, hoje: DiaCivil, versao: Int) async -> Saida {
        guard politicaLiberada else { return .bloqueadoPorPolitica }
        guard consentido else { return .semConsentimento }
        guard texto.count <= PoliticaGemini.limiteTexto else { return .falhou("Texto longo demais para enviar.") }
        let intencao = IntencaoAbstrata.montar(texto)
        do {
            let pacote = try FiltroSaida.liberar(intencao.texto)
            try Task.checkCancellation()
            let dados = try await transporte.enviar(pacote)
            try Task.checkCancellation()
            return .proposta(try GeminiInterpreter.interpretar(dados, intencao: intencao, hoje: hoje, versao: versao))
        } catch is CancellationError {
            return .cancelado
        } catch let e as GeminiError {
            return .falhou((e.errorDescription ?? "Erro do Gemini.") + " Use o assistente local.")
        } catch {
            return .falhou("Resposta não aceita. Nada foi gravado; use o assistente local.")
        }
    }
}
