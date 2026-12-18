import XCTest
@testable import Rumo

private func dia(_ a: Int, _ m: Int, _ d: Int) -> DiaCivil { DiaCivil(ano: a, mes: m, dia: d) }

/// Casos da auditoria de 17/12/2026: cada um falhava antes da correção.
@MainActor
final class AuditoriaNumerosTests: XCTestCase {
    private let hoje = dia(2026, 12, 14)

    func testProjecaoContaFaturaEParcelaEPagamentoParcialNaoMuda() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 200_000)
        store.salvarConta(conta)
        let cartao = Cartao(apelido: "Cartão", diaFechamento: 3, diaVencimento: 10)
        store.salvarCartao(cartao)
        let ciclo = Ciclo.de(dia(2026, 12, 5), cartao: cartao)
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 5), descricao: "Compra",
                                        valorTotal: 60_000, cicloInicial: ciclo))
        store.salvarDivida(Divida(credor: "App", tipo: .financeira, saldoBase: 180_000, dataBase: dia(2026, 12, 1),
                                  parcela: 30_000, parcelasRestantes: 6, diaVencimento: 20,
                                  primeiroVencimento: dia(2026, 12, 20), taxa: TaxaMensal(centesimos: 390)))
        var p = store.estado.projecao(hoje: hoje)
        XCTAssertEqual(p.saldoFinal, 110_000)
        // Antes só as previsões entravam: aparecia R$ 2.000,00.
        XCTAssertNotEqual(p.saldoFinal, store.estado.saldoTotal)

        store.pagarFatura(cartaoID: cartao.id, ciclo: ciclo, valor: 20_000, dia: hoje, contaID: conta.id)
        XCTAssertEqual(store.estado.saldoTotal, 180_000)
        p = store.estado.projecao(hoje: hoje)
        XCTAssertEqual(p.saldoFinal, 110_000)
    }

    func testProjecaoMostraMenorSaldoEQuandoFicaNegativo() {
        var e = EstadoPessoal()
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 10_000)
        e.contas = [conta]
        e.previsoes = [
            Previsao(direcao: .saida, valor: 30_000, dia: dia(2026, 12, 20), descricao: "Aluguel", contaID: conta.id),
            Previsao(direcao: .entrada, valor: 50_000, dia: dia(2026, 12, 28), descricao: "Salário", contaID: conta.id),
        ]
        let p = e.projecao(hoje: hoje)
        XCTAssertEqual(p.menorSaldo, -20_000)
        XCTAssertEqual(p.diaMenor, dia(2026, 12, 20))
        XCTAssertEqual(p.diaNegativo, dia(2026, 12, 20))
        XCTAssertEqual(p.saldoFinal, 30_000)
    }

    func testExcluirLancamentoDoPagamentoReabreADivida() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 50_000)
        store.salvarConta(conta)
        let d = Divida(credor: "Mãe", tipo: .pessoa, saldoBase: 10_000, dataBase: dia(2026, 12, 1))
        store.salvarDivida(d)
        let previa = PreviaPagamento.calcular(divida: d, saldoAtual: 10_000, valor: 10_000, juros: nil, encargos: nil)
        let id = UUID()
        store.registrarPagamento(id: id, divida: d.id, previa: previa, dia: hoje, contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        XCTAssertTrue(store.estado.divida(d.id)!.quitada)
        XCTAssertEqual(store.estado.totalDevido, 0)

        let lanc = store.estado.pagamentosDivida.first { $0.id == id }!.lancamentoID!
        store.excluirLancamento(lanc)
        XCTAssertEqual(store.estado.saldoTotal, 50_000, "o dinheiro volta para a conta")
        XCTAssertFalse(store.estado.divida(d.id)!.quitada, "a dívida reabre")
        XCTAssertEqual(store.estado.totalDevido, 10_000)
        XCTAssertTrue(store.estado.pagamentosDivida.first { $0.id == id }!.estornado)
    }

    func testQuitacaoManualNaoReabreComEstorno() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 50_000)
        store.salvarConta(conta)
        let d = Divida(credor: "Mãe", tipo: .pessoa, saldoBase: 10_000, dataBase: dia(2026, 12, 1))
        store.salvarDivida(d)
        let previa = PreviaPagamento.calcular(divida: d, saldoAtual: 10_000, valor: 4_000, juros: nil, encargos: nil)
        let id = UUID()
        store.registrarPagamento(id: id, divida: d.id, previa: previa, dia: hoje, contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        store.marcarQuitada(d.id, true)   // a mãe perdoou o resto
        store.estornarPagamento(id)
        XCTAssertTrue(store.estado.divida(d.id)!.quitada)
        XCTAssertEqual(store.estado.saldoTotal, 50_000)
    }

    /// Aceite A: R$ 600 em 6, sem parcela digitada. Pagar R$ 100 → restam 5 de R$ 100.
    func testParcelaCalculadaValeNoPagamento() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        store.salvarConta(conta)
        let d = Divida(credor: "Mãe", tipo: .pessoa, saldoBase: 60_000, dataBase: dia(2026, 12, 1),
                       parcelasRestantes: 6, diaVencimento: 10)
        store.salvarDivida(d)
        let antes = store.estado.situacao(d, hoje: hoje)
        XCTAssertEqual(antes.parcelaEfetiva, 10_000)
        let previa = PreviaPagamento.calcular(divida: d, saldoAtual: antes.saldo, valor: 10_000, juros: nil, encargos: nil,
                                              parcelaEfetiva: antes.parcelaEfetiva)
        XCTAssertTrue(previa.parcelaIntegral)
        store.registrarPagamento(id: UUID(), divida: d.id, previa: previa, dia: hoje, contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        let depois = store.estado.situacao(d, hoje: hoje)
        XCTAssertEqual(depois.parcelasRestantes, 5)
        XCTAssertEqual(depois.parcelaEfetiva, 10_000)
    }

    /// Aceite B: parcela de R$ 100, pagar 2 de 6, informar saldo R$ 400: continuam 4 vencimentos.
    func testAtualizarSaldoNaoDevolveParcelasPagas() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let conta = Conta(nome: "Banco", tipo: .corrente, saldoInicial: 100_000)
        store.salvarConta(conta)
        let d = Divida(credor: "App", tipo: .financeira, saldoBase: 60_000, dataBase: dia(2026, 12, 1), parcela: 10_000,
                       parcelasRestantes: 6, diaVencimento: 10, primeiroVencimento: dia(2027, 1, 10),
                       taxa: TaxaMensal(centesimos: 0))
        store.salvarDivida(d)
        for _ in 0..<2 {
            let s = store.estado.situacao(store.estado.divida(d.id)!, hoje: hoje)
            let previa = PreviaPagamento.calcular(divida: d, saldoAtual: s.saldo, valor: 10_000, juros: nil, encargos: nil,
                                                  parcelaEfetiva: s.parcelaEfetiva)
            store.registrarPagamento(id: UUID(), divida: d.id, previa: previa, dia: hoje, contaID: conta.id,
                                     emFolha: false, modo: nil, competencia: nil)
        }
        var s = store.estado.situacao(store.estado.divida(d.id)!, hoje: hoje)
        XCTAssertEqual(s.parcelasRestantes, 4)
        XCTAssertEqual(s.proximoVencimento, dia(2027, 3, 10))

        store.atualizarSaldo(divida: d.id, saldo: 40_000, dia: hoje)
        s = store.estado.situacao(store.estado.divida(d.id)!, hoje: hoje)
        XCTAssertEqual(s.saldo, 40_000)
        XCTAssertEqual(s.parcelasRestantes, 4, "o prazo não volta atrás")
        XCTAssertEqual(s.proximoVencimento, dia(2027, 3, 10))

        // Um pagamento no mesmo dia, depois da atualização, conta.
        let previa = PreviaPagamento.calcular(divida: store.estado.divida(d.id)!, saldoAtual: s.saldo, valor: 10_000,
                                              juros: nil, encargos: nil, parcelaEfetiva: s.parcelaEfetiva)
        store.registrarPagamento(id: UUID(), divida: d.id, previa: previa, dia: hoje, contaID: conta.id,
                                 emFolha: false, modo: nil, competencia: nil)
        s = store.estado.situacao(store.estado.divida(d.id)!, hoje: hoje)
        XCTAssertEqual(s.saldo, 30_000)
        XCTAssertEqual(s.parcelasRestantes, 3)
    }

    func testArquivarCartaoNaoMudaHistoricoNemEscondeFaturaAntiga() {
        var e = EstadoPessoal()
        var cartao = Cartao(apelido: "Antigo", diaFechamento: 3, diaVencimento: 10)
        e.cartoes = [cartao]
        let cicloNov = Ciclo.de(dia(2026, 11, 5), cartao: cartao)
        let cicloJun = Ciclo.de(dia(2026, 6, 5), cartao: cartao)
        e.compras = [
            CompraCartao(cartaoID: cartao.id, dia: dia(2026, 11, 5), descricao: "Mês passado", valorTotal: 25_000, cicloInicial: cicloNov),
            CompraCartao(cartaoID: cartao.id, dia: dia(2026, 6, 5), descricao: "Bem antiga", valorTotal: 7_000, cicloInicial: cicloJun),
        ]
        let antes = e.consumo(em: cicloNov)
        cartao.arquivado = true
        e.cartoes = [cartao]
        XCTAssertEqual(e.consumo(em: cicloNov), antes)
        XCTAssertEqual(antes, 25_000)
        let abertas = e.faturasEmAberto(hoje: hoje)
        XCTAssertTrue(abertas.contains { $0.ciclo == cicloJun && $0.aberto == 7_000 }, "fatura vencida há 5+ ciclos continua pendente")
    }

    func testDesfazerNaoReexibeSaldoOculto() {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        store.salvarConta(Conta(nome: "Banco", tipo: .corrente, saldoInicial: 1_000))
        store.definirOcultarSaldo(true)
        store.desfazer()
        XCTAssertTrue(store.estado.ocultarSaldo)
        XCTAssertTrue(store.estado.contas.isEmpty)
    }

    func testSalvarFalhandoNaoMudaNadaEAvisa() {
        let armazem = ArmazemMemoria()
        let store = RumoStore(armazem: armazem, hoje: { dia(2026, 12, 14) })
        armazem.falharAoSalvar = true
        store.salvarConta(Conta(nome: "Banco", tipo: .corrente, saldoInicial: 1_000))
        XCTAssertTrue(store.estado.contas.isEmpty)
        XCTAssertNotNil(store.erro, "o formulário usa este erro para não fechar")
    }
}

