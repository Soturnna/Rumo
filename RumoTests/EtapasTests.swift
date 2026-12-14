import XCTest
@testable import Rumo

private func dia(_ a: Int, _ m: Int, _ d: Int) -> DiaCivil { DiaCivil(ano: a, mes: m, dia: d) }

// MARK: - Etapa 03 · Cofre e bloqueio

final class CofreEBloqueioTests: XCTestCase {
    func testFaceIDVoltaAos60SegundosNaoAos59() {
        let s: UInt64 = 1_000_000_000
        XCTAssertFalse(AppLock.precisaBloquear(saiuEm: 10 * s, voltouEm: 69 * s))
        XCTAssertTrue(AppLock.precisaBloquear(saiuEm: 10 * s, voltouEm: 70 * s))
        // Relógio que "voltou" (não deveria acontecer): por segurança, bloqueia.
        XCTAssertTrue(AppLock.precisaBloquear(saiuEm: 70 * s, voltouEm: 10 * s))
    }

    func testVersaoMaisNovaBloqueiaSemApagar() {
        let json = Data(#"{"versao": 99, "ocultarSaldo": true}"#.utf8)
        XCTAssertEqual(ArmazemCofre.decodificar(json), .bloqueado(.versaoDesconhecida(99)))
    }

    func testConteudoEstranhoBloqueia() {
        XCTAssertEqual(ArmazemCofre.decodificar(Data("não é json".utf8)), .bloqueado(.ilegivel))
    }

    func testCofreAntigoComPoucosCamposAbreComPadroes() {
        let json = Data(#"{"versao": 1, "ocultarSaldo": true}"#.utf8)
        guard case .ok(let e) = ArmazemCofre.decodificar(json) else { return XCTFail("deveria abrir") }
        XCTAssertTrue(e.ocultarSaldo)
        XCTAssertTrue(e.contas.isEmpty)
        XCTAssertFalse(e.categorias.isEmpty)
    }

    func testEstadoIdaEVoltaPreservaTudo() throws {
        var e = EstadoPessoal()
        e.ocultarSaldo = true
        e.contas = [Conta(nome: "Banco", tipo: .corrente, saldoInicial: 12_345)]
        let volta = ArmazemCofre.decodificar(try JSONEncoder().encode(e))
        XCTAssertEqual(volta, .ok(e))
    }

    @MainActor
    func testFalhaAoGravarNaoMudaNada() {
        let armazem = ArmazemMemoria()
        let store = RumoStore(armazem: armazem)
        armazem.falharAoSalvar = true
        store.definirOcultarSaldo(true)
        XCTAssertFalse(store.estado.ocultarSaldo)
        XCTAssertNotNil(store.erro)
    }

    @MainActor
    func testOcultarSaldoFicaGuardado() {
        let armazem = ArmazemMemoria()
        RumoStore(armazem: armazem).definirOcultarSaldo(true)
        XCTAssertTrue(RumoStore(armazem: armazem).estado.ocultarSaldo)
    }

    @MainActor
    func testCofreBloqueadoNaoGrava() {
        final class Bloqueado: ArmazemEstado {
            var gravou = false
            func carregar() -> CargaEstado { .bloqueado(.semChave) }
            func salvar(_ estado: EstadoPessoal) throws { gravou = true }
        }
        let a = Bloqueado()
        let store = RumoStore(armazem: a)
        store.definirOcultarSaldo(true)
        XCTAssertEqual(store.bloqueio, .semChave)
        XCTAssertFalse(a.gravou)
    }
}

// MARK: - Etapa 04 · Caixa e lançamentos

final class DinheiroTests: XCTestCase {
    func testLeituraPtBR() {
        XCTAssertEqual(Dinheiro.ler("1.234,56"), 123_456)
        XCTAssertEqual(Dinheiro.ler("R$ 35,90"), 3_590)
        XCTAssertEqual(Dinheiro.ler("35,9"), 3_590)
        XCTAssertEqual(Dinheiro.ler("2000"), 200_000)
        XCTAssertEqual(Dinheiro.ler("0,05"), 5)
    }

    func testRecusaFracaoDeCentavoEEstouro() {
        XCTAssertNil(Dinheiro.ler("1,234"))
        XCTAssertNil(Dinheiro.ler("12.34"))
        XCTAssertNil(Dinheiro.ler("-10"))
        XCTAssertNil(Dinheiro.ler("1e5"))
        XCTAssertNil(Dinheiro.ler("1.000.000.000,00"))
        XCTAssertNil(Dinheiro.ler(""))
    }

    func testDividirDistribuiCentavos() {
        XCTAssertEqual(Dinheiro.dividir(10_000, em: 3), [3_334, 3_333, 3_333])
        XCTAssertEqual(Dinheiro.dividir(10_000, em: 3).reduce(0, +), 10_000)
    }
}

@MainActor
final class CaixaTests: XCTestCase {
    private func storeComContas() -> (RumoStore, Conta, Conta) {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        let banco = Conta(nome: "Banco", tipo: .corrente)
        let carteira = Conta(nome: "Carteira", tipo: .carteira)
        store.salvarConta(banco)
        store.salvarConta(carteira)
        return (store, banco, carteira)
    }

    func testRoteiroDoCaixa() {
        let (store, banco, carteira) = storeComContas()
        let salario = store.estado.categoriasAtivas(.entrada).first { $0.nome == "Salário" }
        store.salvarLancamento(Lancamento(direcao: .entrada, valor: 200_000, dia: dia(2026, 12, 5), contaID: banco.id,
                                          forma: .transferencia, categoriaID: salario?.id, descricao: "Salário"))
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 3_590, dia: dia(2026, 12, 6), contaID: banco.id,
                                          forma: .pix, categoriaID: nil, descricao: "Padaria"))
        XCTAssertEqual(store.estado.saldoTotal, 196_410)

        store.transferir(de: banco.id, para: carteira.id, valor: 10_000, dia: dia(2026, 12, 7))
        XCTAssertEqual(store.estado.saldoTotal, 196_410)
        XCTAssertEqual(store.estado.saldo(conta: carteira.id), 10_000)
        XCTAssertEqual(store.estado.entradas(em: Competencia(ano: 2026, mes: 12)), 200_000)

        store.salvarLancamento(Lancamento(direcao: .saida, valor: 1_000, dia: dia(2026, 12, 8), contaID: carteira.id,
                                          forma: .dinheiro, categoriaID: nil, descricao: "Feira"))
        XCTAssertEqual(store.estado.saldoTotal, 195_410)
    }

