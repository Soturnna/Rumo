import Foundation

/// Um compromisso ou recebimento que mexe no caixa dentro da janela da projeção.
struct EventoCaixa: Hashable, Identifiable {
    enum Origem: String, Hashable { case previsao, fatura, divida }
    var id: String
    var origem: Origem
    var descricao: String
    /// Dia em que mexe no caixa (o que já venceu e não foi pago conta como hoje).
    var dia: DiaCivil
    /// Positivo = entra; negativo = sai.
    var valor: Int
}

/// Projeção do caixa: saldo de hoje + previsões + faturas em aberto + parcelas pagas por você.
struct ProjecaoCaixa: Hashable {
    var saldoHoje: Int
    var eventos: [EventoCaixa]
    var saldoFinal: Int
    var menorSaldo: Int
    var diaMenor: DiaCivil
    /// Primeiro dia em que o caixa fica negativo (nil = não fica).
    var diaNegativo: DiaCivil?
    /// Dívidas que vencem na janela mas sem valor de parcela conhecido (ficaram de fora da conta).
    var semValor: Int
}

extension EstadoPessoal {
    /// Uma lista única de eventos (a mesma da Agenda), sem contar nada duas vezes:
    /// - fatura: só o que falta pagar (pagamento parcial já baixou o caixa e a fatura);
    /// - dívida em folha não entra (já vem descontada do salário);
    /// - previsão vencida e pendente entra como hoje.
    func projecao(hoje: DiaCivil = .hoje(), dias: Int = 30) -> ProjecaoCaixa {
        let ate = hoje.somandoDias(dias)
        var eventos: [EventoCaixa] = []

        for p in previsoesPendentes where p.dia <= ate {
            eventos.append(EventoCaixa(id: "p-\(p.id)", origem: .previsao, descricao: p.descricao, dia: max(p.dia, hoje),
                                       valor: p.direcao == .entrada ? p.valor : -p.valor))
        }
        for f in faturasEmAberto(hoje: hoje) where f.vencimento <= ate {
            let nome = cartao(f.cartaoID)?.apelido ?? "Cartão"
            eventos.append(EventoCaixa(id: "f-\(f.cartaoID)-\(f.ciclo)", origem: .fatura, descricao: "Fatura \(nome)",
                                       dia: max(f.vencimento, hoje), valor: -f.aberto))
        }
        var semValor = 0
        for d in dividasAtivas where !d.cobrancaEmFolha {
            let s = situacao(d, hoje: hoje)
            guard let primeiro = s.proximoVencimento, primeiro <= ate else { continue }
            guard let parcela = s.parcelaEfetiva else { semValor += 1; continue }
            let semJuros = d.tipo == .pessoa || d.taxa?.centesimos == 0
            var restanteSaldo = s.saldo
            let limite = min(s.parcelasRestantes ?? 12, 12)
            for k in 0..<max(limite, 0) {
                let dia = primeiro.competencia.deslocar(k).dia(d.diaVencimento ?? primeiro.dia)
                guard dia <= ate else { break }
                var valor = parcela
                if semJuros {
                    guard restanteSaldo > 0 else { break }
                    valor = min(parcela, restanteSaldo)
                    restanteSaldo -= valor
                }
                eventos.append(EventoCaixa(id: "d-\(d.id)-\(k)", origem: .divida, descricao: "Parcela · \(d.credor)",
                                           dia: max(dia, hoje), valor: -valor))
            }
        }
        // Saídas antes das entradas no mesmo dia (visão conservadora do menor saldo).
        eventos.sort { ($0.dia, $0.valor, $0.id) < ($1.dia, $1.valor, $1.id) }

        var saldo = saldoTotal
        var menor = saldo, diaMenor = hoje
        var negativo: DiaCivil? = saldo < 0 ? hoje : nil
        for ev in eventos {
            saldo += ev.valor
            if saldo < menor { menor = saldo; diaMenor = ev.dia }
            if saldo < 0 && negativo == nil { negativo = ev.dia }
        }
        return ProjecaoCaixa(saldoHoje: saldoTotal, eventos: eventos, saldoFinal: saldo, menorSaldo: menor,
                             diaMenor: diaMenor, diaNegativo: negativo, semValor: semValor)
    }
}
