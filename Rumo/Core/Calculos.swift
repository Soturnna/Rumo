import Foundation

/// Contas puras sobre o estado (sem efeitos). Tudo em centavos.
extension EstadoPessoal {

    // MARK: Consultas simples

    func conta(_ id: UUID?) -> Conta? { contas.first { $0.id == id } }
    func categoria(_ id: UUID?) -> Categoria? { categorias.first { $0.id == id } }
    func cartao(_ id: UUID?) -> Cartao? { cartoes.first { $0.id == id } }
    var contasAtivas: [Conta] { contas.filter { !$0.arquivada } }
    var cartoesAtivos: [Cartao] { cartoes.filter { !$0.arquivado } }
    func categoriasAtivas(_ tipo: Categoria.Tipo) -> [Categoria] {
        categorias.filter { $0.tipo == tipo && !$0.arquivada }
    }

    // MARK: Caixa

    func saldo(conta id: UUID) -> Int {
        let inicial = conta(id)?.saldoInicial ?? 0
        return lancamentos.filter { $0.contaID == id }.reduce(inicial) { $0 + $1.assinado }
    }

    /// Soma de todas as contas ativas (transferências entre elas não mudam o total).
    var saldoTotal: Int { contasAtivas.reduce(0) { $0 + saldo(conta: $1.id) } }

    /// Entradas de caixa do mês (sem transferências internas).
    func entradas(em c: Competencia) -> Int {
        lancamentos.filter { $0.direcao == .entrada && !$0.ehInterno && $0.dia.competencia == c }
            .reduce(0) { $0 + $1.valor }
    }

    /// Saídas de caixa do mês (inclui pagamento de fatura, que é dinheiro saindo; exclui transferências).
    func saidasDeCaixa(em c: Competencia) -> Int {
        lancamentos.filter { $0.direcao == .saida && $0.origem != .transferencia && $0.dia.competencia == c }
            .reduce(0) { $0 + $1.valor }
    }

    /// Consumo por competência: gastos à vista do mês + parcelas de cartão do ciclo + juros de dívidas pagos.
    /// Pagar a fatura não entra (seria contar a mesma compra duas vezes).
    func consumo(em c: Competencia) -> Int {
        let avista = lancamentos.filter { $0.direcao == .saida && !$0.ehInterno && $0.dia.competencia == c }
            .reduce(0) { $0 + $1.valor }
        // Todos os cartões, inclusive arquivados: arquivar não muda o que já foi gasto.
        let cartao = cartoes.reduce(0) { $0 + fatura(cartao: $1.id, ciclo: c).total }
        return avista + cartao + jurosPagos(em: c)
    }

    // MARK: Agenda

    /// Previsões pendentes ordenadas por dia (vencidas primeiro).
    var previsoesPendentes: [Previsao] {
        previsoes.filter { $0.estado == .pendente }.sorted { ($0.dia, $0.descricao) < ($1.dia, $1.descricao) }
    }

    /// Projeção do caixa: saldo de hoje mais as previsões pendentes até `ate` (inclusive).
    func caixaProjetado(ate dia: DiaCivil) -> Int {
        previsoesPendentes.filter { $0.dia <= dia }
            .reduce(saldoTotal) { $0 + ($1.direcao == .entrada ? $1.valor : -$1.valor) }
    }
}

// MARK: - Cartão: ciclos e faturas

enum Ciclo {
    /// Em que fatura (ciclo = mês do fechamento) cai uma compra.
    /// O dia do fechamento é inclusivo: comprou no dia que fecha, entra nessa fatura.
    static func de(_ dia: DiaCivil, cartao: Cartao) -> Competencia {
        let c = dia.competencia
        let fechamento = c.dia(cartao.diaFechamento)
        return dia <= fechamento ? c : c.deslocar(1)
    }

    static func fechamento(_ ciclo: Competencia, cartao: Cartao) -> DiaCivil { ciclo.dia(cartao.diaFechamento) }

    /// O vencimento vem depois do fechamento: se o dia é menor ou igual, é no mês seguinte.
    static func vencimento(_ ciclo: Competencia, cartao: Cartao) -> DiaCivil {
        cartao.diaVencimento > cartao.diaFechamento
            ? ciclo.dia(cartao.diaVencimento)
            : ciclo.deslocar(1).dia(cartao.diaVencimento)
    }

