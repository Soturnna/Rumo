import Foundation

/// Etapa 14 · Meta da mudança: esforço mensal até o mês desejado e chegada no ritmo observado.
struct SituacaoMeta: Hashable {
    enum Prazo: Hashable { case semAlvo, vencido, mesAtual, futuro(meses: Int) }
    enum Ritmo: Hashable {
        /// Média líquida dos últimos meses completos (inclui meses sem aporte).
        case observado(valor: Int, meses: Int, de: Competencia, ate: Competencia)
        /// Hipótese digitada por você (ainda não há meses completos).
        case manual(Int)
        case insuficiente

        var valor: Int? {
            switch self {
            case .observado(let v, _, _, _): return v
            case .manual(let v): return v
            case .insuficiente: return nil
            }
        }
    }

    var total: Int
    var reservado: Int
    var restante: Int
    /// Saldo das contas menos o que está reservado para a meta.
    var livre: Int
    var prazo: Prazo
    /// Quanto guardar por mês até o mês desejado (teto em centavos) e o valor do último mês (ajuste).
    var esforcoMensal: Int?
    var ultimoMes: Int?
    var ritmo: Ritmo
    /// Meses até chegar no ritmo atual (nil = sem data: ritmo zero ou negativo, ou sem ritmo).
    var mesesAteChegar: Int?
    var chegada: Competencia?
    var atingida: Bool { restante == 0 && total > 0 }
}

extension EstadoPessoal {
    var reservadoMeta: Int {
        guard let meta else { return 0 }
        return meta.inicial + movimentosMeta.reduce(0) { $0 + $1.assinado }
    }

    func situacaoMeta(hoje: DiaCivil = .hoje()) -> SituacaoMeta? {
        guard let meta else { return nil }
        let atual = hoje.competencia
        let reservado = reservadoMeta
        let restante = max(meta.total - reservado, 0)

        var prazo = SituacaoMeta.Prazo.semAlvo
        var esforco: Int?, ultimo: Int?
        if let alvo = meta.mesAlvo {
            let n = Self.mesesEntre(atual, alvo)  // do próximo mês até o alvo, inclusive
            if n < 0 { prazo = .vencido } else if n == 0 { prazo = .mesAtual } else {
                prazo = .futuro(meses: n)
                if restante > 0 {
                    let m = (restante + n - 1) / n
                    esforco = m
                    ultimo = restante - m * (n - 1)
                }
            }
        }

        // Ritmo: últimos até 3 meses completos desde que a meta existe (o mês da criação é parcial).
        let primeiroCompleto = meta.criadaEm.competencia.deslocar(1)
        let ultimoCompleto = atual.deslocar(-1)
        var ritmo = SituacaoMeta.Ritmo.insuficiente
        if primeiroCompleto <= ultimoCompleto {
            let inicioJanela = max(primeiroCompleto, ultimoCompleto.deslocar(-2))
            let qtd = Self.mesesEntre(inicioJanela, ultimoCompleto) + 1
            let soma = movimentosMeta.filter { $0.dia.competencia >= inicioJanela && $0.dia.competencia <= ultimoCompleto }
                .reduce(0) { $0 + $1.assinado }
            ritmo = .observado(valor: soma / qtd, meses: qtd, de: inicioJanela, ate: ultimoCompleto)
        } else if let manual = meta.ritmoManual {
            ritmo = .manual(manual)
        }

        var meses: Int?, chegada: Competencia?
        if restante == 0 { meses = 0; chegada = atual } else if let r = ritmo.valor, r > 0 {
            let m = (restante + r - 1) / r
            meses = m
            chegada = atual.deslocar(m)
        }
        return SituacaoMeta(total: meta.total, reservado: reservado, restante: restante, livre: saldoTotal - reservado,
                            prazo: prazo, esforcoMensal: esforco, ultimoMes: ultimo, ritmo: ritmo,
                            mesesAteChegar: meses, chegada: chegada)
    }

    static func mesesEntre(_ a: Competencia, _ b: Competencia) -> Int {
        (b.ano * 12 + b.mes) - (a.ano * 12 + a.mes)
    }
}
