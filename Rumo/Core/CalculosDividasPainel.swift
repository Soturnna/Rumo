import Foundation

// MARK: - Dívidas

/// Situação calculada de uma dívida.
struct SituacaoDivida: Hashable {
    var divida: Divida
    /// Saldo base menos o que foi amortizado depois da data-base.
    var saldo: Int
    /// Há pagamento sem composição conhecida: o saldo real pode ser menor. Peça o saldo atualizado.
    var saldoAConfirmar: Bool
    var parcelasRestantes: Int?
    var proximoVencimento: DiaCivil?
    var ultimoVencimento: DiaCivil?
    var pagamentos: [PagamentoDivida]
    /// Parcela informada ou, sem juros, saldo dividido pelas restantes (exato, não estimado).
    var parcelaEfetiva: Int?
    var parcelaCalculada: Bool { divida.parcela == nil && parcelaEfetiva != nil }

    var quitada: Bool { divida.quitada || (saldo <= 0 && !saldoAConfirmar) }
}

extension EstadoPessoal {
    func divida(_ id: UUID?) -> Divida? { dividas.first { $0.id == id } }

    func pagamentos(divida id: UUID) -> [PagamentoDivida] {
        pagamentosDivida.filter { $0.dividaID == id }.sorted { $0.dia > $1.dia }
    }

    func situacao(_ d: Divida, hoje: DiaCivil = .hoje()) -> SituacaoDivida {
        let pags = pagamentos(divida: d.id)
        let naBase = Set(d.pagamentosNaBase ?? [])
        let validos = pags.filter { !$0.estornado && $0.dia >= d.dataBase && !naBase.contains($0.id) }
        let amortizado = validos.reduce(0) { $0 + ($1.amortizacao ?? 0) }
        let aConfirmar = validos.contains { $0.amortizacao == nil }
        let pagasIntegrais = validos.filter(\.parcelaIntegral).count
        let restantes = d.parcelasRestantes.map { max($0 - pagasIntegrais, 0) }
        let proximo = Self.proximoVencimento(d, hoje: hoje, pagasDesdeBase: pagasIntegrais)
        var ultimo: DiaCivil?
        if let proximo, let restantes, restantes > 0, let diaV = d.diaVencimento {
            ultimo = proximo.competencia.deslocar(restantes - 1).dia(diaV)
        }
        let saldo = max(d.saldoBase - amortizado, 0)
        var parcela = d.parcela
        if parcela == nil, d.taxa?.centesimos == 0 || d.tipo == .pessoa, let r = restantes, r > 0, saldo > 0 {
            parcela = Dinheiro.dividir(saldo, em: r).first
        }
        return SituacaoDivida(divida: d, saldo: saldo, saldoAConfirmar: aConfirmar,
                              parcelasRestantes: restantes, proximoVencimento: (restantes ?? 1) > 0 ? proximo : nil,
                              ultimoVencimento: ultimo, pagamentos: pags, parcelaEfetiva: parcela)
    }

    /// Próximo vencimento: a partir do primeiro vencimento informado, avança uma competência por parcela paga.
    static func proximoVencimento(_ d: Divida, hoje: DiaCivil, pagasDesdeBase: Int) -> DiaCivil? {
        guard let diaV = d.diaVencimento else { return d.primeiroVencimento }
        if let primeiro = d.primeiroVencimento {
            return primeiro.competencia.deslocar(pagasDesdeBase).dia(diaV)
        }
        // Sem primeiro vencimento: o próximo dia `diaV` a partir de hoje.
        let esteMes = hoje.competencia.dia(diaV)
        return esteMes >= hoje ? esteMes : hoje.competencia.deslocar(1).dia(diaV)
    }

    var dividasAtivas: [Divida] { dividas.filter { !$0.quitada } }

    /// Dívidas com prazo, mas sem parcela conhecida (o "sai por mês" fica incompleto).
    var dividasSemParcela: Int {
        dividasAtivas.filter { situacao($0).parcelaEfetiva == nil && $0.parcelasRestantes != nil }.count
    }

    var totalDevido: Int { dividasAtivas.reduce(0) { $0 + situacao($1).saldo } }

    /// Compromisso mensal contratado, separado entre folha e caixa.
    var compromissoMensal: (folha: Int, caixa: Int) {
        var folha = 0, caixa = 0
        for d in dividasAtivas {
            let s = situacao(d)
            guard let p = s.parcelaEfetiva, (s.parcelasRestantes ?? 1) > 0, s.saldo > 0 || s.saldoAConfirmar else { continue }
            if d.cobrancaEmFolha { folha += p } else { caixa += p }
        }
        return (folha, caixa)
    }

    /// Última data contratual de todas as dívidas, ou nil se alguma não tem prazo calculável.
    var quitacaoGlobal: (data: DiaCivil?, completa: Bool) {
        var ultima: DiaCivil?
        var completa = true
        for d in dividasAtivas {
            let s = situacao(d)
            if let u = s.ultimoVencimento { ultima = max(ultima ?? u, u) } else { completa = false }
        }
        return (ultima, completa)
    }

