import Foundation

/// Modo de teste de interface (Maestro no simulador do GitHub Actions).
///
/// Só existe em builds de depuração: o app instalado (Release) nunca entra aqui.
/// Abre sem Face ID, com dados INVENTADOS só na memória (nada vai para o cofre).
enum ModoTesteUI {
    #if RUMO_TESTE_UI
    /// Build "Rumo Teste" (artefato separado, nunca a Release): sempre em modo de teste.
    static let ativo = true
    #elseif DEBUG
    /// Ligado por argumento de lançamento: `-RumoTesteUI true`.
    static var ativo: Bool {
        ProcessInfo.processInfo.arguments.contains("-RumoTesteUI")
            || UserDefaults.standard.bool(forKey: "RumoTesteUI")
    }
    #else
    static let ativo = false
    #endif

    /// Estado fictício que cobre as telas: saldo negativo, cartão, orçamento e os três tipos de dívida.
    static func estado(hoje: DiaCivil = .hoje()) -> EstadoPessoal {
        var e = EstadoPessoal()
        // Saldo inicial cobre o histórico dos meses anteriores: o saldo de hoje continua −R$ 10,00.
        let conta = Conta(nome: "Conta exemplo", tipo: .corrente, saldoInicial: 5_000 + 3 * 2_990 + 5 * 1_500)
        e.contas = [conta]
        e.orcamentoMensal = 100_000
        let cat = e.categorias.first?.id
        e.lancamentos = [
            Lancamento(direcao: .saida, valor: 6_000, dia: hoje, contaID: conta.id, forma: .debito,
                       categoriaID: cat, descricao: "Mercado exemplo"),
        ]
        // Histórico para "Gastos a revisar": assinatura em 3 meses seguidos e 5 deliveries pequenos no mês passado.
        let delivery = e.categorias.first { $0.nome == "Delivery" }?.id
        for k in 1...3 {
            e.lancamentos.append(Lancamento(direcao: .saida, valor: 2_990, dia: hoje.competencia.deslocar(-k).dia(10),
                                            contaID: conta.id, forma: .debito, categoriaID: nil, descricao: "Streaming exemplo"))
        }
        for d in 1...5 {
            e.lancamentos.append(Lancamento(direcao: .saida, valor: 1_500, dia: hoje.competencia.deslocar(-1).dia(d + 10),
                                            contaID: conta.id, forma: .pix, categoriaID: delivery, descricao: "Pedido exemplo"))
        }
        // Meta da mudança com três meses completos de aportes (ritmo de R$ 400).
        e.meta = MetaMudanca(caucao: 300_000, frete: 50_000, moveis: 100_000, reserva: 50_000,
                             mesAlvo: hoje.competencia.deslocar(10), inicial: 0, criadaEm: hoje.competencia.deslocar(-4).dia(20))
        e.movimentosMeta = (1...3).map { MovimentoMeta(tipo: .aporte, valor: 40_000, dia: hoje.competencia.deslocar(-$0).dia(5)) }
        let cartao = Cartao(apelido: "Cartão exemplo", diaFechamento: 3, diaVencimento: 10)
        e.cartoes = [cartao]
        e.compras = [
            CompraCartao(cartaoID: cartao.id, dia: hoje, descricao: "Farmácia exemplo",
                         valorTotal: 12_000, parcelas: 3, cicloInicial: Ciclo.de(hoje, cartao: cartao),
                         categoriaID: cat),
        ]
        e.dividas = [
            Divida(credor: "Pessoa exemplo", tipo: .pessoa, saldoBase: 30_000, dataBase: hoje,
                   parcelasRestantes: 3),
            Divida(credor: "Financeira exemplo", tipo: .financeira, saldoBase: 60_000, dataBase: hoje,
                   parcelasRestantes: 6),
            Divida(credor: "Consignado exemplo", tipo: .consignado, saldoBase: 100_000, dataBase: hoje,
                   parcela: 25_000, parcelasRestantes: 4, diaVencimento: 5,
                   taxa: TaxaMensal(centesimos: 180)),
        ]
        return e
    }
}
