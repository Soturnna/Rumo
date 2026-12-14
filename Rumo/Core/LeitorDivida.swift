import Foundation

/// Lê o print de um contrato ou da tela de um empréstimo e propõe os campos da dívida.
/// Nunca adivinha: o que for ambíguo fica vazio ou vira pergunta. Tudo é revisado antes de gravar.
struct RascunhoDivida: Hashable {
    enum Confianca: String, Hashable { case alta, media, baixa }

    struct Campo<T: Hashable>: Hashable {
        var valor: T
        var confianca: Confianca
        /// Trecho do print de onde veio (só para conferir; é descartado ao fechar).
        var origem: String
    }

    var credor: Campo<String>?
    var saldo: Campo<Int>?
    /// "Valor para quitação" hoje (pode ter desconto de juros): mostrado à parte, não vira saldo sozinho.
    var valorQuitacao: Campo<Int>?
    var original: Campo<Int>?
    var parcela: Campo<Int>?
    var parcelasPagas: Campo<Int>?
    var parcelasRestantes: Campo<Int>?
    /// "3 de 12" sem dizer se são pagas ou a pagar: precisa de resposta.
    var parcelaAmbigua: (atual: Int, total: Int)?
    var proximoVencimento: Campo<DiaCivil>?
    var taxaMensal: Campo<TaxaMensal>?
    /// Encontrou só taxa anual ou CET: avisamos, mas não convertemos para mensal.
    var avisoTaxaAnual: String?

    static func == (a: RascunhoDivida, b: RascunhoDivida) -> Bool {
        a.credor == b.credor && a.saldo == b.saldo && a.original == b.original && a.parcela == b.parcela
            && a.parcelasPagas == b.parcelasPagas && a.parcelasRestantes == b.parcelasRestantes
            && a.parcelaAmbigua?.atual == b.parcelaAmbigua?.atual && a.parcelaAmbigua?.total == b.parcelaAmbigua?.total
            && a.proximoVencimento == b.proximoVencimento && a.taxaMensal == b.taxaMensal
            && a.valorQuitacao == b.valorQuitacao && a.avisoTaxaAnual == b.avisoTaxaAnual
    }

    func hash(into h: inout Hasher) {
        h.combine(credor); h.combine(saldo); h.combine(parcela); h.combine(proximoVencimento)
    }

    var vazio: Bool { credor == nil && saldo == nil && original == nil && parcela == nil && valorQuitacao == nil }
}

enum LeitorDivida {
    /// `linhas`: texto do print, de cima para baixo.
    static func ler(linhas: [String], hoje: DiaCivil = .hoje()) -> RascunhoDivida {
        var r = RascunhoDivida()
        let limpas = linhas.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        for (i, linha) in limpas.enumerated() {
            let baixa = linha.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "pt_BR"))
            let proxima = i + 1 < limpas.count ? limpas[i + 1] : ""
            // Valor na própria linha ou, se o rótulo estiver sozinho, na linha de baixo.
            func valor() -> (Int, String)? {
                if let v = valorEmReais(linha) { return (v, linha) }
                if let v = valorEmReais(proxima) { return (v, linha + " / " + proxima) }
                return nil
            }

            if r.valorQuitacao == nil, baixa.contains("quitacao") || baixa.contains("quitar"), case let (v, o)? = valor() {
                r.valorQuitacao = .init(valor: v, confianca: .alta, origem: o)
            } else if r.saldo == nil, baixa.contains("saldo devedor") || baixa.contains("saldo atual") || baixa.contains("voce deve")
                        || baixa.contains("valor em aberto") || baixa.contains("total devido"), case let (v, o)? = valor() {
                r.saldo = .init(valor: v, confianca: .alta, origem: o)
            } else if r.original == nil, baixa.contains("valor contratado") || baixa.contains("valor emprestado")
                        || baixa.contains("valor financiado") || baixa.contains("valor solicitado") || baixa.contains("valor liberado"),
                      case let (v, o)? = valor() {
                r.original = .init(valor: v, confianca: .alta, origem: o)
            } else if r.parcela == nil, baixa.contains("parcela") || baixa.contains("prestacao"),
                      !baixa.contains("parcelas pagas"), !baixa.contains("restantes"), case let (v, o)? = valor() {
                r.parcela = .init(valor: v, confianca: baixa.contains("valor da") ? .alta : .media, origem: o)
            }