    /// Juros de dívidas pagos no mês: são despesa (uma vez só); o principal não é consumo.
    func jurosPagos(em c: Competencia) -> Int {
        pagamentosDivida.filter { !$0.estornado && $0.dia.competencia == c }
            .reduce(0) { $0 + ($1.juros ?? 0) + ($1.encargos ?? 0) }
    }
}

/// Prévia de um pagamento de dívida (o que vai acontecer ao deslizar).
struct PreviaPagamento: Hashable {
    var valor: Int
    var juros: Int?
    var encargos: Int?
    var amortizacao: Int?
    var saldoAntes: Int
    var saldoDepois: Int?
    var parcelaIntegral: Bool

    /// `parcelaEfetiva`: a parcela que o app usa para essa dívida (digitada ou calculada sem juros).
    static func calcular(divida d: Divida, saldoAtual: Int, valor: Int, juros: Int?, encargos: Int?,
                         parcelaEfetiva: Int? = nil) -> PreviaPagamento {
        var amort: Int?
        if let juros {
            amort = max(valor - juros - (encargos ?? 0), 0)
        } else if d.tipo == .pessoa || d.taxa == TaxaMensal(centesimos: 0) {
            // Sem juros (pessoa ou taxa zero): tudo abate o saldo.
            amort = max(valor - (encargos ?? 0), 0)
        }
        let integral = (parcelaEfetiva ?? d.parcela).map { valor >= $0 } ?? false
        return PreviaPagamento(valor: valor, juros: juros, encargos: encargos, amortizacao: amort, saldoAntes: saldoAtual,
                               saldoDepois: amort.map { max(saldoAtual - $0, 0) }, parcelaIntegral: integral)
    }
}

// MARK: - Painel do mês (Etapa 09)

struct ResumoMensal: Hashable {
    struct Dia: Hashable, Identifiable {
        var id: Int { dia.dia }
        var dia: DiaCivil
        var avista: Int
        var cartao: Int
        var total: Int { avista + cartao }
    }

    var competencia: Competencia
    var entradas: Int
    var saidasCaixa: Int
    var consumoAvista: Int
    var consumoCartao: Int
    var juros: Int
    /// Parcelas de compras feitas em meses anteriores que caem neste mês.
    var parcelasAnteriores: Int
    var dias: [Dia]
    var previsto: Int
    var orcamento: Int?

    var consumo: Int { consumoAvista + consumoCartao + juros }

    /// Percentual inteiro do orçamento (nil sem orçamento; nunca divide por zero).
    var percentual: Int? {
        guard let o = orcamento, o > 0 else { return nil }
        return Int((Double(consumo) * 100 / Double(o)).rounded(.down))
    }
    var restante: Int? { orcamento.map { $0 - consumo } }
}

extension EstadoPessoal {
    func resumo(_ c: Competencia, hoje: DiaCivil = .hoje()) -> ResumoMensal {
        let avistaLanc = lancamentos.filter { $0.direcao == .saida && !$0.ehInterno && $0.dia.competencia == c }
        var dias = (1...c.quantidadeDeDias).map { ResumoMensal.Dia(dia: c.dia($0), avista: 0, cartao: 0) }
        for l in avistaLanc { dias[l.dia.dia - 1].avista += l.valor }
        var cartao = 0, anteriores = 0
        for k in cartoes {
            for item in itens(cartao: k.id, ciclo: c) {
                cartao += item.valor
                if item.dia.competencia == c && item.numero == 1 {
                    dias[item.dia.dia - 1].cartao += item.valor
                } else {
                    anteriores += item.valor
                }
            }
        }
        let previsto = previsoesPendentes.filter { $0.competencia == c && $0.direcao == .saida }.reduce(0) { $0 + $1.valor }
        return ResumoMensal(competencia: c, entradas: entradas(em: c), saidasCaixa: saidasDeCaixa(em: c),
                            consumoAvista: avistaLanc.reduce(0) { $0 + $1.valor }, consumoCartao: cartao,
                            juros: jurosPagos(em: c), parcelasAnteriores: anteriores, dias: dias,
                            previsto: previsto, orcamento: orcamentoMensal)
    }

    /// O que explica a barra de um dia.
    func itensDoDia(_ dia: DiaCivil) -> [(descricao: String, valor: Int, cartao: Bool)] {
        var r: [(String, Int, Bool)] = lancamentos
            .filter { $0.direcao == .saida && !$0.ehInterno && $0.dia == dia }
            .map { ($0.descricao.isEmpty ? (categoria($0.categoriaID)?.nome ?? "Gasto") : $0.descricao, $0.valor, false) }
        for k in cartoes {
            for item in itens(cartao: k.id, ciclo: dia.competencia) where item.dia == dia && item.numero == 1 {
                r.append((item.descricao, item.valor, true))
            }
        }
        return r.map { (descricao: $0.0, valor: $0.1, cartao: $0.2) }
    }
}