    func testDesfazerVoltaOEstado() {
        let (store, banco, _) = storeComContas()
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 5_000, dia: dia(2026, 12, 6), contaID: banco.id,
                                          forma: .pix, categoriaID: nil, descricao: "X"))
        XCTAssertEqual(store.estado.saldoTotal, -5_000)
        store.desfazer()
        XCTAssertEqual(store.estado.saldoTotal, 0)
    }

    func testExcluirUmaPontaApagaATransferenciaInteira() {
        let (store, banco, carteira) = storeComContas()
        store.transferir(de: banco.id, para: carteira.id, valor: 10_000, dia: dia(2026, 12, 7))
        let ponta = store.estado.lancamentos[0]
        store.excluirLancamento(ponta.id)
        XCTAssertTrue(store.estado.lancamentos.isEmpty)
    }

    func testRenomearCategoriaMantemVinculo() {
        let (store, banco, _) = storeComContas()
        var cat = store.estado.categoriasAtivas(.gasto)[0]
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 100, dia: dia(2026, 12, 6), contaID: banco.id,
                                          forma: .pix, categoriaID: cat.id, descricao: "Y"))
        cat.nome = "Supermercado"
        store.salvarCategoria(cat)
        XCTAssertEqual(store.estado.categoria(store.estado.lancamentos[0].categoriaID)?.nome, "Supermercado")
    }

    func testTransferenciaParaAMesmaContaRecusada() {
        let (store, banco, _) = storeComContas()
        store.transferir(de: banco.id, para: banco.id, valor: 100, dia: dia(2026, 12, 7))
        XCTAssertTrue(store.estado.lancamentos.isEmpty)
        XCTAssertNotNil(store.erro)
    }
}

