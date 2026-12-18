import XCTest
@testable import Rumo

private func dia(_ a: Int, _ m: Int, _ d: Int) -> DiaCivil { DiaCivil(ano: a, mes: m, dia: d) }

// MARK: - Etapa 13 · Estratégias

final class SimuladorDividasTests: XCTestCase {
    private let a = DividaSimulada(id: UUID(), nome: "A", saldo: 100_000, taxaCentesimos: 300, minimo: 5_000,
                                   emFolha: false, podeAntecipar: true, diaVencimento: 10)
    private let b = DividaSimulada(id: UUID(), nome: "B", saldo: 30_000, taxaCentesimos: 100, minimo: 5_000,
                                   emFolha: false, podeAntecipar: true, diaVencimento: 10)
    private let inicio = Competencia(ano: 2027, mes: 1)

    func testMesUmAvalancheEBolaDeNeve() {
        let av = SimuladorDividas.simular([a, b], orcamento: 20_000, estrategia: .avalanche, inicio: inicio)
        XCTAssertEqual(av.meses[0].saldos[a.id], 88_000)
        XCTAssertEqual(av.meses[0].saldos[b.id], 25_300)
        let bn = SimuladorDividas.simular([a, b], orcamento: 20_000, estrategia: .bolaDeNeve, inicio: inicio)
        XCTAssertEqual(bn.meses[0].saldos[a.id], 98_000)
        XCTAssertEqual(bn.meses[0].saldos[b.id], 15_300)
        XCTAssertEqual(av.parada, .quitado)
        XCTAssertLessThanOrEqual(av.jurosTotal, bn.jurosTotal)
    }

    func testDeficitEUmaSoDividaCoincide() {
        let r = SimuladorDividas.simular([a, b], orcamento: 9_000, estrategia: .avalanche, inicio: inicio)
        XCTAssertEqual(r.parada, .deficit(1_000))
        let s1 = SimuladorDividas.simular([a], orcamento: 20_000, estrategia: .avalanche, inicio: inicio)
        let s2 = SimuladorDividas.simular([a], orcamento: 20_000, estrategia: .bolaDeNeve, inicio: inicio)
        XCTAssertEqual(s1.meses, s2.meses)
        XCTAssertEqual(s1.jurosTotal, s2.jurosTotal)
    }

    func testSaldoQueNaoDiminuiEConsignadoSemAntecipar() {
        let cara = DividaSimulada(id: UUID(), nome: "C", saldo: 100_000, taxaCentesimos: 1_000, minimo: 5_000,
                                  emFolha: false, podeAntecipar: true, diaVencimento: 1)
        XCTAssertEqual(SimuladorDividas.simular([cara], orcamento: 5_000, estrategia: .avalanche, inicio: inicio).parada, .naoDiminui)
        let clt = DividaSimulada(id: UUID(), nome: "CLT", saldo: 10_000, taxaCentesimos: 0, minimo: 2_500,
                                 emFolha: true, podeAntecipar: false, diaVencimento: 5)
        let r = SimuladorDividas.simular([clt], orcamento: 10_000, estrategia: .avalanche, inicio: inicio)
        XCTAssertEqual(r.meses.count, 4, "sem antecipar, o consignado segue as 4 parcelas")
    }

    @MainActor
    func testSimularNaoGravaNada() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        store.salvarDivida(Divida(credor: "A", tipo: .financeira, saldoBase: 100_000, dataBase: dia(2026, 12, 1),
                                  parcela: 5_000, taxa: TaxaMensal(centesimos: 300)))
        let antes = store.estado
        let entrada = store.estado.entradaSimulacao(hoje: dia(2026, 12, 14))
        _ = SimuladorDividas.simular(entrada.elegiveis, orcamento: 20_000, estrategia: .avalanche, inicio: inicio)
        XCTAssertEqual(store.estado, antes)
        XCTAssertEqual(entrada.elegiveis.count, 1)
    }
}

// MARK: - Etapa 14 · Meta

