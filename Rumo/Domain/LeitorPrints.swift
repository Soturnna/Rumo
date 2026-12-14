import Foundation

/// Um pedaço de texto reconhecido num print, com a posição na tela.
/// Coordenadas de 0 a 1, com y crescendo para baixo (0 = topo do print).
struct TrechoTexto: Hashable {
    var texto: String
    var x: Double
    var y: Double
    var largura: Double
    var altura: Double

    var meioY: Double { y + altura / 2 }
}

/// Monta a fatura a partir do texto dos prints da tela de fatura do app do banco
/// (para bancos que não exportam OFX nem CSV, como o Inter).
///
/// Não depende do layout exato de um banco: procura, linha a linha, um valor em
/// reais e usa o texto à esquerda (ou a linha de cima) como nome da compra. Datas
/// soltas ("12 de dez", "12/12", "Hoje") valem para as compras abaixo delas.
/// Nada sai do iPhone: o texto vem do reconhecimento do próprio iOS.
enum LeitorPrints {
    static let limitePrints = 20

    struct Linha {
        var trechos: [TrechoTexto]
        var texto: String { trechos.map(\.texto).joined(separator: " ") }
        var meioY: Double { trechos.map(\.meioY).reduce(0, +) / Double(max(trechos.count, 1)) }
        var altura: Double { trechos.map(\.altura).max() ?? 0 }
    }

    /// Compra lida, antes de acertar sinais e juntar os prints.
    struct Lida: Equatable {
        var dia: Int
        var mes: Int
        var ano: Int?
        var descricao: String
        var centavos: Int
        var sinal: Character?      // "-", "+" ou nil (sem sinal)
        var parcela: Int?
        var totalParcelas: Int?
    }

    // MARK: Entrada principal

    /// Lê todos os prints (na ordem em que foram escolhidos) e devolve a fatura.
    static func fatura(prints: [[TrechoTexto]], hoje: Date = Date()) throws -> FaturaArquivo {
        var listas: [[Lida]] = []
        var ultimaData: (Int, Int, Int?)?
        var todoTexto: [String] = []
        for trechos in prints.prefix(limitePrints) {
            let linhas = agrupar(trechos)
            todoTexto += linhas.map(\.texto)
            let (lidas, fim) = compras(em: linhas, dataInicial: ultimaData, hoje: hoje)
            ultimaData = fim ?? ultimaData
            listas.append(lidas)
        }
        let juntas = juntar(listas)
        let compras = normalizar(juntas, hoje: hoje)
        guard !compras.isEmpty else { throw ErroArquivo.semComprasNosPrints }
        let quantos = min(prints.count, limitePrints)
        var f = FaturaArquivo(formato: .prints,
                              nomeArquivo: "\(quantos) \(quantos == 1 ? "print" : "prints")",
                              compras: compras, final4: final4(todoTexto))
        f.mesSugerido = mesDoVencimento(todoTexto, hoje: hoje) ?? LeitorFatura.mesPelasDatas(compras.map(\.data))
        f.bancoSugerido = banco(todoTexto)
        return f
    }

    // MARK: Linhas

    /// Junta os trechos que estão na mesma altura da tela numa linha, da esquerda para a direita.
    static func agrupar(_ trechos: [TrechoTexto]) -> [Linha] {
        var linhas: [Linha] = []
        for t in trechos.sorted(by: { $0.meioY < $1.meioY }) where !t.texto.trimmingCharacters(in: .whitespaces).isEmpty {
            if var ultima = linhas.last,
               abs(t.meioY - ultima.meioY) < max(ultima.altura, t.altura) * 0.55 {
                ultima.trechos.append(t)
                ultima.trechos.sort { $0.x < $1.x }
                linhas[linhas.count - 1] = ultima
            } else {
                linhas.append(Linha(trechos: [t]))
            }
        }
        return linhas
    }

    // MARK: Compras de um print

