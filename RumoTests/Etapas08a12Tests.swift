import XCTest
@testable import Rumo

private func dia(_ a: Int, _ m: Int, _ d: Int) -> DiaCivil { DiaCivil(ano: a, mes: m, dia: d) }

// Etapa 08: a junção de prints sobrepostos já é coberta por LeitorPrintsTests
// (dois prints com pedaço repetido, mesmo print duas vezes, compra igual de verdade).

// MARK: - Etapa 09 · Orçamento e painel

@MainActor
final class PainelTests: XCTestCase {
    func testOrcamentoPercentualERestante() {
        var e = EstadoPessoal()
        let conta = Conta(nome: "Banco", tipo: .corrente)
        e.contas = [conta]
        e.orcamentoMensal = 100_000
        e.lancamentos = [Lancamento(direcao: .saida, valor: 72_000, dia: dia(2026, 12, 3), contaID: conta.id, forma: .pix,
                                    categoriaID: nil, descricao: "Mercado")]
        let dez = Competencia(ano: 2026, mes: 12)
        var r = e.resumo(dez)
        XCTAssertEqual(r.percentual, 72)
        XCTAssertEqual(r.restante, 28_000)
        e.lancamentos.append(Lancamento(direcao: .saida, valor: 33_000, dia: dia(2026, 12, 4), contaID: conta.id, forma: .pix,
                                        categoriaID: nil, descricao: "Extra"))
        r = e.resumo(dez)
        XCTAssertEqual(r.percentual, 105)
        XCTAssertEqual(r.restante, -5_000)
        e.orcamentoMensal = nil
        XCTAssertNil(e.resumo(dez).percentual)
    }

    func testBarraDoDiaExplicaASomaEPagamentoDeFaturaNaoEntra() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        let cartao = Cartao(apelido: "K", diaFechamento: 10, diaVencimento: 17)
        store.salvarConta(conta)
        store.salvarCartao(cartao)
        let dez = Competencia(ano: 2026, mes: 12)
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 5), descricao: "Tênis", valorTotal: 30_000,
                                        parcelas: 3, cicloInicial: dez))
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 1_500, dia: dia(2026, 12, 5), contaID: conta.id, forma: .pix,
                                          categoriaID: nil, descricao: "Café"))
        store.pagarFatura(cartaoID: cartao.id, ciclo: dez, valor: 10_000, dia: dia(2026, 12, 5), contaID: conta.id)
        let r = store.estado.resumo(dez)
        XCTAssertEqual(r.consumo, 11_500)
        XCTAssertEqual(r.dias[4].total, 11_500)
        XCTAssertEqual(store.estado.itensDoDia(dia(2026, 12, 5)).reduce(0) { $0 + $1.valor }, 11_500)
        XCTAssertEqual(r.saidasCaixa, 11_500)
    }
}

// MARK: - Etapas 10 e 11 · Devo

@MainActor
final class DevoTests: XCTestCase {
    func testTresContratos() {
        let jan = dia(2027, 1, 10)
        var e = EstadoPessoal()
        e.dividas = [
            Divida(credor: "Mãe", tipo: .pessoa, saldoBase: 30_000, dataBase: dia(2026, 12, 14), taxa: TaxaMensal(centesimos: 0)),
            Divida(credor: "App", tipo: .financeira, valorOriginal: 60_000, saldoBase: 60_000, dataBase: dia(2026, 12, 14),
                   parcela: 10_000, parcelasRestantes: 6, diaVencimento: 10, primeiroVencimento: jan, taxa: TaxaMensal(centesimos: 0)),
            Divida(credor: "CLT", tipo: .consignado, saldoBase: 40_000, dataBase: dia(2026, 12, 14),
                   parcela: 10_000, parcelasRestantes: 4, diaVencimento: 5)
        ]
        XCTAssertEqual(e.totalDevido, 130_000)
        XCTAssertEqual(e.compromissoMensal.folha, 10_000)
        XCTAssertEqual(e.compromissoMensal.caixa, 10_000)
        XCTAssertEqual(e.situacao(e.dividas[1], hoje: dia(2026, 12, 14)).ultimoVencimento, dia(2027, 6, 10))
        // A dívida com a pessoa não tem prazo: a quitação global fica incompleta.
        XCTAssertFalse(e.quitacaoGlobal.completa)
        // Taxa ausente não vira zero.
        XCTAssertNil(e.dividas[2].taxa)
    }