@MainActor
final class MetaMudancaTests: XCTestCase {
    func testEsforcoMensalERitmo() {
        var e = EstadoPessoal()
        e.meta = MetaMudanca(caucao: 300_000, frete: 100_000, moveis: 100_000, reserva: 100_000,
                             mesAlvo: Competencia(ano: 2027, mes: 8), inicial: 0, criadaEm: dia(2026, 8, 20))
        // 3 meses completos (set, out, nov) com R$ 400 líquidos em média.
        e.movimentosMeta = [
            MovimentoMeta(tipo: .aporte, valor: 50_000, dia: dia(2026, 9, 5)),
            MovimentoMeta(tipo: .aporte, valor: 40_000, dia: dia(2026, 10, 5)),
            MovimentoMeta(tipo: .aporte, valor: 40_000, dia: dia(2026, 11, 5)),
            MovimentoMeta(tipo: .retirada, valor: 10_000, dia: dia(2026, 11, 20)),
        ]
        let s = e.situacaoMeta(hoje: dia(2026, 12, 13))!
        XCTAssertEqual(s.reservado, 120_000)
        XCTAssertEqual(s.restante, 480_000)
        XCTAssertEqual(s.prazo, .futuro(meses: 8))
        XCTAssertEqual(s.esforcoMensal, 60_000)
        XCTAssertEqual(s.ritmo, .observado(valor: 40_000, meses: 3, de: Competencia(ano: 2026, mes: 9), ate: Competencia(ano: 2026, mes: 11)))
        XCTAssertEqual(s.mesesAteChegar, 12)
    }

    func testCemReaisEmTresMesesComAjusteFinal() {
        var e = EstadoPessoal()
        e.meta = MetaMudanca(caucao: 10_000, mesAlvo: Competencia(ano: 2027, mes: 3), criadaEm: dia(2026, 12, 1))
        let s = e.situacaoMeta(hoje: dia(2026, 12, 13))!
        XCTAssertEqual(s.esforcoMensal, 3_334)
        XCTAssertEqual(s.ultimoMes, 3_332)
        XCTAssertEqual(s.ritmo, .insuficiente, "sem mês completo: informação insuficiente")
        XCTAssertNil(s.chegada)
    }

    func testAporteReduzLivreSemMexerNoCaixaERetiradaReverte() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        store.salvarConta(Conta(nome: "Banco", tipo: .corrente, saldoInicial: 200_000))
        store.salvarMeta(MetaMudanca(caucao: 600_000, criadaEm: dia(2026, 12, 13)))
        store.movimentarMeta(.aporte, valor: 50_000, dia: dia(2026, 12, 13))
        var s = store.estado.situacaoMeta(hoje: dia(2026, 12, 13))!
        XCTAssertEqual(store.estado.saldoTotal, 200_000, "caixa consolidado não muda")
        XCTAssertEqual(s.livre, 150_000)
        XCTAssertEqual(store.estado.consumo(em: Competencia(ano: 2026, mes: 12)), 0, "aporte não é gasto")
        store.movimentarMeta(.retirada, valor: 50_000, dia: dia(2026, 12, 13))
        s = store.estado.situacaoMeta(hoje: dia(2026, 12, 13))!
        XCTAssertEqual(s.livre, 200_000)
        // Não dá para tirar mais do que está reservado.
        store.movimentarMeta(.retirada, valor: 1, dia: dia(2026, 12, 13))
        XCTAssertNotNil(store.erro)
    }

    func testRitmoNaoPositivoNaoDaDataEPrazoVencido() {
        var e = EstadoPessoal()
        e.meta = MetaMudanca(caucao: 100_000, mesAlvo: Competencia(ano: 2026, mes: 10), criadaEm: dia(2026, 8, 1))
        e.movimentosMeta = [MovimentoMeta(tipo: .aporte, valor: 10_000, dia: dia(2026, 9, 1)),
                            MovimentoMeta(tipo: .retirada, valor: 10_000, dia: dia(2026, 10, 1))]
        let s = e.situacaoMeta(hoje: dia(2026, 12, 13))!
        XCTAssertEqual(s.prazo, .vencido)
        XCTAssertNil(s.chegada)
    }

    func testMetaEDecisoesSobrevivemAoCofre() throws {
        var e = EstadoPessoal()
        e.meta = MetaMudanca(caucao: 1_000, criadaEm: dia(2026, 12, 1))
        e.movimentosMeta = [MovimentoMeta(tipo: .aporte, valor: 500, dia: dia(2026, 12, 2))]
        e.decisoesGastos = ["delivery|delivery": .vouCortar]
        e.limitesGastos = LimitesGastos(valorPequeno: 3_000)
        let volta = try JSONDecoder().decode(EstadoPessoal.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(volta, e)
    }

    func testCofreAntigoSemMetaContinuaAbrindo() throws {
        let antigo = #"{"versao":1,"contas":[],"lancamentos":[]}"#
        let e = try JSONDecoder().decode(EstadoPessoal.self, from: Data(antigo.utf8))
        XCTAssertNil(e.meta)
        XCTAssertTrue(e.movimentosMeta.isEmpty)
        XCTAssertTrue(e.decisoesGastos.isEmpty)
    }
}

