import Foundation

/// Etapa 13 · Comparar estratégias de quitação (avalanche × bola de neve) com o mesmo orçamento mensal.
///
/// Simulação pura em cópias: nada é gravado. Modelo simplificado: juros mensais sobre o saldo no
/// início do mês (centésimos de %, arredondados ao centavo uma vez por dívida por mês, metade para cima),
/// depois os mínimos, depois a sobra vai para a dívida da vez.
enum EstrategiaQuitacao: String, CaseIterable, Identifiable, Hashable {
    case avalanche, bolaDeNeve
    var id: String { rawValue }
    var nome: String { self == .avalanche ? "Avalanche" : "Bola de neve" }
    var explicacao: String {
        self == .avalanche ? "Sobra vai para a maior taxa de juros." : "Sobra vai para o menor saldo."
    }
}

struct DividaSimulada: Hashable, Identifiable {
    var id: UUID
    var nome: String
    var saldo: Int
    /// Juros ao mês em centésimos de % (390 = 3,90%). 0 = sem juros.
    var taxaCentesimos: Int
    /// Mínimo acordado por mês (parcela).
    var minimo: Int
    /// Consignado: a parcela vem da folha; só recebe extra se o contrato permitir antecipar.
    var emFolha: Bool
    var podeAntecipar: Bool
    /// Desempate: dia do vencimento.
    var diaVencimento: Int
}

struct ResultadoSimulacao: Hashable {
    struct Mes: Hashable {
        var numero: Int
        var competencia: Competencia
        var saldos: [UUID: Int]
        var juros: Int
        var pago: Int
    }
    enum Parada: Hashable { case quitado, deficit(Int), naoDiminui, limiteMeses }

    var estrategia: EstrategiaQuitacao
    var meses: [Mes]
    var jurosTotal: Int
    var totalPago: Int
    /// Mês (1 = primeiro mês simulado) em que cada dívida zera.
    var quitacao: [UUID: Int]
    /// Ordem em que a sobra é direcionada.
    var ordem: [UUID]
    var parada: Parada

    var mesesAteQuitar: Int? { parada == .quitado ? meses.count : nil }
    var termino: Competencia? { parada == .quitado ? meses.last?.competencia : nil }
}

enum SimuladorDividas {
    static let limiteMeses = 600

    /// Juros de um mês: saldo × taxa, metade para cima, uma vez.
    static func juros(_ saldo: Int, taxaCentesimos: Int) -> Int {
        guard saldo > 0, taxaCentesimos > 0 else { return 0 }
        let produto = saldo * taxaCentesimos        // centavos × centésimos de %
        return (produto + 5_000) / 10_000           // ÷ 100 (%) ÷ 100 (centésimos), metade para cima
    }

    static func ordem(_ dividas: [DividaSimulada], _ e: EstrategiaQuitacao) -> [UUID] {
        dividas.sorted { a, b in
            switch e {
            case .avalanche:
                if a.taxaCentesimos != b.taxaCentesimos { return a.taxaCentesimos > b.taxaCentesimos }
            case .bolaDeNeve:
                if a.saldo != b.saldo { return a.saldo < b.saldo }
            }
            if a.diaVencimento != b.diaVencimento { return a.diaVencimento < b.diaVencimento }
            return a.id.uuidString < b.id.uuidString
        }.map(\.id)
    }

