import XCTest
@testable import Rumo

/// Dia fixo para os testes não dependerem da data do computador.
private let hoje: Date = BillCycle.calendario.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!

@MainActor
final class FamilyStoreTests: XCTestCase {
    private func novo() -> FamilyStore {
        FamilyStore(persistencia: PersistenciaMemoria(), exemplo: true, agora: hoje)
    }

    func testAtribuirEDesfazer() throws {
        let store = novo()
        let farmacia = try XCTUnwrap(store.lancamento("e3"))
        store.atribuir(farmacia, a: SampleData.maria)
        XCTAssertEqual(store.divisao(de: "e3")?.valor(de: SampleData.maria.id), 8990)
        XCTAssertNotNil(store.avisoDesfazer)

        store.desfazerUltima()
        XCTAssertNil(store.divisao(de: "e3"))
        XCTAssertNil(store.avisoDesfazer)
    }

    func testTrocarDeDonoEDesfazerVoltaAoAnterior() throws {
        let store = novo()
        let l = try XCTUnwrap(store.lancamento("e2"))
        store.atribuir(l, a: SampleData.joao)
        store.atribuir(l, a: SampleData.ana)
        store.desfazerUltima()
        XCTAssertEqual(store.divisao(de: "e2")?.partes.first?.familiarID, SampleData.joao.id)
    }

    func testParcelaFuturaApareceNaFaturaSeguinte() throws {
        let store = novo()
        // e1 é a parcela 2 de 3 na fatura atual: a 3 aparece no mês seguinte, só uma vez.
        let seguinte = BillCycle.deslocar(store.mesSelecionado, por: 1)
        let futuras = store.lancamentos(mes: seguinte)
        XCTAssertEqual(futuras.map(\.parcela), [3])
        XCTAssertEqual(futuras.first?.valorCentavos, 25990)
        XCTAssertTrue(futuras.first?.previsto ?? false)
        XCTAssertTrue(store.lancamentos(mes: BillCycle.deslocar(seguinte, por: 1)).isEmpty)
        XCTAssertFalse(store.lancamentos().contains(where: \.previsto))
    }

    func testDonoDaParcelaFuturaValeParaACompraInteira() throws {
        let store = novo()
        let seguinte = BillCycle.deslocar(store.mesSelecionado, por: 1)
        let futura = try XCTUnwrap(store.lancamentos(mes: seguinte).first)
        store.atribuir(futura, a: SampleData.joao)
        XCTAssertEqual(store.divisao(de: "e1")?.partes.first?.familiarID, SampleData.joao.id)
        XCTAssertEqual(store.resumo(mes: seguinte).first { $0.familiar.id == SampleData.joao.id }?.totalCentavos, 25990)
        XCTAssertTrue(store.semDono(mes: seguinte).isEmpty)
        store.desfazerUltima()
        XCTAssertNil(store.divisao(de: "e1"))
    }

    func testDivisaoQueNaoFechaERecusada() throws {
        let store = novo()
        let l = try XCTUnwrap(store.lancamento("e4"))
        let ruim = [Parte(familiarID: SampleData.joao.id, valorCentavos: 100)]
        XCTAssertFalse(store.dividir(l, modo: .valores, partes: ruim))
        XCTAssertNil(store.divisao(de: "e4"))
    }

    func testResumoDoMes() throws {
        let store = novo()
        let mercado = try XCTUnwrap(store.lancamento("e4"))
        store.dividir(mercado, modo: .iguais,
                      partes: SplitCalculator.iguais(total: mercado.valorCentavos,
                                                     pessoas: [SampleData.joao.id, SampleData.maria.id]))
        let resumo = store.resumo()
        XCTAssertEqual(resumo.first { $0.familiar.id == SampleData.joao.id }?.totalCentavos, 24315)
        XCTAssertEqual(store.totalAReceber(), 48630)

        store.marcarPago(SampleData.joao)
        XCTAssertEqual(store.totalAReceber(), 24315)
        store.desfazerUltima()
        XCTAssertEqual(store.totalAReceber(), 48630)
    }

    func testSugestaoPeloHistorico() {
        let store = novo()
        let s = store.sugestoes()
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?.lancamento.id, "e3")
        XCTAssertEqual(s.first?.familiar.id, SampleData.maria.id)
        XCTAssertEqual(s.first?.vezes, 3)
    }

    func testNaoRemovePessoaComGastos() throws {
        let store = novo()
        store.atribuir(try XCTUnwrap(store.lancamento("e5")), a: SampleData.ana)
        XCTAssertFalse(store.removerFamiliar(SampleData.ana))
        XCTAssertTrue(store.familiares.contains(SampleData.ana))
    }

    func testHistoricoTemLimite() throws {
        let store = novo()
        let l = try XCTUnwrap(store.lancamento("e1"))
        for i in 0..<60 { store.atribuir(l, a: i.isMultiple(of: 2) ? SampleData.joao : SampleData.maria) }
        XCTAssertEqual(store.familia.historico.count, DadosFamilia.limiteHistorico)
    }
}