/// Importação: ID do banco, correspondência consumida uma vez, sinais e linhas rejeitadas.
@MainActor
final class AuditoriaImportacaoTests: XCTestCase {
    private func ofx(_ linhas: [(String, String, String, String)]) -> String {
        let corpo = linhas.map { "<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>\($0.0)<TRNAMT>\($0.1)<FITID>\($0.2)<MEMO>\($0.3)</STMTTRN>" }
            .joined(separator: "\n")
        return "OFXHEADER:100\n<OFX><BANKTRANLIST>\n\(corpo)\n</BANKTRANLIST></OFX>"
    }

    func testDuasComprasIguaisComIdsDiferentesEReimportacaoReordenada() throws {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 14) })
        let cartao = Cartao(apelido: "Cartão", diaFechamento: 3, diaVencimento: 10)
        store.salvarCartao(cartao)
        let ciclo = Competencia(ano: 2027, mes: 1)
        let a = try LeitorFatura.ler(Data(ofx([("20261205", "-15.00", "x1", "Padaria"), ("20261205", "-15.00", "x2", "Padaria")]).utf8),
                                     nomeArquivo: "a.ofx")
        let p1 = Importador.previa(a, hashArquivo: "h1", cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertEqual(p1.itens.filter { $0.situacao == .nova }.count, 2)
        XCTAssertTrue(store.confirmarImportacao(p1, selecionados: Set(p1.itens.map(\.id))))
        XCTAssertEqual(store.estado.compras.compactMap(\.idBanco).sorted(), ["x1", "x2"])

        // Mesmo conteúdo, outra ordem (outro hash): as duas são reconhecidas pelo ID.
        let b = try LeitorFatura.ler(Data(ofx([("20261205", "-15.00", "x2", "Padaria"), ("20261205", "-15.00", "x1", "Padaria"),
                                                ("20261206", "-15.00", "x3", "Padaria")]).utf8), nomeArquivo: "b.ofx")
        let p2 = Importador.previa(b, hashArquivo: "h2", cartao: cartao, ciclo: ciclo, estado: store.estado)
        XCTAssertEqual(p2.itens.filter { $0.situacao == .nova }.count, 1, "só a terceira (ID novo) é nova")
    }

    func testUmaCompraCadastradaExplicaSoUmaLinha() throws {
        var e = EstadoPessoal()
        let cartao = Cartao(apelido: "Cartão", diaFechamento: 3, diaVencimento: 10)
        e.cartoes = [cartao]
        let ciclo = Competencia(ano: 2027, mes: 1)
        e.compras = [CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 5), descricao: "Padaria", valorTotal: 1_500, cicloInicial: ciclo)]
        let csv = "date,title,amount\n2026-12-05,Padaria,15.00\n2026-12-05,Padaria,15.00\n"
        let f = try LeitorFatura.ler(Data(csv.utf8), nomeArquivo: "f.csv")
        let p = Importador.previa(f, hashArquivo: "c", cartao: cartao, ciclo: ciclo, estado: e)
        XCTAssertEqual(p.itens.filter { $0.situacao == .nova }.count, 1)
        XCTAssertEqual(p.itens.filter { $0.situacao != .nova }.count, 1)
    }

    func testSinaisMisturadosNaoInvertemSozinhosELinhaRuimAparece() throws {
        let csv = "date,title,amount\n2026-12-05,Loja A,15.00\n2026-12-06,Loja B,-20.00\n2026-12-07,Loja C,30.00\n2026-12-08,Loja D,-40.00\nxx/yy,Linha quebrada,10\n"
        let f = try LeitorFatura.ler(Data(csv.utf8), nomeArquivo: "f.csv")
        XCTAssertTrue(f.sinaisAmbiguos)
        XCTAssertFalse(f.sinaisInvertidos)
        XCTAssertEqual(f.compras.map(\.valorCentavos), [1_500, -2_000, 3_000, -4_000])
        XCTAssertEqual(f.linhasRejeitadas, 1)
        let trocado = f.comSinaisTrocados()
        XCTAssertEqual(trocado.compras.map(\.valorCentavos), [-1_500, 2_000, -3_000, 4_000])
    }

    func testOFXUsaOTipoDaLinhaParaOSinal() throws {
        // Compras (DEBIT) negativas, como manda o padrão OFX: inverte sem adivinhar.
        let f = try LeitorFatura.ler(Data(ofx([("20261205", "-10.00", "a", "Loja"), ("20261206", "-12.00", "b", "Loja 2")]).utf8),
                                     nomeArquivo: "x.ofx")
        XCTAssertTrue(f.sinaisInvertidos)
        XCTAssertEqual(f.compras.map(\.valorCentavos), [1_000, 1_200])
    }

    func testValorGiganteNaoDerrubaOApp() {
        XCTAssertNil(LeitorFatura.centavos("99999999999999999999999,00"))
        XCTAssertNil(LeitorFatura.centavos("123456789012345678"))
    }
}