    /// Ciclo cuja fatura vence no mês informado (para arquivos que trazem o mês do vencimento).
    static func cicloQueVenceEm(_ mesVencimento: Competencia, cartao: Cartao) -> Competencia {
        cartao.diaVencimento > cartao.diaFechamento ? mesVencimento : mesVencimento.deslocar(-1)
    }
}

/// Uma linha da fatura: uma parcela de compra ou um estorno.
struct ItemFatura: Identifiable, Hashable {
    var id: String { "\(compraID)-\(numero)" }
    var compraID: UUID
    var descricao: String
    var dia: DiaCivil
    var numero: Int
    var de: Int
    /// Positivo para compra, negativo para estorno.
    var valor: Int
    var categoriaID: UUID?

    var rotuloParcela: String? { de > 1 ? "\(numero)/\(de)" : nil }
}

struct Fatura: Hashable {
    var cartaoID: UUID
    var ciclo: Competencia
    var itens: [ItemFatura]
    var pago: Int
    var fechamento: DiaCivil
    var vencimento: DiaCivil

    var total: Int { itens.reduce(0) { $0 + $1.valor } }
    var aberto: Int { max(total - pago, 0) }
    /// Pago a mais (crédito para a próxima).
    var credito: Int { max(pago - total, 0) }
}

extension EstadoPessoal {
    func itens(cartao id: UUID, ciclo: Competencia) -> [ItemFatura] {
        var itens: [ItemFatura] = []
        for compra in compras where compra.cartaoID == id {
            switch compra.tipo {
            case .estorno:
                if compra.cicloInicial == ciclo {
                    itens.append(ItemFatura(compraID: compra.id, descricao: compra.descricao, dia: compra.dia,
                                            numero: 1, de: 1, valor: -compra.valorTotal, categoriaID: compra.categoriaID))
                }
            case .compra:
                let valores = compra.valoresParcelas
                let indice = compra.cicloInicial.meses(ate: ciclo)
                guard indice >= 0, indice < valores.count else { continue }
                itens.append(ItemFatura(compraID: compra.id, descricao: compra.descricao, dia: compra.dia,
                                        numero: indice + 1, de: valores.count, valor: valores[indice],
                                        categoriaID: compra.categoriaID))
            }
        }
        return itens.sorted { ($0.dia, $0.descricao) > ($1.dia, $1.descricao) }
    }

    func fatura(cartao id: UUID, ciclo: Competencia) -> Fatura {
        let pago = pagamentosFatura.filter { $0.cartaoID == id && $0.ciclo == ciclo }.reduce(0) { $0 + $1.valor }
        let c = cartao(id) ?? Cartao(apelido: "", diaFechamento: 1, diaVencimento: 10)
        return Fatura(cartaoID: id, ciclo: ciclo, itens: itens(cartao: id, ciclo: ciclo), pago: pago,
                      fechamento: Ciclo.fechamento(ciclo, cartao: c), vencimento: Ciclo.vencimento(ciclo, cartao: c))
    }

    /// Fatura que está recebendo as compras de hoje.
    func cicloAtual(cartao: Cartao, hoje: DiaCivil = .hoje()) -> Competencia { Ciclo.de(hoje, cartao: cartao) }

    /// Faturas futuras com parcelas já conhecidas (a partir do ciclo seguinte ao atual).
    func proximasFaturas(cartao: Cartao, hoje: DiaCivil = .hoje(), limite: Int = 12) -> [Fatura] {
        let atual = cicloAtual(cartao: cartao, hoje: hoje)
        return (1...limite).map { fatura(cartao: cartao.id, ciclo: atual.deslocar($0)) }.filter { !$0.itens.isEmpty }
    }

    /// Faturas com saldo em aberto que ainda vão vencer ou já venceram (para a agenda).
    /// Olha desde a primeira compra do cartão (até 10 anos), inclusive cartões arquivados:
    /// uma fatura antiga sem pagar continua pendente até ser resolvida.
    func faturasEmAberto(hoje: DiaCivil = .hoje()) -> [Fatura] {
        cartoes.flatMap { cartao -> [Fatura] in
            let atual = cicloAtual(cartao: cartao, hoje: hoje)
            let primeiro = compras.filter { $0.cartaoID == cartao.id }.map(\.cicloInicial).min() ?? atual
            let meses = min(max((atual.ano * 12 + atual.mes) - (primeiro.ano * 12 + primeiro.mes), 0), 120)
            return (-meses...0).map { fatura(cartao: cartao.id, ciclo: atual.deslocar($0)) }.filter { $0.aberto > 0 }
        }
        .sorted { $0.vencimento < $1.vencimento }
    }
}