// MARK: - Etapa 15 · Gastos a revisar

final class DetectorGastosTests: XCTestCase {
    private let hoje = dia(2026, 12, 13)

    private func base() -> (EstadoPessoal, Conta) {
        var e = EstadoPessoal()
        let c = Conta(nome: "Banco", tipo: .corrente)
        e.contas = [c]
        return (e, c)
    }

    func testAssinaturaEParceladoNao() {
        var (e, c) = base()
        for m in [9, 10, 11] {
            e.lancamentos.append(Lancamento(direcao: .saida, valor: 2_990, dia: dia(2026, m, 10), contaID: c.id, forma: .debito,
                                            categoriaID: nil, descricao: "Streaming Exemplo"))
        }
        let cartao = Cartao(apelido: "C", diaFechamento: 3, diaVencimento: 10)
        e.cartoes = [cartao]
        for m in [9, 10, 11] {
            e.compras.append(CompraCartao(cartaoID: cartao.id, dia: dia(2026, m, 5), descricao: "Loja Parcelada 3/12",
                                          valorTotal: 5_000, cicloInicial: Competencia(ano: 2026, mes: m), parcelaInformada: 3))
        }
        let achados = DetectorGastos.achados(e, hoje: hoje)
        let assin = achados.filter { $0.tipo == .assinatura }
        XCTAssertEqual(assin.count, 1)
        XCTAssertEqual(assin.first?.anualizado, 35_880)
        XCTAssertFalse(assin.contains { $0.titulo.contains("Parcelada") })
    }

    func testDeliveryEmDoisFiltrosSomaUmaVezEMultaPontual() {
        var (e, c) = base()
        let delivery = e.categorias.first { $0.nome == "Delivery" }!.id
        for d in 1...5 {
            e.lancamentos.append(Lancamento(direcao: .saida, valor: 1_500, dia: dia(2026, 12, d), contaID: c.id, forma: .pix,
                                            categoriaID: delivery, descricao: "Pedido Exemplo"))
        }
        e.lancamentos.append(Lancamento(direcao: .saida, valor: 13_000, dia: dia(2026, 12, 8), contaID: c.id, forma: .pix,
                                        categoriaID: nil, descricao: "Multa de trânsito"))
        let achados = DetectorGastos.achados(e, hoje: hoje)
        let deliv = achados.first { $0.tipo == .delivery }!
        let peq = achados.first { $0.tipo == .pequenas }!
        XCTAssertEqual(deliv.valorMes, 7_500)
        XCTAssertEqual(peq.valorMes, 7_500)
        XCTAssertEqual(DetectorGastos.totalCombinado([deliv, peq], noMes: hoje.competencia), 7_500)
        let multa = achados.first { $0.tipo == .tarifas }!
        XCTAssertTrue(multa.pontual)
        XCTAssertNil(multa.anualizado, "multa isolada não vira economia recorrente")
    }

