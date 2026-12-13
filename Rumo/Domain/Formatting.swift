import Foundation

/// Textos de dinheiro e datas, sempre em português do Brasil.
enum Fmt {
    private static let moeda: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.numberStyle = .currency
        f.currencySymbol = "R$"
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    /// 48630 → "R$ 486,30"
    static func reais(_ centavos: Int) -> String {
        let valor = NSDecimalNumber(value: centavos).dividing(by: 100)
        return (moeda.string(from: valor) ?? "R$ \(centavos / 100)")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// Texto falado: "486 reais e 30 centavos".
    static func reaisFalado(_ centavos: Int) -> String {
        let r = abs(centavos) / 100, c = abs(centavos) % 100
        let reais = r == 1 ? "1 real" : "\(r) reais"
        return c == 0 ? reais : "\(reais) e \(c) centavos"
    }

    private static let dia: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = BillCycle.calendario.timeZone
        f.dateFormat = "d 'de' MMMM"
        return f
    }()

    private static let hora: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = BillCycle.calendario.timeZone
        f.dateFormat = "H'h'mm"
        return f
    }()

    private static let diaSemana: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = BillCycle.calendario.timeZone
        f.dateFormat = "EEEE, d 'de' MMMM"
        return f
    }()

    static func data(_ d: Date) -> String { dia.string(from: d) }

    static func hoje(_ d: Date = Date()) -> String {
        let t = diaSemana.string(from: d)
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// "hoje às 7h05", "ontem às 22h10" ou "3 de dezembro às 7h05".
    static func quando(_ d: Date, agora: Date = Date()) -> String {
        let cal = BillCycle.calendario
        let h = hora.string(from: d).replacingOccurrences(of: "h00", with: "h")
        if cal.isDate(d, inSameDayAs: agora) { return "hoje às \(h)" }
        if let ontem = cal.date(byAdding: .day, value: -1, to: agora), cal.isDate(d, inSameDayAs: ontem) {
            return "ontem às \(h)"
        }
        return "\(data(d)) às \(h)"
    }

    /// Centavos a partir de um Decimal (arredonda na 2ª casa).
    static func centavos(_ valor: Decimal) -> Int {
        var v = valor * 100
        var arredondado = Decimal()
        NSDecimalRound(&arredondado, &v, 0, .plain)
        return NSDecimalNumber(decimal: arredondado).intValue
    }
}

/// Comparação de textos tolerante: sem acento, sem maiúsculas, sem números.
enum TextMatch {
    static func dobrar(_ texto: String) -> String {
        texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
    }

    /// Palavras "de verdade" de um texto (3+ letras, sem números e sem palavras vazias).
    static func palavras(_ texto: String) -> [String] {
        let vazias: Set<String> = ["de", "da", "do", "das", "dos", "com", "para", "pra", "por", "que", "uma", "the",
                                   "loja", "ltda", "comercio", "sa", "me", "eireli", "pag", "compra"]
        return dobrar(texto)
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count >= 3 && !vazias.contains($0) }
    }

    /// Como a palavra soa, para nomes escritos de jeitos diferentes:
    /// Matheus = Mateus, Rafaella = Rafaela, Luiz = Luis, Kátia = Cátia, Thaís = Taís.
    /// Os dígrafos do português (ch, lh, nh) ficam como estão.
    static func som(_ palavra: String) -> String {
        var p = dobrar(palavra)
        for (de, para) in [("ph", "f"), ("th", "t"), ("y", "i"), ("w", "v"), ("k", "c")] {
            p = p.replacingOccurrences(of: de, with: para)
        }
        if p.hasPrefix("h") { p.removeFirst() }
        if p.hasSuffix("z") { p = String(p.dropLast()) + "s" }
        // Letras repetidas viram uma só (mas "rr" e "ss" também, sem prejuízo para nomes).
        var saida = ""
        for c in p where c != saida.last { saida.append(c) }
        return saida
    }

    /// Dois nomes que soam igual, ou que diferem em uma letra (quando são longos),
    /// como acontece quando o reconhecimento de voz erra um pouco.
    static func parecidos(_ a: String, _ b: String) -> Bool {
        let x = som(a), y = som(b)
        if x == y { return true }
        guard min(x.count, y.count) >= 5, abs(x.count - y.count) <= 1 else { return false }
        return distancia(Array(x), Array(y)) <= 1
    }

    private static func distancia(_ a: [Character], _ b: [Character]) -> Int {
        var anterior = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var atual = [i] + Array(repeating: 0, count: b.count)
            for j in 1...max(b.count, 1) where !b.isEmpty {
                atual[j] = min(anterior[j] + 1, atual[j - 1] + 1, anterior[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            anterior = atual
        }
        return anterior[b.count]
    }

    /// Chave de um estabelecimento: as 2 primeiras palavras ("supermercado bom").
    static func chave(_ descricao: String) -> String {
        palavras(descricao).prefix(2).joined(separator: " ")
    }
}