/// Cópia de segurança cifrada.
final class CopiaSegurancaTests: XCTestCase {
    private func estadoExemplo() -> EstadoPessoal {
        var e = EstadoPessoal()
        e.contas = [Conta(nome: "Conta exemplo", tipo: .corrente, saldoInicial: 12_345)]
        return e
    }

    func testIdaEVolta() throws {
        let base = estadoExemplo()
        let dados = try CopiaSeguranca.exportar(base, senha: "senha-forte-1", rodadas: 100_000)
        let volta = try CopiaSeguranca.abrir(dados, senha: "senha-forte-1")
        XCTAssertEqual(volta, base)
        XCTAssertEqual(volta.contas.first?.saldoInicial, 12_345)
        // O conteúdo não aparece em texto claro.
        XCTAssertNil(String(data: dados, encoding: .utf8)?.range(of: "Conta exemplo"))
    }

    func testSenhaErradaArquivoAlteradoEVersaoFutura() throws {
        let dados = try CopiaSeguranca.exportar(estadoExemplo(), senha: "senha-forte-1", rodadas: 100_000)
        XCTAssertThrowsError(try CopiaSeguranca.abrir(dados, senha: "outra-senha")) {
            XCTAssertEqual($0 as? CopiaSeguranca.Erro, .senhaErradaOuAlterado)
        }
        var obj = try JSONSerialization.jsonObject(with: dados) as! [String: Any]
        obj["rodadas"] = 100_001
        let alterado = try JSONSerialization.data(withJSONObject: obj)
        XCTAssertThrowsError(try CopiaSeguranca.abrir(alterado, senha: "senha-forte-1")) {
            XCTAssertEqual($0 as? CopiaSeguranca.Erro, .senhaErradaOuAlterado)
        }
        obj["rodadas"] = 100_000
        obj["versao"] = 99
        let futuro = try JSONSerialization.data(withJSONObject: obj)
        XCTAssertThrowsError(try CopiaSeguranca.abrir(futuro, senha: "senha-forte-1")) {
            XCTAssertEqual($0 as? CopiaSeguranca.Erro, .versaoFutura)
        }
        XCTAssertThrowsError(try CopiaSeguranca.exportar(estadoExemplo(), senha: "curta")) {
            XCTAssertEqual($0 as? CopiaSeguranca.Erro, .senhaCurta)
        }
    }

    @MainActor
    func testRestaurarSubstituiEDaParaDesfazer() throws {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { DiaCivil(ano: 2026, mes: 12, dia: 14) })
        store.salvarConta(Conta(nome: "Atual", tipo: .corrente, saldoInicial: 1))
        let dados = try CopiaSeguranca.exportar(estadoExemplo(), senha: "senha-forte-1", rodadas: 100_000)
        XCTAssertTrue(store.restaurar(try CopiaSeguranca.abrir(dados, senha: "senha-forte-1")))
        XCTAssertEqual(store.estado.contas.map(\.nome), ["Conta exemplo"])
        store.desfazer()
        XCTAssertEqual(store.estado.contas.map(\.nome), ["Atual"])
    }
}

