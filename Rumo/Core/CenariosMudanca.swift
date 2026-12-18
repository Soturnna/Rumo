import Foundation

/// Etapa 16 · O que antecipa a mudança. Simulação pura: nada é gravado.
struct AlteracaoCenario: Hashable, Identifiable {
    enum Origem: String, Hashable { case reserva, caixa }
    enum Tipo: Hashable {
        /// Corta um gasto: soma `valor` ao ritmo a partir do mês `aPartirDe` (1 = próximo mês).
        case corte(valor: Int, aPartirDe: Int)
        /// Uma dívida termina: a parcela volta para você a partir do mês `aPartirDe`.
        case parcelaLiberada(valor: Int, aPartirDe: Int)
        /// Quitar uma dívida antes: paga `valorQuitacao` no mês `noMes` e a parcela fica livre depois.
        case quitarAntes(valorQuitacao: Int, parcela: Int, noMes: Int, origem: Origem)
    }
    /// Identifica a origem (achado de gasto ou dívida): a mesma origem não entra duas vezes.
    var id: String
    var titulo: String
    var tipo: Tipo
}

struct ResultadoCenario: Hashable {
    var meses: Int?
    var chegada: Competencia?
    /// Linha mês a mês: quanto ainda falta no fim de cada mês.
    var falta: [Int]
    var alertas: [String]
    var memoria: [String]
}

enum CenariosMudanca {
    static let limite = 600

    static func calcular(restante: Int, reservado: Int, ritmo: Int, alteracoes: [AlteracaoCenario], inicio: Competencia,
                         livreHoje: Int = .max) -> ResultadoCenario {
        var alertas: [String] = [], memoria: [String] = []
        // Mesma origem uma vez só (um corte ou uma dívida não conta em dobro).
        var vistos = Set<String>()
        let lista = alteracoes.filter { vistos.insert($0.id).inserted }
        if lista.count < alteracoes.count { alertas.append("Uma mesma mudança foi escolhida duas vezes; contei uma vez.") }

        memoria.append("Faltam \(Dinheiro.texto(restante)); ritmo de \(Dinheiro.texto(ritmo)) por mês.")
        var falta = restante
        var reserva = reservado
        var linha: [Int] = []
        if falta == 0 { return ResultadoCenario(meses: 0, chegada: inicio.deslocar(-1), falta: [], alertas: alertas, memoria: memoria) }

        for m in 1...limite {
            var mes = ritmo
            for a in lista {
                switch a.tipo {
                case .corte(let v, let k):
                    if m >= k { mes += v }
                case .parcelaLiberada(let v, let k):
                    if m >= k { mes += v }
                case .quitarAntes(let q, let p, let k, let origem):
                    if m == k {
                        switch origem {
                        case .reserva:
                            // O dinheiro da meta sai primeiro da reserva; o que faltar sai do caixa do mês.
                            let daReserva = min(q, reserva)
                            reserva -= daReserva
                            falta += daReserva
                            if q > daReserva {
                                mes -= q - daReserva
                                alertas.append("A reserva não cobre a quitação de \(a.titulo); \(Dinheiro.texto(q - daReserva)) saem do caixa do mês \(m).")
                            }
                        case .caixa:
                            mes -= q
                            if m == 1 && q > livreHoje {
                                alertas.append("O saldo livre de hoje não cobre a quitação de \(a.titulo).")
                            }
                        }
                    } else if m > k {
                        mes += p
                    }
                }
            }
            falta -= mes
            linha.append(max(falta, 0))
            if falta <= 0 {
                return ResultadoCenario(meses: m, chegada: inicio.deslocar(m - 1), falta: linha, alertas: alertas, memoria: memoria)
            }
            // Sem nada entrando e nada para liberar adiante: não há data.
            let aindaVem = lista.contains {
                switch $0.tipo {
                case .corte(let v, let k), .parcelaLiberada(let v, let k): return k > m && v > 0
                case .quitarAntes(_, let p, let k, _): return k >= m && p > 0
                }
            }
            if mes <= 0 && !aindaVem && m > 1 {
                alertas.append("Neste cenário o valor guardado por mês não é positivo: não há data de chegada.")
                return ResultadoCenario(meses: nil, chegada: nil, falta: linha, alertas: alertas, memoria: memoria)
            }
        }
        alertas.append("Mais de \(limite) meses: sem data.")
        return ResultadoCenario(meses: nil, chegada: nil, falta: linha, alertas: alertas, memoria: memoria)
    }
}