final class IntentParserTests: XCTestCase {
    private let familia = [SampleData.titular, SampleData.joao, SampleData.maria, SampleData.ana]
    private lazy var compras = SampleData.financas(agora: hoje).lancamentos.filter { !$0.id.hasPrefix("h") }

    private func parser() -> IntentParser {
        IntentParser(familiares: familia, lancamentos: compras, comDono: [])
    }

    func testDividirMercadoEntreDois() {
        guard case .dividir(let pedido, let c) = parser().interpretar("Divida o mercado entre João e Maria") else {
            return XCTFail("esperava dividir")
        }
        XCTAssertEqual(pedido.pessoas, [SampleData.joao.id, SampleData.maria.id])
        XCTAssertEqual(pedido.tipo, .iguais)
        XCTAssertEqual(c.map(\.id), ["e4"])
    }

    func testAtribuirSemAcento() {
        guard case .dividir(let pedido, let c) = parser().interpretar("a farmacia e da maria") else {
            return XCTFail("esperava atribuir")
        }
        XCTAssertEqual(pedido.pessoas, [SampleData.maria.id])
        XCTAssertEqual(c.map(\.id), ["e3"])
    }

    func testPorcentagensNaOrdemFalada() {
        guard case .dividir(let pedido, let c) = parser().interpretar("Posto: 60% João e 40% eu") else {
            return XCTFail("esperava dividir")
        }
        XCTAssertEqual(pedido.pessoas, [SampleData.joao.id, SampleData.titular.id])
        XCTAssertEqual(pedido.tipo, .percentuais([60, 40]))
        XCTAssertEqual(c.map(\.id), ["e2"])
    }

    func testRestoDaPorcentagemVaiParaOUltimo() {
        guard case .dividir(let pedido, _) = parser().interpretar("Gasolina 70 por cento do João e o resto comigo") else {
            return XCTFail("esperava dividir")
        }
        XCTAssertEqual(pedido.tipo, .percentuais([70, 30]))
    }

    func testDividirComUmaPessoaIncluiATitular() {
        guard case .dividir(let pedido, _) = parser().interpretar("Racha a padaria com a Ana") else {
            return XCTFail("esperava dividir")
        }
        XCTAssertEqual(pedido.pessoas, [SampleData.titular.id, SampleData.ana.id])
    }

    func testPorcentagemQueNaoFecha() {
        guard case .naoEntendi = parser().interpretar("mercado 50% João e 60% Maria") else {
            return XCTFail("esperava recusa")
        }
    }

    func testConsultaEDesfazer() {
        XCTAssertEqual(parser().interpretar("Quanto o João me deve?"), .consulta(SampleData.joao.id))
        XCTAssertEqual(parser().interpretar("quanto me devem"), .consulta(nil))
        XCTAssertEqual(parser().interpretar("desfaz isso"), .desfazer)
    }

    func testSemNomeNaoAdivinha() {
        guard case .naoEntendi = parser().interpretar("divide o mercado") else { return XCTFail("esperava recusa") }
    }

    func testMontadorComValorFaltandoCompletaComOResto() throws {
        let pedido = PedidoDivisao(pessoas: [SampleData.joao.id, SampleData.maria.id], tipo: .valores([5000]))
        let (modo, partes) = try XCTUnwrap(MontadorDivisao.partes(pedido, total: 8000))
        XCTAssertEqual(modo, .valores)
        XCTAssertEqual(partes.map(\.valorCentavos), [5000, 3000])
        XCTAssertNil(MontadorDivisao.partes(pedido, total: 4000))
    }
}

@MainActor
final class AssistantEngineTests: XCTestCase {
    override func setUp() {
        UserDefaults.standard.set(false, forKey: SettingsKey.speakAnswers)
    }

    func testPropostaSoAplicaDepoisDoSim() async {
        let store = FamilyStore(persistencia: PersistenciaMemoria(), exemplo: true, agora: hoje)
        let a = AssistantEngine()
        a.conectar(store)
        await a.enviar("A farmácia é da Maria")
        XCTAssertNotNil(a.proposta)
        XCTAssertNil(store.divisao(de: "e3"), "nada muda antes do Sim")

        a.confirmar()
        XCTAssertEqual(store.divisao(de: "e3")?.partes.first?.familiarID, SampleData.maria.id)
        XCTAssertEqual(store.divisao(de: "e3")?.origem, .assistente)
        XCTAssertNotNil(store.avisoDesfazer)
    }

    func testRecusarNaoMudaNada() async {
        let store = FamilyStore(persistencia: PersistenciaMemoria(), exemplo: true, agora: hoje)
        let a = AssistantEngine()
        a.conectar(store)
        await a.enviar("Divida o mercado entre João e Maria")
        a.recusar()
        XCTAssertNil(a.proposta)
        XCTAssertNil(store.divisao(de: "e4"))
    }
}