    @MainActor
    func testIgnorarEReclassificarDesfazivel() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        let c = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 10_000)
        store.salvarConta(c)
        let l = Lancamento(direcao: .saida, valor: 1_000, dia: dia(2026, 12, 1), contaID: c.id, forma: .pix, categoriaID: nil, descricao: "X")
        store.salvarLancamento(l)
        store.decidirAchado("delivery|delivery", .ignorado)
        XCTAssertEqual(store.estado.decisoesGastos["delivery|delivery"], .ignorado)
        let transporte = store.estado.categorias.first { $0.nome == "Transporte" }!.id
        XCTAssertTrue(store.recategorizar(lancamentos: [l.id], para: transporte))
        XCTAssertEqual(store.estado.lancamentos.first?.categoriaID, transporte)
        store.desfazer()
        XCTAssertNil(store.estado.lancamentos.first?.categoriaID)
    }
}

// MARK: - Etapa 16 · Cenários

final class CenariosMudancaTests: XCTestCase {
    private let inicio = Competencia(ano: 2027, mes: 1)

    func testCortesELiberacao() {
        let base = CenariosMudanca.calcular(restante: 480_000, reservado: 0, ritmo: 40_000, alteracoes: [], inicio: inicio)
        XCTAssertEqual(base.meses, 12)
        let corte = AlteracaoCenario(id: "g1", titulo: "Corte", tipo: .corte(valor: 20_000, aPartirDe: 1))
        XCTAssertEqual(CenariosMudanca.calcular(restante: 480_000, reservado: 0, ritmo: 40_000, alteracoes: [corte], inicio: inicio).meses, 8)
        let libera = AlteracaoCenario(id: "d1", titulo: "Dívida", tipo: .parcelaLiberada(valor: 20_000, aPartirDe: 5))
        XCTAssertEqual(CenariosMudanca.calcular(restante: 480_000, reservado: 0, ritmo: 40_000, alteracoes: [libera], inicio: inicio).meses, 10)
        XCTAssertEqual(CenariosMudanca.calcular(restante: 480_000, reservado: 0, ritmo: 40_000, alteracoes: [corte, libera], inicio: inicio).meses, 7)
        // A mesma origem duas vezes conta uma vez só.
        let r = CenariosMudanca.calcular(restante: 480_000, reservado: 0, ritmo: 40_000, alteracoes: [corte, corte], inicio: inicio)
        XCTAssertEqual(r.meses, 8)
        XCTAssertFalse(r.alertas.isEmpty)
    }

    func testQuitarComDinheiroDaMetaReduzPrimeiroAReserva() {
        let q = AlteracaoCenario(id: "d1", titulo: "App", tipo: .quitarAntes(valorQuitacao: 50_000, parcela: 10_000, noMes: 1, origem: .reserva))
        let r = CenariosMudanca.calcular(restante: 100_000, reservado: 50_000, ritmo: 20_000, alteracoes: [q], inicio: inicio)
        // Mês 1: falta 100k + 50k (saiu da reserva) − 20k = 130k; depois 30k/mês → 5 meses → total 6.
        XCTAssertEqual(r.falta.first, 130_000)
        XCTAssertEqual(r.meses, 6)
        XCTAssertTrue(r.alertas.isEmpty)
    }

    func testSemRitmoNaoTemData() {
        XCTAssertNil(CenariosMudanca.calcular(restante: 10_000, reservado: 0, ritmo: 0, alteracoes: [], inicio: inicio).meses)
    }
}

// MARK: - Etapa 17 · Assistente

@MainActor
final class AssistenteLocalTests: XCTestCase {
    private let hoje = dia(2026, 12, 13)

    private func storeComConta() -> (RumoStore, Conta) {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        let c = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        store.salvarConta(c)
        return (store, c)
    }

    func testPrevisaoDia26ConfirmaEDesfaz() {
        let (store, _) = storeComConta()
        guard case .proposta(var p) = InterpretadorLocal.responder("dia 26 vou gastar R$ 200 em presente", estado: store.estado,
                                                                   hoje: hoje, versao: store.versaoEstado) else { return XCTFail() }
        XCTAssertEqual(p.tipo, .previsao(.saida))
        XCTAssertEqual(p.dia, dia(2026, 12, 26))
        XCTAssertEqual(p.valor, 20_000)
        XCTAssertEqual(p.descricao, "Presente")
        p.descricao = "Presente"
        XCTAssertEqual(store.executar(p), .feito("Compromisso agendado"))
        XCTAssertEqual(store.estado.previsoes.count, 1)
        XCTAssertEqual(store.estado.saldoTotal, 100_000, "previsão não baixa o caixa")
        XCTAssertEqual(store.executar(p), .jaFeito, "duplo toque não duplica")
        XCTAssertEqual(store.estado.previsoes.count, 1)
        store.desfazer()
        XCTAssertTrue(store.estado.previsoes.isEmpty)
    }