    static func compras(em linhas: [Linha], dataInicial: (Int, Int, Int?)? = nil,
                        hoje: Date = Date()) -> ([Lida], (Int, Int, Int?)?) {
        var resultado: [Lida] = []
        var dataAtual = dataInicial
        var usadas = Set<Int>()

        for (i, linha) in linhas.enumerated() {
            guard let (valor, sinal, indiceTrecho, antesNoTrecho) = valorDaLinha(linha) else {
                // Linha sem valor: pode ser o título de um dia ("12 de dezembro").
                if let d = data(em: linha.texto, aceitarNumerica: true, hoje: hoje) { dataAtual = d; usadas.insert(i) }
                continue
            }
            usadas.insert(i)

            // Data na própria linha (no começo dela) vale só para esta compra.
            let primeiro = linha.trechos.first?.texto ?? ""
            let dataDaLinha = data(em: primeiro, aceitarNumerica: true, hoje: hoje)
                ?? data(em: linha.texto, aceitarNumerica: false, hoje: hoje)

            // Nome: o texto à esquerda do valor, sem datas, horas e rótulos genéricos.
            let partes = linha.trechos.prefix(indiceTrecho).map(\.texto) + [antesNoTrecho]
            var descricao = limpar(partes.joined(separator: " "))
            var parcela = Self.parcela(em: linha.texto)

            if descricao.isEmpty || generico(descricao) {
                // Layout em duas linhas: o nome fica na linha de cima.
                var j = i - 1
                while j >= 0, i - j <= 2 {
                    if !usadas.contains(j), valorDaLinha(linhas[j]) == nil,
                       data(em: linhas[j].texto, aceitarNumerica: true, hoje: hoje) == nil {
                        let candidato = limpar(linhas[j].texto)
                        if !candidato.isEmpty, !generico(candidato) {
                            descricao = candidato
                            parcela = parcela ?? Self.parcela(em: linhas[j].texto)
                            usadas.insert(j)
                            break
                        }
                    }
                    j -= 1
                }
            }
            // A linha de baixo costuma trazer "Parcela 2 de 10" ou "Compra no crédito".
            if i + 1 < linhas.count, valorDaLinha(linhas[i + 1]) == nil {
                if parcela == nil, let p = Self.parcela(em: linhas[i + 1].texto) {
                    parcela = p
                    usadas.insert(i + 1)
                }
                if descricao.isEmpty || generico(descricao) {
                    let candidato = limpar(linhas[i + 1].texto)
                    if !candidato.isEmpty, !generico(candidato),
                       data(em: linhas[i + 1].texto, aceitarNumerica: true, hoje: hoje) == nil {
                        descricao = candidato
                        usadas.insert(i + 1)
                    }
                }
            }

            guard !descricao.isEmpty, !ehResumo(descricao), !ehResumo(linha.texto) else { continue }
            guard let (dia, mes, ano) = dataDaLinha ?? dataAtual else { continue }
            let (texto, pDesc, nDesc) = LeitorFatura.separarParcela(descricao)
            resultado.append(Lida(dia: dia, mes: mes, ano: ano, descricao: texto, centavos: valor, sinal: sinal,
                                  parcela: parcela?.0 ?? pDesc, totalParcelas: parcela?.1 ?? nDesc))
        }
        return (resultado, dataAtual)
    }

    // MARK: Valor