            if r.parcelasPagas == nil, baixa.contains("pagas"), let n = primeiroInteiro(baixa) {
                r.parcelasPagas = .init(valor: n, confianca: .alta, origem: linha)
            }
            if r.parcelasRestantes == nil, baixa.contains("restante") || baixa.contains("a pagar") || baixa.contains("faltam"),
               let n = primeiroInteiro(baixa), valorEmReais(linha) == nil {
                r.parcelasRestantes = .init(valor: n, confianca: .alta, origem: linha)
            }
            let temDataCompleta = baixa.range(of: #"[0-9]{2}/[0-9]{2}/[0-9]{2,4}"#, options: .regularExpression) != nil
            if r.parcelaAmbigua == nil, !temDataCompleta, case let (a, t)? = xDeY(baixa), a <= t {
                r.parcelaAmbigua = (a, t)
            }

            if r.proximoVencimento == nil, baixa.contains("venc"), let d = data(em: linha, hoje: hoje) ?? data(em: proxima, hoje: hoje) {
                r.proximoVencimento = .init(valor: d, confianca: .alta, origem: linha)
            }

            if baixa.contains("%") {
                let anual = baixa.contains("a.a") || baixa.contains("ao ano") || baixa.contains("anual") || baixa.contains("cet")
                let mensal = baixa.contains("a.m") || baixa.contains("ao mes") || baixa.contains("mensal")
                if mensal && !anual, r.taxaMensal == nil, let t = taxa(em: linha) {
                    r.taxaMensal = .init(valor: t, confianca: .alta, origem: linha)
                } else if anual, r.avisoTaxaAnual == nil {
                    r.avisoTaxaAnual = linha
                }
            }
        }

        // Se pagas/restantes foram informadas, a fração "3 de 12" deixa de ser ambígua.
        if r.parcelasPagas != nil || r.parcelasRestantes != nil { r.parcelaAmbigua = nil }
        if r.parcelasRestantes == nil, let pagas = r.parcelasPagas?.valor,
           let total = limpas.lazy.compactMap({ totalDeParcelas($0) }).first, total >= pagas {
            r.parcelasRestantes = .init(valor: total - pagas, confianca: .media, origem: "\(pagas) pagas de \(total)")
        }

        // Credor: primeira linha "de nome" no topo que não seja número, data nem rótulo comum.
        if let nome = limpas.prefix(6).first(where: ehNome) {
            r.credor = .init(valor: nome, confianca: .baixa, origem: nome)
        }
        return r
    }

    // MARK: Peças

    static func valorEmReais(_ texto: String) -> Int? {
        guard let faixa = texto.range(of: #"R\$\s?-?\s?[0-9]{1,3}(\.[0-9]{3})*(,[0-9]{2})?|R\$\s?[0-9]+(,[0-9]{2})?"#,
                                      options: .regularExpression) else { return nil }
        let bruto = texto[faixa].replacingOccurrences(of: "-", with: "")
        return Dinheiro.ler(String(bruto))
    }

    static func primeiroInteiro(_ texto: String) -> Int? {
        guard let f = texto.range(of: #"\b[0-9]{1,3}\b"#, options: .regularExpression) else { return nil }
        return Int(texto[f])
    }

    /// "3 de 12", "3/12", "parcela 3 de 12".
    static func xDeY(_ texto: String) -> (Int, Int)? {
        guard let f = texto.range(of: #"\b([0-9]{1,3})\s?(de|/)\s?([0-9]{1,3})\b"#, options: .regularExpression) else { return nil }
        let partes = texto[f].components(separatedBy: CharacterSet(charactersIn: "/ de")).compactMap { Int($0) }
        guard partes.count == 2, partes[1] > 0, partes[1] <= 600 else { return nil }
        // Datas como 12/2026 não são parcelas.
        guard partes[1] < 1900 else { return nil }
        return (partes[0], partes[1])
    }

    static func totalDeParcelas(_ texto: String) -> Int? {
        let baixa = texto.lowercased()
        guard baixa.contains("parcelas") || baixa.contains("prazo") else { return nil }
        guard let f = baixa.range(of: #"\b([0-9]{1,3})\s?(x|parcelas|meses)\b"#, options: .regularExpression) else { return nil }
        return Int(baixa[f].filter(\.isNumber))
    }

    static func data(em texto: String, hoje: DiaCivil) -> DiaCivil? {
        guard let f = texto.range(of: #"\b([0-9]{2})/([0-9]{2})(/([0-9]{2,4}))?\b"#, options: .regularExpression) else { return nil }
        let p = texto[f].split(separator: "/").compactMap { Int($0) }
        guard p.count >= 2, (1...31).contains(p[0]), (1...12).contains(p[1]) else { return nil }
        var ano = p.count == 3 ? p[2] : hoje.ano
        if ano < 100 { ano += 2000 }
        let d = DiaCivil(ano: ano, mes: p[1], dia: p[0])
        // Sem ano e já passou há meses: provavelmente é do ano que vem.
        if p.count == 2, d < hoje.somandoDias(-60) { return DiaCivil(ano: ano + 1, mes: p[1], dia: p[0]) }
        return d
    }

    static func taxa(em texto: String) -> TaxaMensal? {
        guard let f = texto.range(of: #"[0-9]{1,2}(,[0-9]{1,2})?\s?%"#, options: .regularExpression) else { return nil }
        return TaxaMensal.ler(String(texto[f]))
    }

    static func ehNome(_ linha: String) -> Bool {
        let baixa = linha.lowercased()
        let rotulos = ["saldo", "parcela", "valor", "venc", "juros", "taxa", "contrato", "total", "pagas", "cet", "r$",
                       "empréstimo", "emprestimo", "detalhes", "voltar", "hoje", "%", ":"]
        guard linha.count >= 3, linha.count <= 40, linha.contains(where: \.isLetter) else { return false }
        if rotulos.contains(where: { baixa.contains($0) }) { return false }
        if linha.filter(\.isNumber).count > 3 { return false }
        return true
    }
}