    func testDiaQueJaPassouNoFuturoPerguntaSemAssumir() {
        let (store, _) = storeComConta()
        guard case .proposta(let p) = InterpretadorLocal.responder("dia 5 vou pagar 300 de aluguel", estado: store.estado,
                                                                   hoje: hoje, versao: 0) else { return XCTFail() }
        XCTAssertNil(p.dia)
        XCTAssertEqual(p.opcoesDia, [dia(2027, 1, 5)])
    }

    func testGastoPedeFormaQuandoNaoDitaEConfirmarSoComTudo() {
        let (store, c) = storeComConta()
        guard case .proposta(var p) = InterpretadorLocal.responder("gastei 35,90 no mercado", estado: store.estado,
                                                                   hoje: hoje, versao: store.versaoEstado) else { return XCTFail() }
        XCTAssertEqual(p.valor, 3_590)
        XCTAssertEqual(p.contaID, c.id, "uma conta só: preenchida")
        XCTAssertNil(p.forma, "forma não foi dita: pergunta")
        XCTAssertTrue(p.categoriaSugerida)
        XCTAssertEqual(store.executar(p), .incompleta(["forma de pagamento"]))
        p.forma = .pix
        XCTAssertEqual(store.executar(p), .feito("Gasto registrado"))
        XCTAssertEqual(store.estado.saldoTotal, 96_410)
    }

    func testRecategorizarDoisUltimosMostraAntesEPropostaVelhaNaoGrava() {
        let (store, c) = storeComConta()
        let l1 = Lancamento(direcao: .saida, valor: 1_000, dia: dia(2026, 12, 10), contaID: c.id, forma: .pix, categoriaID: nil, descricao: "A")
        let l2 = Lancamento(direcao: .saida, valor: 2_000, dia: dia(2026, 12, 11), contaID: c.id, forma: .pix, categoriaID: nil, descricao: "B")
        let l3 = Lancamento(direcao: .saida, valor: 3_000, dia: dia(2026, 12, 12), contaID: c.id, forma: .pix, categoriaID: nil, descricao: "C")
        [l1, l2, l3].forEach { store.salvarLancamento($0) }
        guard case .proposta(let p) = InterpretadorLocal.responder("Categorize os dois últimos gastos como transporte",
                                                                   estado: store.estado, hoje: hoje, versao: store.versaoEstado)
        else { return XCTFail() }
        XCTAssertEqual(Set(p.alvos), [l2.id, l3.id])
        XCTAssertNotNil(p.categoriaID)
        // O estado muda antes do toque: a proposta fica velha e não grava.
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 500, dia: dia(2026, 12, 13), contaID: c.id, forma: .pix,
                                          categoriaID: nil, descricao: "D"))
        XCTAssertEqual(store.executar(p), .desatualizada)
        XCTAssertNil(store.estado.lancamentos.first { $0.id == l2.id }?.categoriaID)
    }

    func testConsultaCoincideComOPainelEMensagemNaoGrava() {
        let (store, c) = storeComConta()
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 4_500, dia: dia(2026, 12, 2), contaID: c.id, forma: .pix,
                                          categoriaID: nil, descricao: "X"))
        let antes = store.estado
        guard case .texto(let t) = InterpretadorLocal.responder("quanto gastei este mês?", estado: store.estado, hoje: hoje, versao: 0)
        else { return XCTFail() }
        XCTAssertTrue(t.contains(Dinheiro.texto(store.estado.resumo(Competencia(ano: 2026, mes: 12), hoje: hoje).consumo)))
        guard case .texto(let t2) = InterpretadorLocal.responder("confirmo", estado: store.estado, hoje: hoje, versao: 0)
        else { return XCTFail() }
        XCTAssertTrue(t2.contains("Confirmar"))
        XCTAssertEqual(store.estado, antes)
    }
}
