import Foundation

/// Uma compra lida da fatura (arquivo OFX/CSV ou prints). Valores em centavos:
/// positivo = compra, negativo = estorno/crédito. Pagamentos da fatura ficam de fora.
struct CompraArquivo: Hashable {
    var data: Date
    var descricao: String
    var valorCentavos: Int
    var parcela: Int?
    var totalParcelas: Int?
    /// Id que o banco põe no OFX (FITID). Nil no CSV.
    var idBanco: String?
}

/// O que veio de um arquivo, pronto para a prévia.
struct FaturaArquivo {
    enum Formato: String { case ofx = "OFX", csv = "CSV", prints = "Prints" }
    var formato: Formato
    var nomeArquivo: String
    var compras: [CompraArquivo]
    /// Mês da fatura (vencimento) que o arquivo sugere, "AAAA-MM".
    var mesSugerido: String?
    /// Últimos 4 dígitos do cartão, quando o OFX informa.
    var final4: String?
    /// Banco reconhecido nos prints ("Inter"), para sugerir o cartão.
    var bancoSugerido: String? = nil
    /// Linhas com data ou valor que não deu para ler (aparecem na prévia, nunca somem em silêncio).
    var linhasRejeitadas = 0
    /// O arquivo veio com os sinais trocados (compras negativas) e o app inverteu.
    var sinaisInvertidos = false
    /// Mistura de sinais sem maioria clara: o app NÃO inverteu; a pessoa decide na prévia.
    var sinaisAmbiguos = false

    /// Troca o sinal de tudo (para quando a pessoa confirma que o banco usa o sinal ao contrário).
    func comSinaisTrocados() -> FaturaArquivo {
        var f = self
        f.compras = compras.map { var c = $0; c.valorCentavos = -c.valorCentavos; return c }
            .filter { !($0.valorCentavos < 0 && LeitorFatura.pareceUmPagamento($0)) }
        f.sinaisInvertidos.toggle()
        return f
    }

    var totalCentavos: Int { compras.reduce(0) { $0 + $1.valorCentavos } }
}

enum ErroArquivo: LocalizedError, Equatable {
    case formatoDesconhecido
    case semCompras
    case colunasNaoEncontradas
    case semComprasNosPrints

    var errorDescription: String? {
        switch self {
        case .formatoDesconhecido: return "Este arquivo não é OFX nem CSV."
        case .semCompras: return "Não encontrei nenhuma compra neste arquivo."
        case .colunasNaoEncontradas: return "Não achei as colunas de data, descrição e valor neste CSV."
        case .semComprasNosPrints: return "Não encontrei compras nesses prints. Tire o print da lista de compras da fatura, com as datas e os valores aparecendo."
        }
    }
}

/// Lê faturas de cartão em OFX ou CSV, dos formatos mais comuns dos bancos brasileiros.
enum LeitorFatura {
    static let limiteBytes = 5_000_000

    static func ler(_ dados: Data, nomeArquivo: String) throws -> FaturaArquivo {
        guard dados.count <= limiteBytes else { throw ErroArquivo.formatoDesconhecido }
        let texto = decodificar(dados)
        let ehOFX = texto.range(of: "<STMTTRN>", options: .caseInsensitive) != nil
            || nomeArquivo.lowercased().hasSuffix(".ofx")
        var fatura: FaturaArquivo
        if ehOFX {
            fatura = try lerOFX(texto, nomeArquivo: nomeArquivo)
        } else {
            fatura = try lerCSV(texto, nomeArquivo: nomeArquivo)
        }
        guard !fatura.compras.isEmpty else { throw ErroArquivo.semCompras }
        fatura.mesSugerido = mesDoNome(nomeArquivo) ?? mesPelasDatas(fatura.compras.map(\.data))
        return fatura
    }

    // MARK: Texto

