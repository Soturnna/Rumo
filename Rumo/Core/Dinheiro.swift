import Foundation

/// Dinheiro sempre em centavos (Int). Nunca Double.
enum Dinheiro {
    /// Teto de um valor digitado: R$ 999.999.999,99.
    static let maximo = 99_999_999_999

    /// Lê um valor digitado em pt-BR, sem arredondar:
    /// "1.234,56" → 123456 · "35,9" → 3590 · "R$ 10" → 1000.
    /// Recusa fração de centavo ("1,234"), sinais, letras e valores acima do teto.
    static func ler(_ texto: String) -> Int? {
        var t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("R$") { t = String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        t = t.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }

        let partes = t.split(separator: ",", omittingEmptySubsequences: false)
        guard partes.count <= 2 else { return nil }
        let inteiraBruta = String(partes[0])
        let fracao = partes.count == 2 ? String(partes[1]) : ""
        guard fracao.count <= 2, fracao.allSatisfy(\.isNumber) else { return nil }

        // Pontos só como separador de milhar, em grupos de 3: "1.234.567".
        let grupos = inteiraBruta.split(separator: ".", omittingEmptySubsequences: false)
        if grupos.count > 1 {
            guard let primeiro = grupos.first, (1...3).contains(primeiro.count),
                  grupos.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        }
        let inteira = grupos.joined()
        guard !(inteira.isEmpty && fracao.isEmpty), inteira.count <= 12 else { return nil }

        let reais = inteira.isEmpty ? 0 : Int(inteira)
        let cent = fracao.isEmpty ? 0 : (Int(fracao) ?? 0) * (fracao.count == 1 ? 10 : 1)
        guard let reais else { return nil }
        let (r1, o1) = reais.multipliedReportingOverflow(by: 100)
        let (total, o2) = r1.addingReportingOverflow(cent)
        guard !o1, !o2, total <= maximo else { return nil }
        return total
    }

    /// 123456 → "R$ 1.234,56"; negativo → "−R$ 12,00".
    static func texto(_ centavos: Int, sinal: Bool = false) -> String {
        let p = partes(centavos)
        let prefixo = centavos < 0 ? "−" : (sinal && centavos > 0 ? "+" : "")
        return "\(prefixo)R$ \(p.inteiro),\(p.centavos)"
    }

    /// Para campos de edição: 123456 → "1.234,56".
    static func campo(_ centavos: Int) -> String {
        let p = partes(centavos)
        return "\(p.inteiro),\(p.centavos)"
    }

    static func partes(_ centavos: Int) -> (inteiro: String, centavos: String) {
        let absoluto = centavos.magnitude
        var texto = String(absoluto / 100)
        var agrupado = ""
        while texto.count > 3 {
            agrupado = "." + String(texto.suffix(3)) + agrupado
            texto = String(texto.dropLast(3))
        }
        let resto = absoluto % 100
        return (texto + agrupado, resto < 10 ? "0\(resto)" : "\(resto)")
    }

    /// Divide um total em `n` partes que somam exatamente o total;
    /// os centavos que sobram vão para as primeiras: 10000 / 3 → [3334, 3333, 3333].
    static func dividir(_ total: Int, em n: Int) -> [Int] {
        guard n > 0 else { return [] }
        let base = total / n
        let resto = total - base * n
        return (0..<n).map { $0 < resto ? base + 1 : base }
    }
}