    func testPagamentoComJurosEstornoEIdempotencia() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        store.salvarConta(conta)
        let d = Divida(credor: "App", tipo: .financeira, saldoBase: 60_000, dataBase: dia(2026, 12, 1), parcela: 10_000,
                       parcelasRestantes: 6, taxa: TaxaMensal(centesimos: 390))
        store.salvarDivida(d)
        let previa = PreviaPagamento.calcular(divida: d, saldoAtual: 60_000, valor: 10_000, juros: 2_000, encargos: nil)
        XCTAssertEqual(previa.saldoDepois, 52_000)
        let id = UUID()
        store.registrarPagamento(id: id, divida: d.id, previa: previa, dia: dia(2026, 12, 14), contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        store.registrarPagamento(id: id, divida: d.id, previa: previa, dia: dia(2026, 12, 14), contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        var s = store.estado.situacao(d)
        XCTAssertEqual(s.saldo, 52_000)
        XCTAssertEqual(s.parcelasRestantes, 5)
        XCTAssertEqual(store.estado.saldoTotal, 90_000)
        XCTAssertEqual(store.estado.pagamentosDivida.count, 1)
        // Juros são despesa; o principal não.
        XCTAssertEqual(store.estado.consumo(em: Competencia(ano: 2026, mes: 12)), 2_000)

        store.estornarPagamento(id)
        s = store.estado.situacao(d)
        XCTAssertEqual(s.saldo, 60_000)
        XCTAssertEqual(store.estado.saldoTotal, 100_000)
        XCTAssertEqual(store.estado.pagamentosDivida.count, 1)
        XCTAssertTrue(store.estado.pagamentosDivida[0].estornado)
    }

    func testSemJurosInformadosNaoInventaAmortizacao() {
        let d = Divida(credor: "App", tipo: .financeira, saldoBase: 60_000, dataBase: dia(2026, 12, 1), taxa: nil)
        let p = PreviaPagamento.calcular(divida: d, saldoAtual: 60_000, valor: 10_000, juros: nil, encargos: nil)
        XCTAssertNil(p.amortizacao)
        XCTAssertNil(p.saldoDepois)
    }

    func testConsignadoLiquidoOuBrutoDaoOMesmoCaixa() {
        for modo in [PagamentoDivida.ModoSalario.liquido, .bruto] {
            let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
            let conta = Conta(nome: "Banco", tipo: .corrente)
            store.salvarConta(conta)
            let salario = modo == .liquido ? 180_000 : 200_000
            store.salvarLancamento(Lancamento(direcao: .entrada, valor: salario, dia: dia(2026, 12, 5), contaID: conta.id,
                                              forma: .transferencia, categoriaID: nil, descricao: "Salário"))
            let d = Divida(credor: "CLT", tipo: .consignado, saldoBase: 80_000, dataBase: dia(2026, 12, 1), parcela: 20_000,
                           parcelasRestantes: 4, diaVencimento: 5, taxa: TaxaMensal(centesimos: 0))
            store.salvarDivida(d)
            let previa = PreviaPagamento.calcular(divida: d, saldoAtual: 80_000, valor: 20_000, juros: nil, encargos: nil)
            store.registrarPagamento(id: UUID(), divida: d.id, previa: previa, dia: dia(2026, 12, 5),
                                     contaID: modo == .bruto ? conta.id : nil, emFolha: true, modo: modo,
                                     competencia: Competencia(ano: 2026, mes: 12))
            XCTAssertEqual(store.estado.saldoTotal, 180_000, "modo \(modo)")
            XCTAssertEqual(store.estado.pagamentosDivida.filter(\.emFolha).count, 1)
            XCTAssertEqual(store.estado.situacao(d).saldo, 60_000)
        }
    }

    func testJurosArredondaMetadeParaCima() {
        XCTAssertEqual(TaxaMensal(centesimos: 300).juros(sobre: 100_000), 3_000)
        XCTAssertEqual(TaxaMensal(centesimos: 100).juros(sobre: 30_050), 301)
        XCTAssertEqual(TaxaMensal.ler("3,9"), TaxaMensal(centesimos: 390))
        XCTAssertNil(TaxaMensal.ler("3,999"))
    }
}

// MARK: - Etapa 12 · Dívida por imagem

final class LeitorDividaTests: XCTestCase {
    func testTresDeDozeFicaAmbiguoECETNaoViraMensal() {
        let r = LeitorDivida.ler(linhas: [
            "Crédito Fácil",
            "Saldo devedor",
            "R$ 1.234,56",
            "Parcela 3 de 12",
            "Valor da parcela R$ 150,00",
            "CET 89,5% a.a.",
            "Próximo vencimento 10/01/2027"
        ], hoje: dia(2026, 12, 14))
        XCTAssertEqual(r.saldo?.valor, 123_456)
        XCTAssertEqual(r.parcela?.valor, 15_000)
        XCTAssertNotNil(r.parcelaAmbigua)
        XCTAssertNil(r.parcelasRestantes)
        XCTAssertNil(r.taxaMensal)
        XCTAssertNotNil(r.avisoTaxaAnual)
        XCTAssertEqual(r.proximoVencimento?.valor, dia(2027, 1, 10))
        XCTAssertEqual(r.credor?.valor, "Crédito Fácil")
    }