    /// UTF-8 quando der; senão Windows-1252 (o padrão dos OFX de banco).
    static func decodificar(_ dados: Data) -> String {
        var d = dados
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }
        return String(data: d, encoding: .utf8)
            ?? String(data: d, encoding: .windowsCP1252)
            ?? String(decoding: d, as: UTF8.self)
    }

    // MARK: OFX

    static func lerOFX(_ texto: String, nomeArquivo: String) throws -> FaturaArquivo {
        let blocos = texto.components(separatedBy: "<STMTTRN>").dropFirst()
        guard !blocos.isEmpty else { throw ErroArquivo.formatoDesconhecido }
        var brutas: [CompraArquivo] = []
        var rejeitadas = 0
        var debitosNeg = 0, debitosPos = 0
        for bloco in blocos {
            let corpo = bloco.components(separatedBy: "</STMTTRN>").first ?? bloco
            guard let dataTexto = campo("DTPOSTED", em: corpo), let data = dataOFX(dataTexto),
                  let valorTexto = campo("TRNAMT", em: corpo), let centavos = centavos(valorTexto),
                  abs(centavos) <= Dinheiro.maximo else { rejeitadas += 1; continue }
            if campo("TRNTYPE", em: corpo)?.uppercased() == "DEBIT" {
                if centavos < 0 { debitosNeg += 1 } else if centavos > 0 { debitosPos += 1 }
            }
            let memo = campo("MEMO", em: corpo)
            let nome = campo("NAME", em: corpo)
            let descricao = [memo, nome].compactMap { $0 }.max { $0.count < $1.count } ?? "Compra"
            brutas.append(montar(data: data, descricao: descricao, centavos: centavos, idBanco: campo("FITID", em: corpo)))
        }
        let conta = campo("ACCTID", em: texto)?.filter(\.isNumber)
        // No OFX o tipo da linha diz o que é compra (DEBIT): o sinal dela decide, sem adivinhar pela maioria.
        var sinais = analisarSinais(brutas)
        if debitosNeg + debitosPos > 0 {
            let misturado = min(debitosNeg, debitosPos) * 3 >= debitosNeg + debitosPos
            sinais = (inverter: !misturado && debitosNeg > debitosPos, ambiguo: misturado)
        }
        var f = FaturaArquivo(formato: .ofx, nomeArquivo: nomeArquivo, compras: normalizar(brutas, inverter: sinais.inverter),
                              final4: conta.flatMap { $0.count >= 4 ? String($0.suffix(4)) : nil })
        f.linhasRejeitadas = rejeitadas
        f.sinaisInvertidos = sinais.inverter
        f.sinaisAmbiguos = sinais.ambiguo
        return f
    }

    /// Valor de uma etiqueta OFX: `<TAG>valor` (SGML) ou `<TAG>valor</TAG>` (XML).
    static func campo(_ tag: String, em texto: String) -> String? {
        guard let inicio = texto.range(of: "<\(tag)>", options: .caseInsensitive) else { return nil }
        let resto = texto[inicio.upperBound...]
        let fim = resto.firstIndex(where: { $0 == "<" || $0 == "\n" || $0 == "\r" }) ?? resto.endIndex
        let valor = resto[..<fim].trimmingCharacters(in: .whitespaces)
        return valor.isEmpty ? nil : decodificarEntidades(valor)
    }

    private static func decodificarEntidades(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    /// "20270105120000[-3:BRT]" → 5/1/2027 (meio-dia, para o fuso não mudar o dia).
    static func dataOFX(_ texto: String) -> Date? {
        let digitos = texto.prefix(8)
        guard digitos.count == 8, digitos.allSatisfy(\.isNumber),
              let a = Int(digitos.prefix(4)), let m = Int(digitos.dropFirst(4).prefix(2)),
              let d = Int(digitos.suffix(2)) else { return nil }
        return dia(a, m, d)
    }

    // MARK: CSV

    static func lerCSV(_ texto: String, nomeArquivo: String) throws -> FaturaArquivo {
        let linhas = texto.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let primeira = linhas.first else { throw ErroArquivo.semCompras }
        let separador = [";", "\t", ","].max { primeira.components(separatedBy: $0).count < primeira.components(separatedBy: $1).count } ?? ","
        let tabela = linhas.map { celulas($0, separador: Character(separador)) }

        // Cabeçalho: procura nas primeiras linhas a que nomeia data, descrição e valor.
        var colData: Int?, colDesc: Int?, colValor: Int?, inicio = 0
        for (i, linha) in tabela.prefix(10).enumerated() {
            let nomes = linha.map { TextMatch.dobrar($0).trimmingCharacters(in: .whitespaces) }
            let d = nomes.firstIndex { ["data", "date", "data da compra", "data compra", "data lancamento"].contains($0) || $0.hasPrefix("data") }
            let v = nomes.firstIndex { $0 == "valor" || $0 == "amount" || $0.hasPrefix("valor") || $0 == "value" }
            let t = nomes.firstIndex { ["descricao", "title", "historico", "estabelecimento", "lancamento", "description", "descrição"].contains($0) || $0.hasPrefix("descri") }
            if let d, let v, let t {
                colData = d; colValor = v; colDesc = t; inicio = i + 1
                break
            }
        }
        // Sem cabeçalho: adivinha pelas células da primeira linha.
        if colData == nil, let linha = tabela.first {
            colData = linha.firstIndex { dataCSV($0) != nil }
            colValor = linha.lastIndex { centavos($0) != nil && dataCSV($0) == nil }
            colDesc = linha.indices.first { $0 != colData && $0 != colValor && centavos(linha[$0]) == nil }
        }
        guard let cd = colData, let cv = colValor, let ct = colDesc else { throw ErroArquivo.colunasNaoEncontradas }

        var brutas: [CompraArquivo] = []
        var rejeitadas = 0
        for linha in tabela.dropFirst(inicio) {
            guard linha.count > max(cd, cv, ct), let data = dataCSV(linha[cd]), let c = centavos(linha[cv]),
                  abs(c) <= Dinheiro.maximo else { rejeitadas += 1; continue }
            brutas.append(montar(data: data, descricao: linha[ct], centavos: c, idBanco: nil))
        }
        let sinais = analisarSinais(brutas)
        var f = FaturaArquivo(formato: .csv, nomeArquivo: nomeArquivo, compras: normalizar(brutas, inverter: sinais.inverter),
                              final4: nil)
        f.linhasRejeitadas = rejeitadas
        f.sinaisInvertidos = sinais.inverter
        f.sinaisAmbiguos = sinais.ambiguo
        return f
    }

    /// Divide uma linha de CSV respeitando aspas ("Loja, filial" fica numa célula só).
    static func celulas(_ linha: String, separador: Character) -> [String] {
        var resultado: [String] = [], atual = "", entreAspas = false
        var i = linha.startIndex
        while i < linha.endIndex {
            let c = linha[i]
            if c == "\"" {
                let prox = linha.index(after: i)
                if entreAspas, prox < linha.endIndex, linha[prox] == "\"" { atual.append("\""); i = prox }
                else { entreAspas.toggle() }
            } else if c == separador && !entreAspas {
                resultado.append(atual.trimmingCharacters(in: .whitespaces)); atual = ""
            } else {
                atual.append(c)
            }
            i = linha.index(after: i)
        }
        resultado.append(atual.trimmingCharacters(in: .whitespaces))
        return resultado
    }

    /// "2027-01-05", "05/01/2027", "05/01/27", "05-01-2027".
    static func dataCSV(_ texto: String) -> Date? {
        let t = texto.trimmingCharacters(in: .whitespaces).prefix(10)
        let partes = t.split(whereSeparator: { $0 == "-" || $0 == "/" || $0 == "." }).compactMap { Int($0) }
        guard partes.count == 3 else { return nil }
        if String(t.prefix(4)).allSatisfy(\.isNumber), partes[0] > 1900 {
            return dia(partes[0], partes[1], partes[2])
        }
        let ano = partes[2] < 100 ? 2000 + partes[2] : partes[2]
        return dia(ano, partes[1], partes[0])
    }

    /// "R$ 1.234,56", "1,234.56", "-89.90", "(89,90)", "89,9" → centavos.
    static func centavos(_ texto: String) -> Int? {
        var t = texto.replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
            .trimmingCharacters(in: .whitespaces)
        var negativo = false
        if t.hasPrefix("(") && t.hasSuffix(")") { negativo = true; t = String(t.dropFirst().dropLast()) }
        if t.hasPrefix("-") { negativo.toggle(); t = String(t.dropFirst()) }
        if t.hasPrefix("+") { t = String(t.dropFirst()) }
        t = t.replacingOccurrences(of: " ", with: "")
        guard !t.isEmpty, t.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }), t.contains(where: \.isNumber) else { return nil }
        // O separador decimal é o último sinal, se tiver 1 ou 2 dígitos depois dele.
        if let ultimo = t.lastIndex(where: { $0 == "." || $0 == "," }) {
            let depois = t[t.index(after: ultimo)...]
            let inteiro = t[..<ultimo].filter(\.isNumber)
            if depois.count == 1 || depois.count == 2 {
                guard inteiro.count <= 12, let r = Int(inteiro.isEmpty ? "0" : String(inteiro)), let c = Int(depois) else { return nil }
                let valor = r * 100 + (depois.count == 1 ? c * 10 : c)
                return negativo ? -valor : valor
            }
            t = t.filter(\.isNumber)
        }
        guard t.count <= 12, let r = Int(t) else { return nil }
        return negativo ? -r * 100 : r * 100
    }

    // MARK: Ajustes comuns

    private static func montar(data: Date, descricao: String, centavos: Int, idBanco: String?) -> CompraArquivo {
        let (texto, p, n) = separarParcela(descricao)
        return CompraArquivo(data: data, descricao: texto, valorCentavos: centavos, parcela: p, totalParcelas: n,
                             idBanco: idBanco.map { String($0.prefix(80)) })
    }

    /// "Loja X - Parcela 2/3" ou "Loja X 02/03" → ("Loja X", 2, 3).
    static func separarParcela(_ descricao: String) -> (String, Int?, Int?) {
        let limpo = descricao.trimmingCharacters(in: .whitespacesAndNewlines)
        let padrao = #"\s*[-–]?\s*(?:parcela\s*)?(\d{1,2})\s*(?:/|de)\s*(\d{1,2})\s*$"#
        guard let regex = try? NSRegularExpression(pattern: padrao, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: limpo, range: NSRange(limpo.startIndex..., in: limpo)),
              let r1 = Range(m.range(at: 1), in: limpo), let r2 = Range(m.range(at: 2), in: limpo),
              let p = Int(limpo[r1]), let n = Int(limpo[r2]), n > 1, p >= 1, p <= n,
              let tudo = Range(m.range, in: limpo) else {
            return (String(limpo.prefix(120)), nil, nil)
        }
        let texto = String(limpo[..<tudo.lowerBound]).trimmingCharacters(in: .whitespaces)
        return (String((texto.isEmpty ? limpo : texto).prefix(120)), p, n)
    }

    static func pareceUmPagamento(_ c: CompraArquivo) -> Bool {
        let texto = TextMatch.dobrar(c.descricao)
        return texto.contains("pagamento") || texto.contains("pgto")
    }

    /// Cada banco usa um sinal. Só inverte com maioria clara (2/3 ou mais negativas);
    /// entre 1/3 e 2/3 é ambíguo: não inverte e avisa (a pessoa decide na prévia).
    static func analisarSinais(_ compras: [CompraArquivo]) -> (inverter: Bool, ambiguo: Bool) {
        let semPagamentos = compras.filter { !pareceUmPagamento($0) }
        guard !semPagamentos.isEmpty else { return (false, false) }
        let negativas = semPagamentos.filter { $0.valorCentavos < 0 }.count
        let total = semPagamentos.count
        if negativas * 3 >= total * 2 { return (true, false) }
        if negativas * 3 <= total { return (false, false) }
        return (false, total >= 3)
    }

    /// Compras ficam positivas e pagamentos da fatura saem.
    static func normalizar(_ compras: [CompraArquivo], inverter: Bool? = nil) -> [CompraArquivo] {
        let inverter = inverter ?? analisarSinais(compras).inverter
        return compras.compactMap { c in
            var n = c
            if inverter { n.valorCentavos = -c.valorCentavos }
            guard n.valorCentavos != 0 else { return nil }
            return n.valorCentavos < 0 && pareceUmPagamento(n) ? nil : n
        }
    }

    // MARK: Mês da fatura

    /// "Nubank_2027-01-10.ofx" ou "fatura-2027-01.csv" → "2027-01".
    static func mesDoNome(_ nome: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(20\d{2})[-_.]?(0[1-9]|1[0-2])"#),
              let m = regex.firstMatch(in: nome, range: NSRange(nome.startIndex..., in: nome)),
              let a = Range(m.range(at: 1), in: nome), let b = Range(m.range(at: 2), in: nome) else { return nil }
        return "\(nome[a])-\(nome[b])"
    }

    /// Sem data no nome: a fatura vence uns 10 dias depois da última compra.
    static func mesPelasDatas(_ datas: [Date]) -> String? {
        guard let ultima = datas.max(),
              let vence = BillCycle.calendario.date(byAdding: .day, value: 10, to: ultima) else { return nil }
        let c = BillCycle.calendario.dateComponents([.year, .month], from: vence)
        guard let a = c.year, let m = c.month else { return nil }
        return String(format: "%04d-%02d", a, m)
    }

    private static func dia(_ a: Int, _ m: Int, _ d: Int) -> Date? {
        guard (2000...2100).contains(a), (1...12).contains(m), (1...31).contains(d) else { return nil }
        return BillCycle.calendario.date(from: DateComponents(year: a, month: m, day: d, hour: 12))
    }
}