// MARK: - Etapa 05 · Agenda

@MainActor
final class AgendaTests: XCTestCase {
    func testPrevisaoNaoMexeNoCaixaEEfetivarNaoDuplica() throws {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        let banco = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        store.salvarConta(banco)
        let p = Previsao(direcao: .saida, valor: 20_000, dia: dia(2026, 12, 26), descricao: "Presente")
        store.salvarPrevisao(p)
        XCTAssertEqual(store.estado.saldoTotal, 100_000)
        XCTAssertEqual(store.estado.caixaProjetado(ate: dia(2026, 12, 31)), 80_000)

        store.efetivar(p.id, valor: 19_000, dia: dia(2026, 12, 26), contaID: banco.id, forma: .pix)
        store.efetivar(p.id, valor: 19_000, dia: dia(2026, 12, 26), contaID: banco.id, forma: .pix)
        XCTAssertEqual(store.estado.saldoTotal, 81_000)
        XCTAssertEqual(store.estado.lancamentos.count, 1)
        XCTAssertTrue(store.estado.previsoesPendentes.isEmpty)
    }

    func testSerieNoDia31PassaPorFevereiro() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2027, 1, 5) })
        store.criarSerie(SerieMensal(diaAncora: 31, inicio: Competencia(ano: 2027, mes: 1), fim: Competencia(ano: 2027, mes: 3),
                                     direcao: .saida, valor: 50_000, descricao: "Aluguel"))
        let dias = store.estado.previsoes.map(\.dia).sorted()
        XCTAssertEqual(dias, [dia(2027, 1, 31), dia(2027, 2, 28), dia(2027, 3, 31)])
    }

    func testCancelarNaoCriaGastoENaoVolta() {
        let armazem = ArmazemMemoria()
        let store = RumoStore(armazem: armazem, hoje: { dia(2027, 1, 5) })
        store.criarSerie(SerieMensal(diaAncora: 10, inicio: Competencia(ano: 2027, mes: 1), fim: Competencia(ano: 2027, mes: 2),
                                     direcao: .saida, valor: 1_000, descricao: "Academia"))
        let primeira = store.estado.previsoes.sorted { $0.dia < $1.dia }[0]
        store.cancelarPrevisao(primeira.id)
        // Reabrir o app completa as séries de novo: a cancelada não pode voltar.
        let reaberto = RumoStore(armazem: armazem, hoje: { dia(2027, 1, 5) })
        XCTAssertTrue(reaberto.estado.lancamentos.isEmpty)
        XCTAssertEqual(reaberto.estado.previsoes.count, 2)
        XCTAssertEqual(reaberto.estado.previsoesPendentes.count, 1)
    }
}

// MARK: - Etapa 06 · Cartões

@MainActor
final class CartaoTests: XCTestCase {
    let cartao = Cartao(apelido: "Roxinho", diaFechamento: 10, diaVencimento: 17)

    func testCicloComFechamentoInclusivo() {
        XCTAssertEqual(Ciclo.de(dia(2026, 12, 10), cartao: cartao), Competencia(ano: 2026, mes: 12))
        XCTAssertEqual(Ciclo.de(dia(2026, 12, 11), cartao: cartao), Competencia(ano: 2027, mes: 1))
        XCTAssertEqual(Ciclo.vencimento(Competencia(ano: 2026, mes: 12), cartao: cartao), dia(2026, 12, 17))
        let virada = Cartao(apelido: "X", diaFechamento: 28, diaVencimento: 5)
        XCTAssertEqual(Ciclo.vencimento(Competencia(ano: 2026, mes: 12), cartao: virada), dia(2027, 1, 5))
    }