    func testTaxaMensalEQuitacaoSeparadaDoSaldo() {
        let r = LeitorDivida.ler(linhas: [
            "Valor para quitação R$ 900,00",
            "Saldo devedor R$ 1.000,00",
            "Juros 3,9% a.m.",
            "Parcelas pagas: 4",
            "Prazo 12 parcelas"
        ], hoje: dia(2026, 12, 14))
        XCTAssertEqual(r.saldo?.valor, 100_000)
        XCTAssertEqual(r.valorQuitacao?.valor, 90_000)
        XCTAssertEqual(r.taxaMensal?.valor, TaxaMensal(centesimos: 390))
        XCTAssertEqual(r.parcelasPagas?.valor, 4)
        XCTAssertEqual(r.parcelasRestantes?.valor, 8)
        XCTAssertNil(r.parcelaAmbigua)
    }
}

// MARK: - Ajustes depois do teste no iPhone (prints do Nubank)

@MainActor
final class AjustesPrintsTests: XCTestCase {
    let cartao = Cartao(apelido: "Roxinho", diaFechamento: 3, diaVencimento: 10)

    func testPrintsVaoParaAFaturaDaDataENaoDuplicamComOFX() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        store.salvarCartao(cartao)
        let jan = Competencia(ano: 2027, mes: 1)
        // Já importado por OFX, com a descrição inteira.
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 12), descricao: "SUPERMERCADO ALMELIDA LTDA",
                                        valorTotal: 946, cicloInicial: jan))
        let prints = FaturaArquivo(formato: .prints, nomeArquivo: "Prints", compras: [
            CompraArquivo(data: dia(2026, 12, 12).data, descricao: "SUPERMERCADO ALMEL", valorCentavos: 946),
            CompraArquivo(data: dia(2026, 12, 13).data, descricao: "Limite convertido em saldo", valorCentavos: 224),
            CompraArquivo(data: dia(2026, 12, 2).data, descricao: "Padaria", valorCentavos: 500)
        ])
        let p = Importador.previa(prints, hashArquivo: "p", cartao: cartao, ciclo: Competencia(ano: 2026, mes: 12),
                                  estado: store.estado)
        XCTAssertTrue(p.cicloPorItem)
        XCTAssertEqual(p.itens.map(\.ciclo), [jan, jan, Competencia(ano: 2026, mes: 12)])
        XCTAssertFalse(p.itens[0].marcadoPorPadrao, "parece com a compra do OFX")
        XCTAssertTrue(p.itens[1].marcadoPorPadrao)
        _ = store.confirmarImportacao(p, selecionados: Set(p.itens.filter(\.marcadoPorPadrao).map(\.id)))
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: jan).total, 946 + 224)
    }

    func testLimiteConvertidoNaoEResumo() {
        XCTAssertFalse(LeitorPrints.ehResumo("Limite convertido em saldo"))
        XCTAssertTrue(LeitorPrints.ehResumo("Limite disponível"))
    }

    func testParcelaSemJurosCalculadaPeloSaldo() {
        var e = EstadoPessoal()
        e.dividas = [Divida(credor: "App", tipo: .financeira, saldoBase: 60_000, dataBase: dia(2026, 12, 14),
                            parcelasRestantes: 6, taxa: TaxaMensal(centesimos: 0)),
                     Divida(credor: "Outra", tipo: .financeira, saldoBase: 10_000, dataBase: dia(2026, 12, 14),
                            parcelasRestantes: 2, taxa: nil)]
        XCTAssertEqual(e.situacao(e.dividas[0]).parcelaEfetiva, 10_000)
        XCTAssertNil(e.situacao(e.dividas[1]).parcelaEfetiva)
        XCTAssertEqual(e.compromissoMensal.caixa, 10_000)
        XCTAssertEqual(e.dividasSemParcela, 1)
        XCTAssertEqual(e.dividas[0].textoJuros, "sem juros")
    }
}

/// Modo de teste de interface (Maestro): dados inventados coerentes com o roteiro.
@MainActor
final class ModoTesteUITests: XCTestCase {
    func testEstadoDeExemploBateComORoteiro() {
        let e = ModoTesteUI.estado(hoje: DiaCivil(ano: 2026, mes: 12, dia: 17))
        XCTAssertEqual(e.saldo(conta: e.contas[0].id), -1_000)
        XCTAssertEqual(e.orcamentoMensal, 100_000)
        XCTAssertEqual(e.dividas.map(\.tipo), [.pessoa, .financeira, .consignado])
        XCTAssertNil(e.dividas[1].taxa, "taxa desconhecida não vira 0%")
    }

    func testStoreDoModoTesteNaoUsaOCofre() {
        let s = RumoStore(armazem: ArmazemMemoria(ModoTesteUI.estado()))
        XCTAssertNil(s.bloqueio)
        XCTAssertEqual(s.estado.contas.first?.nome, "Conta exemplo")
    }
}