    private static let regexValor = try! NSRegularExpression(
        pattern: #"([-−+]\s*)?(?:R\$\s*)?([-−]\s*)?(\d{1,3}(?:[.\s]\d{3})*,\d{2})(?![\d])"#)

    /// O valor mais à direita da linha: (centavos, sinal, índice do trecho, texto antes dele no trecho).
    static func valorDaLinha(_ linha: Linha) -> (Int, Character?, Int, String)? {
        for (k, trecho) in linha.trechos.enumerated().reversed() {
            let t = trecho.texto
            let ns = NSRange(t.startIndex..., in: t)
            guard let m = regexValor.matches(in: t, range: ns).last,
                  let rNum = Range(m.range(at: 3), in: t),
                  let inteiro = Range(m.range, in: t) else { continue }
            // "10,00%" não é dinheiro.
            if t[inteiro.upperBound...].trimmingCharacters(in: .whitespaces).hasPrefix("%") { continue }
            let numero = t[rNum].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
            guard let c = LeitorFatura.centavos(numero), c > 0 else { continue }
            var sinal: Character?
            for g in [1, 2] {
                if let r = Range(m.range(at: g), in: t), let s = t[r].trimmingCharacters(in: .whitespaces).first {
                    sinal = s == "−" ? "-" : s
                }
            }
            return (c, sinal, k, String(t[..<inteiro.lowerBound]))
        }
        return nil
    }

    // MARK: Datas

    private static let meses = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
    private static let regexDataExtenso = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})\s*(?:de\s+)?(jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-z]*\.?(?:\s*(?:de\s+)?(20\d{2}))?"#)
    private static let regexDataNumerica = try! NSRegularExpression(
        pattern: #"^\s*(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#)

    /// "12 de dez", "12 DEZ 2026", "12/12", "12/12/2026", "Hoje", "Ontem".
    /// A forma numérica só vale quando começa o texto (para não confundir com "2/10" de parcela).
    static func data(em texto: String, aceitarNumerica: Bool, hoje: Date = Date()) -> (Int, Int, Int?)? {
        let t = TextMatch.dobrar(texto)
        let ns = NSRange(t.startIndex..., in: t)
        if let m = regexDataExtenso.firstMatch(in: t, range: ns),
           let rd = Range(m.range(at: 1), in: t), let rm = Range(m.range(at: 2), in: t),
           let d = Int(t[rd]), let mes = meses.firstIndex(of: String(t[rm])), (1...31).contains(d) {
            let ano = Range(m.range(at: 3), in: t).flatMap { Int(t[$0]) }
            return (d, mes + 1, ano)
        }
        if aceitarNumerica, let m = regexDataNumerica.firstMatch(in: t, range: ns),
           let rd = Range(m.range(at: 1), in: t), let rm = Range(m.range(at: 2), in: t),
           let d = Int(t[rd]), let mes = Int(t[rm]), (1...31).contains(d), (1...12).contains(mes) {
            var ano = Range(m.range(at: 3), in: t).flatMap { Int(t[$0]) }
            if let a = ano, a < 100 { ano = 2000 + a }
            return (d, mes, ano)
        }
        let palavras = Set(t.split(whereSeparator: { !$0.isLetter }).map(String.init))
        let cal = BillCycle.calendario
        for (palavra, dias) in [("hoje", 0), ("ontem", -1)] where palavras.contains(palavra) {
            guard let dt = cal.date(byAdding: .day, value: dias, to: hoje) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: dt)
            if let d = c.day, let m = c.month { return (d, m, c.year) }
        }
        return nil
    }

    // MARK: Textos

    /// Tira datas, horas, valores e "cartão final 1234" do nome da compra.
    static func limpar(_ texto: String) -> String {
        var t = texto
        let padroes = [
            #"(?i)(?<!\d)\d{1,2}\s*(?:de\s+)?(?:jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-zç]*\.?(?:\s*(?:de\s+)?20\d{2})?"#,
            #"^\s*\d{1,2}/\d{1,2}(?:/\d{2,4})?\b"#,
            #"\b\d{1,2}:\d{2}\b"#,
            #"(?i)\bparcela\s*\d{1,2}\s*(?:de|/)\s*\d{1,2}\b"#,
            #"(?i)\b(?:cart[aã]o\s*)?final\s*\d{4}\b"#,
            #"[-−+]?\s*R\$\s*[\d.,]*"#,
            #"[•·|>›]"#
        ]
        for p in padroes {
            t = t.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        return t.split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–:,."))
    }

    private static let rotulosGenericos: Set<String> = [
        "compra", "compra no credito", "compra no cartao", "compra aprovada", "compra parcelada",
        "credito", "debito", "a vista", "nacional", "internacional", "cartao", "cartao fisico",
        "cartao virtual", "cartao adicional", "parcelado", "aprovada", "concluida", "pendente"
    ]

    static func generico(_ texto: String) -> Bool {
        rotulosGenericos.contains(TextMatch.dobrar(texto).trimmingCharacters(in: .whitespaces))
    }

    /// Linhas de resumo da tela, que não são compras.
    static func ehResumo(_ texto: String) -> Bool {
        let t = TextMatch.dobrar(texto)
        // "Limite convertido em saldo" (Nubank) é uma cobrança no cartão, não um resumo.
        if t.contains("convertido") { return false }
        let chaves = ["total", "limite", "saldo", "minimo", "disponivel", "fatura", "vencimento",
                      "fechamento", "pagamento", "pagto", "pagar ", "valor a pagar"]
        return chaves.contains { t.contains($0) }
    }

    /// "Parcela 2 de 10", "Parcela 2/10", "2 de 10" ou "2/10" (sozinho no fim).
    static func parcela(em texto: String) -> (Int, Int)? {
        let t = TextMatch.dobrar(texto)
        let padroes = [#"parcela\s*(\d{1,2})\s*(?:de|/)\s*(\d{1,2})"#, #"(?<![\d/])(\d{1,2})\s*(?:de|/)\s*(\d{1,2})\s*$"#]
        for p in padroes {
            guard let r = try? NSRegularExpression(pattern: p),
                  let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
                  let a = Range(m.range(at: 1), in: t), let b = Range(m.range(at: 2), in: t),
                  let x = Int(t[a]), let n = Int(t[b]), n > 1, x >= 1, x <= n else { continue }
            return (x, n)
        }
        return nil
    }

    // MARK: Juntar prints

    /// Prints seguidos costumam repetir algumas compras (o fim de um é o começo do outro).
    /// Tira só essa sobreposição; compras iguais de verdade dentro de um print ficam.
    /// Aceita até 2 compras cortadas na borda (no fim de um print ou no começo do outro),
    /// que podem ter sido lidas pela metade.
    static func juntar(_ listas: [[Lida]]) -> [Lida] {
        func chave(_ l: Lida) -> String { "\(l.dia)/\(l.mes)|\(l.centavos)|\(TextMatch.chave(l.descricao))" }
        var junto: [Lida] = []
        for lista in listas {
            let a = junto.map(chave), b = lista.map(chave)
            var melhor: (k: Int, cortaFim: Int, pulaInicio: Int)?
            for cortaFim in 0...min(2, a.count) {
                for pulaInicio in 0...min(2, b.count) {
                    let fim = Array(a.dropLast(cortaFim)), inicio = Array(b.dropFirst(pulaInicio))
                    // Com borda cortada, exige 2 compras iguais seguidas (1 só pode ser coincidência).
                    let minimo = (cortaFim + pulaInicio) == 0 ? 1 : 2
                    for k in stride(from: min(fim.count, inicio.count), through: minimo, by: -1)
                    where Array(fim.suffix(k)) == Array(inicio.prefix(k)) {
                        if k > (melhor?.k ?? 0) { melhor = (k, cortaFim, pulaInicio) }
                        break
                    }
                }
            }
            if let m = melhor {
                junto = Array(junto.dropLast(m.cortaFim)) + lista.dropFirst(m.pulaInicio + m.k)
            } else {
                junto += lista
            }
        }
        return junto
    }

    // MARK: Sinais e datas finais

    /// Compras ficam positivas. O sinal mais comum na tela é o das compras; um sinal
    /// diferente (ex.: "+ R$ 30,00") é crédito. Pagamentos da fatura saem.
    static func normalizar(_ lidas: [Lida], hoje: Date = Date()) -> [CompraArquivo] {
        let contagem = Dictionary(lidas.map { ($0.sinal.map(String.init) ?? "", 1) }, uniquingKeysWith: +)
        let sinalDasCompras = contagem.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? ""
        let cal = BillCycle.calendario
        return lidas.compactMap { l in
            let texto = TextMatch.dobrar(l.descricao)
            if texto.contains("pagamento") || texto.contains("pgto") { return nil }
            let credito = ["estorno", "reembolso", "cashback", "devolucao"].contains { texto.contains($0) }
                || (l.sinal != nil && (l.sinal.map(String.init) ?? "") != sinalDasCompras)
            // Sem ano na tela: o ano mais recente que não fique no futuro.
            var ano = l.ano ?? (cal.component(.year, from: hoje))
            guard var data = cal.date(from: DateComponents(year: ano, month: l.mes, day: l.dia, hour: 12)) else { return nil }
            if l.ano == nil, data > hoje.addingTimeInterval(2 * 86_400) {
                ano -= 1
                guard let d = cal.date(from: DateComponents(year: ano, month: l.mes, day: l.dia, hour: 12)) else { return nil }
                data = d
            }
            return CompraArquivo(data: data, descricao: l.descricao, valorCentavos: credito ? -l.centavos : l.centavos,
                                 parcela: l.parcela, totalParcelas: l.totalParcelas, idBanco: nil)
        }
    }

    // MARK: Cartão e mês

    /// "Vencimento 10/01/2027", "vence em 10 de jan" → mês da fatura. Sem ano, o mais próximo de hoje.
    static func mesDoVencimento(_ textos: [String], hoje: Date = Date()) -> String? {
        let cal = BillCycle.calendario
        for linha in textos {
            let t = TextMatch.dobrar(linha)
            guard let r = t.range(of: "venc") else { continue }
            let resto = String(t[r.upperBound...]).replacingOccurrences(of: #"^[a-z]*\s*(?:em|dia)?\s*:?\s*"#, with: "",
                                                                       options: .regularExpression)
            guard let (_, m, a) = data(em: resto, aceitarNumerica: true, hoje: hoje) else { continue }
            if let a { return String(format: "%04d-%02d", a, m) }
            let anoHoje = cal.component(.year, from: hoje)
            let mesHoje = cal.component(.month, from: hoje)
            // Escolhe o ano que deixa o vencimento mais perto de hoje.
            let candidatos = [anoHoje - 1, anoHoje, anoHoje + 1]
            let ano = candidatos.min { abs(($0 * 12 + m) - (anoHoje * 12 + mesHoje)) < abs(($1 * 12 + m) - (anoHoje * 12 + mesHoje)) } ?? anoHoje
            return String(format: "%04d-%02d", ano, m)
        }
        return nil
    }

    static func banco(_ textos: [String]) -> String? {
        let t = " " + textos.map(TextMatch.dobrar).joined(separator: " ") + " "
        for (chave, nome) in [("inter", "Inter"), ("nubank", "Nubank"), ("itau", "Itaú"), ("bradesco", "Bradesco"),
                              ("santander", "Santander"), ("c6", "C6"), ("caixa", "Caixa"), ("picpay", "PicPay")] {
            if t.range(of: #"\b"# + chave + #"\b"#, options: .regularExpression) != nil { return nome }
        }
        return nil
    }

    static func final4(_ textos: [String]) -> String? {
        for linha in textos {
            if let r = linha.range(of: #"(?i)final\s*(\d{4})\b"#, options: .regularExpression) {
                let digitos = linha[r].filter(\.isNumber)
                if digitos.count == 4 { return String(digitos) }
            }
        }
        return nil
    }
}