    func testParcelasPagamentoEConsumo() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        let banco = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 50_000)
        store.salvarConta(banco)
        store.salvarCartao(cartao)
        let dez = Competencia(ano: 2026, mes: 12)
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 5), descricao: "Fone", valorTotal: 10_000,
                                        parcelas: 3, cicloInicial: dez))
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez).total, 3_334)
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez.deslocar(1)).total, 3_333)
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez.deslocar(2)).total, 3_333)
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez.deslocar(3)).total, 0)

        store.pagarFatura(cartaoID: cartao.id, ciclo: dez, valor: 2_000, dia: dia(2026, 12, 15), contaID: banco.id)
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez).aberto, 1_334)
        XCTAssertEqual(store.estado.consumo(em: dez), 3_334)
        XCTAssertEqual(store.estado.saldoTotal, 48_000)
        XCTAssertEqual(store.estado.proximasFaturas(cartao: cartao, hoje: dia(2026, 12, 5)).map(\.total), [3_333, 3_333])
    }

    func testEstornoReduzAFatura() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        store.salvarCartao(cartao)
        let dez = Competencia(ano: 2026, mes: 12)
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 2), descricao: "Loja", valorTotal: 8_000, cicloInicial: dez))
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, tipo: .estorno, dia: dia(2026, 12, 4), descricao: "Loja",
                                        valorTotal: 1_000, cicloInicial: dez))
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: dez).total, 7_000)
    }
}

// MARK: - Etapa 07 · Importação

@MainActor
final class ImportacaoTests: XCTestCase {
    let cartao = Cartao(apelido: "Roxinho", diaFechamento: 10, diaVencimento: 17)
    let ciclo = Competencia(ano: 2026, mes: 12)

    private func arquivo(_ itens: [(Int, String, Int)]) -> FaturaArquivo {
        FaturaArquivo(formato: .csv, nomeArquivo: "f.csv", compras: itens.map { d, nome, valor in
            CompraArquivo(data: dia(2026, 12, d).data, descricao: nome, valorCentavos: valor)
        })
    }

    func testPreviaLiquidoCancelarEReimportar() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        store.salvarCartao(cartao)
        let a = arquivo([(3, "Mercado Bom", 8_000), (4, "Mercado Bom", -1_000)])
        let previa = Importador.previa(a, hashArquivo: "h1", cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertEqual(previa.liquido, 7_000)
        XCTAssertEqual(previa.itens.filter(\.marcadoPorPadrao).count, 2)
        // Sem confirmar, nada foi gravado.
        XCTAssertTrue(store.estado.compras.isEmpty)

        XCTAssertTrue(store.confirmarImportacao(previa, selecionados: Set(previa.itens.map(\.id))))
        XCTAssertEqual(store.estado.fatura(cartao: cartao.id, ciclo: ciclo).total, 7_000)

        let deNovo = Importador.previa(a, hashArquivo: "h1", cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertTrue(deNovo.arquivoJaImportado)
        XCTAssertTrue(deNovo.itens.allSatisfy { !$0.marcadoPorPadrao })

        // Outro arquivo com as mesmas linhas: marcadas como possível duplicata.
        let outro = Importador.previa(a, hashArquivo: "h2", cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertTrue(outro.itens.allSatisfy { !$0.marcadoPorPadrao })
    }

    func testDuasComprasIguaisNoMesmoArquivoFicam() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        store.salvarCartao(cartao)
        let previa = Importador.previa(arquivo([(3, "Cafe Central", 900), (3, "Cafe Central", 900)]), hashArquivo: "h",
                                       cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertEqual(previa.itens.filter(\.marcadoPorPadrao).count, 2)
    }

    func testDesfazerLoteTiraSoOQueEleTrouxe() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 5) })
        store.salvarCartao(cartao)
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 1), descricao: "Manual", valorTotal: 500, cicloInicial: ciclo))
        let previa = Importador.previa(arquivo([(3, "Posto Azul", 12_000)]), hashArquivo: "h", cartao: cartao, ciclo: ciclo,
                                       estado: store.estado)
        _ = store.confirmarImportacao(previa, selecionados: Set(previa.itens.map(\.id)))
        XCTAssertEqual(store.estado.compras.count, 2)
        store.desfazerLote(store.estado.lotes[0].id)
        XCTAssertEqual(store.estado.compras.map(\.descricao), ["Manual"])
    }
}