    /// `orcamento`: tudo o que vai para dívidas por mês (inclui o que é descontado em folha).
    static func simular(_ dividas: [DividaSimulada], orcamento: Int, estrategia: EstrategiaQuitacao,
                        inicio: Competencia) -> ResultadoSimulacao {
        var saldos = Dictionary(uniqueKeysWithValues: dividas.map { ($0.id, $0.saldo) })
        let porID = Dictionary(uniqueKeysWithValues: dividas.map { ($0.id, $0) })
        let ordemFixa = ordem(dividas, estrategia)
        var meses: [ResultadoSimulacao.Mes] = []
        var quitacao: [UUID: Int] = [:]
        var jurosTotal = 0, totalPago = 0
        var parada = ResultadoSimulacao.Parada.quitado

        if saldos.values.allSatisfy({ $0 == 0 }) {
            return ResultadoSimulacao(estrategia: estrategia, meses: [], jurosTotal: 0, totalPago: 0, quitacao: [:],
                                      ordem: ordemFixa, parada: .quitado)
        }
        var n = 0
        while saldos.values.contains(where: { $0 > 0 }) {
            n += 1
            if n > limiteMeses { parada = .limiteMeses; break }
            let antes = saldos.values.reduce(0, +)
            // 1) Juros no início do mês.
            var jurosMes = 0
            for d in dividas where saldos[d.id, default: 0] > 0 {
                let j = juros(saldos[d.id]!, taxaCentesimos: d.taxaCentesimos)
                saldos[d.id]! += j
                jurosMes += j
            }
            // 2) Mínimos.
            let devidos = dividas.filter { saldos[$0.id, default: 0] > 0 }
            let minimos = devidos.reduce(0) { $0 + min($1.minimo, saldos[$1.id]!) }
            if minimos > orcamento {
                parada = .deficit(minimos - orcamento)
                meses.append(.init(numero: n, competencia: inicio.deslocar(n - 1), saldos: saldos, juros: jurosMes, pago: 0))
                jurosTotal += jurosMes
                break
            }
            var pagoMes = 0
            for d in devidos {
                let p = min(d.minimo, saldos[d.id]!)
                saldos[d.id]! -= p
                pagoMes += p
            }
            // 3) Sobra (inclui mínimos de dívidas já quitadas) pela ordem da estratégia, realocando o que sobrar.
            var sobra = orcamento - minimos
            for id in ordemAtual(ordemFixa, porID: porID, saldos: saldos, estrategia: estrategia) where sobra > 0 {
                // Sem permissão de antecipar (ex.: consignado), só a parcela contratada.
                guard let d = porID[id], saldos[id, default: 0] > 0, d.podeAntecipar else { continue }
                let p = min(sobra, saldos[id]!)
                saldos[id]! -= p
                sobra -= p
                pagoMes += p
            }
            for d in dividas where saldos[d.id, default: 0] == 0 && quitacao[d.id] == nil && d.saldo > 0 { quitacao[d.id] = n }
            jurosTotal += jurosMes
            totalPago += pagoMes
            meses.append(.init(numero: n, competencia: inicio.deslocar(n - 1), saldos: saldos, juros: jurosMes, pago: pagoMes))
            let depois = saldos.values.reduce(0, +)
            if depois >= antes && depois > 0 { parada = .naoDiminui; break }
        }
        return ResultadoSimulacao(estrategia: estrategia, meses: meses, jurosTotal: jurosTotal, totalPago: totalPago,
                                  quitacao: quitacao, ordem: ordemFixa, parada: parada)
    }

    /// Bola de neve olha o saldo de cada mês (a menor dívida da vez); avalanche, a taxa (fixa).
    private static func ordemAtual(_ fixa: [UUID], porID: [UUID: DividaSimulada], saldos: [UUID: Int],
                                   estrategia: EstrategiaQuitacao) -> [UUID] {
        guard estrategia == .bolaDeNeve else { return fixa }
        let atuais = fixa.compactMap { id -> DividaSimulada? in
            guard var d = porID[id] else { return nil }
            d.saldo = saldos[id, default: 0]
            return d
        }
        return ordem(atuais, .bolaDeNeve)
    }
}

/// Quais dívidas entram na simulação e por quê as outras ficam de fora.
struct EntradaSimulacao: Hashable {
    var elegiveis: [DividaSimulada]
    /// Credor e motivo (sem taxa, sem parcela...).
    var foraDaConta: [(nome: String, motivo: String)]
    /// Parte do orçamento sugerido que é descontada em folha.
    var folha: Int
    var caixa: Int

    static func == (a: EntradaSimulacao, b: EntradaSimulacao) -> Bool {
        a.elegiveis == b.elegiveis && a.folha == b.folha && a.caixa == b.caixa && a.foraDaConta.map(\.nome) == b.foraDaConta.map(\.nome)
    }
    func hash(into h: inout Hasher) { h.combine(elegiveis); h.combine(folha); h.combine(caixa) }
}

extension EstadoPessoal {
    func entradaSimulacao(hoje: DiaCivil = .hoje()) -> EntradaSimulacao {
        var eleg: [DividaSimulada] = [], fora: [(String, String)] = []
        var folha = 0, caixa = 0
        for d in dividasAtivas {
            let s = situacao(d, hoje: hoje)
            guard s.saldo > 0 else { continue }
            let taxa: Int? = d.tipo == .pessoa && d.taxa == nil ? 0 : d.taxa?.centesimos
            guard let taxa else { fora.append((d.credor, "sem taxa de juros informada")); continue }
            guard let minimo = s.parcelaEfetiva ?? d.parcela else { fora.append((d.credor, "sem valor de parcela")); continue }
            eleg.append(DividaSimulada(id: d.id, nome: d.credor, saldo: s.saldo, taxaCentesimos: taxa, minimo: minimo,
                                       emFolha: d.cobrancaEmFolha,
                                       podeAntecipar: d.cobrancaEmFolha ? d.permiteAntecipar == true : d.permiteAntecipar != false,
                                       diaVencimento: d.diaVencimento ?? 31))
            if d.cobrancaEmFolha { folha += minimo } else { caixa += minimo }
        }
        return EntradaSimulacao(elegiveis: eleg, foraDaConta: fora, folha: folha, caixa: caixa)
    }
}
