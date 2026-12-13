import Foundation

/// Regras de divisão de um gasto. Tudo em centavos inteiros: assim a soma das
/// partes fecha exatamente com o valor do gasto, sem sobrar meio centavo.
enum SplitCalculator {

    enum Conferencia: Equatable {
        case fecha
        case falta(Int)   // centavos (ou pontos percentuais) que faltam distribuir
        case passou(Int)  // centavos (ou pontos percentuais) a mais
    }

    /// Um gasto inteiro para uma pessoa.
    static func unico(total: Int, para pessoa: UUID) -> [Parte] {
        [Parte(familiarID: pessoa, valorCentavos: total, percentual: 100)]
    }

    /// Partes iguais. O centavo que sobra vai para as primeiras pessoas da lista,
    /// um para cada (R$ 10,00 ÷ 3 = 3,34 + 3,33 + 3,33).
    static func iguais(total: Int, pessoas: [UUID]) -> [Parte] {
        let unicas = pessoas.uniqued()
        guard !unicas.isEmpty else { return [] }
        let sinal = total < 0 ? -1 : 1
        let absoluto = abs(total)
        let base = absoluto / unicas.count
        let sobra = absoluto % unicas.count
        let pb = 100 / unicas.count
        let ps = 100 % unicas.count
        return unicas.enumerated().map { i, id in
            Parte(familiarID: id,
                  valorCentavos: sinal * (base + (i < sobra ? 1 : 0)),
                  percentual: pb + (i < ps ? 1 : 0))
        }
    }

    /// Porcentagens escolhidas (ex.: 70 e 30). Só vale se somarem 100.
    /// O arredondamento é corrigido na maior parte, para a soma fechar.
    static func porPercentual(total: Int, percentuais: [(UUID, Int)]) -> [Parte]? {
        guard !percentuais.isEmpty,
              percentuais.allSatisfy({ $0.1 >= 0 }),
              percentuais.reduce(0, { $0 + $1.1 }) == 100 else { return nil }
        var partes = percentuais.map { id, p in
            Parte(familiarID: id,
                  valorCentavos: Int((Double(total) * Double(p) / 100).rounded()),
                  percentual: p)
        }
        let diferenca = total - partes.reduce(0) { $0 + $1.valorCentavos }
        if diferenca != 0, let maior = partes.indices.max(by: { abs(partes[$0].valorCentavos) < abs(partes[$1].valorCentavos) }) {
            partes[maior].valorCentavos += diferenca
        }
        return partes
    }

    /// Valores em reais escolhidos. Só vale se somarem o total.
    static func porValores(total: Int, valores: [(UUID, Int)]) -> [Parte]? {
        guard !valores.isEmpty, conferirValores(total: total, valores: valores.map(\.1)) == .fecha else { return nil }
        return valores.map { Parte(familiarID: $0.0, valorCentavos: $0.1, percentual: nil) }
    }

    static func conferirValores(total: Int, valores: [Int]) -> Conferencia {
        let soma = valores.reduce(0, +)
        if soma == total { return .fecha }
        return abs(soma) < abs(total) ? .falta(abs(total - soma)) : .passou(abs(soma - total))
    }

    static func conferirPercentuais(_ percentuais: [Int]) -> Conferencia {
        let soma = percentuais.reduce(0, +)
        if soma == 100 { return .fecha }
        return soma < 100 ? .falta(100 - soma) : .passou(soma - 100)
    }

    /// Confere se uma divisão pronta é válida para o valor do gasto.
    static func valida(_ partes: [Parte], total: Int) -> Bool {
        !partes.isEmpty
            && partes.map(\.familiarID).uniqued().count == partes.count
            && partes.reduce(0, { $0 + $1.valorCentavos }) == total
    }
}

extension Array where Element: Hashable {
    /// Remove repetidos mantendo a ordem.
    func uniqued() -> [Element] {
        var vistos = Set<Element>()
        return filter { vistos.insert($0).inserted }
    }
}
