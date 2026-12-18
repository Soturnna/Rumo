import Foundation

/// Etapa 19 · Relatório RUMO-MD/1: o mesmo retrato mensal para análise externa opcional.
/// Determinístico: mesmo estado + mesmo mapa de códigos + mesmo corte = mesmos bytes.
/// Nunca contém texto livre (descrições, notas, nomes): só números, datas, códigos e categorias padrão.
enum RelatorioMD {
    static let versao = "RUMO-MD/1"
    static let secoes = ["Resumo do mês", "Entradas e saídas por categoria", "Cartão", "Dívidas",
                         "Meta da mudança", "Gastos ineficientes", "Gastos futuros"]

    static func nomeArquivo(_ c: Competencia) -> String { String(format: "Rumo-%04d-%02d.md", c.ano, c.mes) }

    static func gerar(_ e: EstadoPessoal, competencia c: Competencia, corte hoje: DiaCivil, mapa: MapaCodigos) throws -> ConteudoSeguro {
        try FiltroSaida.liberar(texto(e, competencia: c, corte: hoje, mapa: mapa))
    }

    static func saldoAte(_ e: EstadoPessoal, _ dia: DiaCivil) -> Int {
        e.contasAtivas.reduce(0) { soma, conta in
            soma + e.lancamentos.filter { $0.contaID == conta.id && $0.dia <= dia }.reduce(conta.saldoInicial) { $0 + $1.assinado }
        }
    }

    static func texto(_ e: EstadoPessoal, competencia c: Competencia, corte hoje: DiaCivil, mapa: MapaCodigos) -> String {
        func r(_ v: Int) -> String { Dinheiro.texto(v) }
        let fimMes = c.deslocar(1).dia(1).somandoDias(-1)
        let parcial = hoje < fimMes
        let ate = min(fimMes, hoje)
        var l: [String] = []
        l.append(String(format: "# %@ • %04d-%02d", versao, c.ano, c.mes))
        l.append("Corte \(hoje.description) • BRL • São Paulo • \(parcial ? "mês parcial" : "mês fechado")")
        l.append("Caixa por data do pagamento. Consumo por competência (cartão pelo ciclo da fatura). Valores futuros fora do realizado.")
        l.append("Códigos (P, L, C, D, A, K, F) valem só neste documento.")

        // 1 · Resumo
        l.append(""); l.append("## \(secoes[0])")
        let inicial = saldoAte(e, c.dia(1).somandoDias(-1))
        let final = saldoAte(e, ate)
        let reservado = e.reservadoMeta
        l.append("Inicial \(r(inicial)) | Entradas \(r(e.entradas(em: c))) | Saídas de caixa \(r(e.saidasDeCaixa(em: c)))")
        l.append("Final \(r(final)) | Reservado para a mudança \(r(reservado)) | Livre \(r(final - reservado))")
        let res = e.resumo(c, hoje: hoje)
        var consumo = "Consumo \(r(res.consumo)) (à vista \(r(res.consumoAvista)), cartão \(r(res.consumoCartao))"
        if res.juros > 0 { consumo += ", juros de dívidas \(r(res.juros))" }
        consumo += ")."
        l.append(consumo + (res.orcamento.map { " Orçamento \(r($0))." } ?? " Orçamento não informado."))

        // 2 · Categorias
        l.append(""); l.append("## \(secoes[1])")
        let doMes = e.lancamentos.filter { $0.dia.competencia == c && $0.origem != .transferencia }
        var caixa: [String: Int] = [:]
        for lc in doMes {
            let nome: String
            switch lc.origem {
            case .pagamentoFatura: nome = "Pagamento de fatura"
            case .pagamentoDivida: nome = "Pagamento de dívida"
            default: nome = FiltroSaida.categoria(e.categoria(lc.categoriaID), mapa: mapa)
            }
            caixa[nome, default: 0] += lc.assinado
        }
        l.append(caixa.isEmpty ? "Caixa | sem movimentos no mês"
                 : "Caixa | " + caixa.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map { "\($0.key) \(Dinheiro.texto($0.value, sinal: true))" }.joined(separator: " | "))
        var cons: [String: Int] = [:]
        for lc in doMes where lc.direcao == .saida && !lc.ehInterno {
            cons[FiltroSaida.categoria(e.categoria(lc.categoriaID), mapa: mapa), default: 0] += lc.valor
        }
        for k in e.cartoes {
            for item in e.itens(cartao: k.id, ciclo: c) {
                cons[FiltroSaida.categoria(e.categoria(item.categoriaID), mapa: mapa), default: 0] += item.valor
            }
        }
        l.append(cons.isEmpty ? "Consumo | sem consumo no mês"
                 : "Consumo | " + cons.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map { "\($0.key) \(r($0.value))" }.joined(separator: " | "))
        l.append("Pagar fatura ou dívida não gera consumo adicional.")

        // 3 · Cartão
        l.append(""); l.append("## \(secoes[2])")
        let cartoesComDados = e.cartoes.filter { k in e.compras.contains { $0.cartaoID == k.id } }
        if cartoesComDados.isEmpty { l.append("Sem cartões com compras.") }
        for k in cartoesComDados.sorted(by: { mapa.codigo(.cartao, $0.id.uuidString) < mapa.codigo(.cartao, $1.id.uuidString) }) {
            let cod = mapa.codigo(.cartao, k.id.uuidString)
            let f = e.fatura(cartao: k.id, ciclo: c)
            l.append("\(cod) | fatura \(c.curto) | total \(r(f.total)) | pago \(r(f.pago)) | aberto \(r(f.aberto)) | vence \(f.vencimento.description)" + (k.arquivado ? " | arquivado" : ""))
            let proximas = (1...3).map { e.fatura(cartao: k.id, ciclo: c.deslocar($0)) }.filter { $0.total != 0 }
            if !proximas.isEmpty {
                l.append("Próximas: " + proximas.map { "\($0.ciclo.curto) \(r($0.total)) (\($0.itens.filter { $0.de > 1 }.count) parcela(s))" }.joined(separator: " | "))
            }
        }

        // 4 · Dívidas
        l.append(""); l.append("## \(secoes[3])")
        let ativas = e.dividasAtivas
        if ativas.isEmpty { l.append("Sem dívidas ativas.") }
        for d in ativas.sorted(by: { mapa.codigo(.credor, $0.id.uuidString) < mapa.codigo(.credor, $1.id.uuidString) }) {
            let s = e.situacao(d, hoje: hoje)
            let tipo = d.tipo == .pessoa ? "pessoa" : d.tipo == .consignado ? "consignado CLT" : "app/financeira"
            var linha = "\(mapa.codigo(.credor, d.id.uuidString)) | \(tipo) | saldo \(r(s.saldo))\(s.saldoAConfirmar ? " (a confirmar)" : "")"
            if let o = d.valorOriginal { linha += " | original \(r(o))" }
            linha += " | parcela " + (s.parcelaEfetiva.map { r($0) + (s.parcelaCalculada ? " (calculada)" : "") } ?? "não informada")
            if let n = s.parcelasRestantes { linha += " | \(n) restante(s)" }
            linha += " | juros " + d.textoJuros
            if d.cobrancaEmFolha { linha += " | descontada em folha" }
            if let v = s.proximoVencimento { linha += " | próximo \(v.description)" }
            if let u = s.ultimoVencimento { linha += " | último \(u.competencia.curto)" }
            l.append(linha)
        }
        if !ativas.isEmpty {
            let m = e.compromissoMensal
            l.append("Total devido \(r(e.totalDevido)) | por mês \(r(m.folha + m.caixa)) (folha \(r(m.folha)), caixa \(r(m.caixa)))")
            let entrada = e.entradaSimulacao(hoje: hoje)
            if entrada.elegiveis.isEmpty {
                l.append("Estratégias sem comparação disponível (faltam taxa ou parcela).")
            } else {
                let orc = entrada.folha + entrada.caixa
                let av = SimuladorDividas.simular(entrada.elegiveis, orcamento: orc, estrategia: .avalanche, inicio: hoje.competencia.deslocar(1))
                let bn = SimuladorDividas.simular(entrada.elegiveis, orcamento: orc, estrategia: .bolaDeNeve, inicio: hoje.competencia.deslocar(1))
                func t(_ x: ResultadoSimulacao) -> String {
                    x.mesesAteQuitar.map { "\($0) meses, juros \(r(x.jurosTotal))" } ?? "sem data com este orçamento"
                }
                l.append("Estratégias com \(r(orc))/mês: avalanche \(t(av)) | bola de neve \(t(bn)). Fora da conta: \(entrada.foraDaConta.count).")
            }
        }

        // 5 · Meta
        l.append(""); l.append("## \(secoes[4])")
        if let meta = e.meta, let s = e.situacaoMeta(hoje: hoje) {
            l.append("Caução e aluguéis \(r(meta.caucao)) | frete \(r(meta.frete)) | móveis \(r(meta.moveis)) | reserva \(r(meta.reserva))")
            l.append("Total \(r(s.total)) | guardado \(r(s.reservado)) | faltam \(r(s.restante))")
            switch s.prazo {
            case .semAlvo: l.append("Mês desejado não informado.")
            case .vencido: l.append("Mês desejado já passou.")
            case .mesAtual: l.append("Mês desejado é o atual.")
            case .futuro(let n):
                l.append("Alvo \(meta.mesAlvo!.curto) | \(n) meses a partir de \(hoje.competencia.deslocar(1).curto)" + (s.esforcoMensal.map { " | necessário \(r($0))/mês" } ?? ""))
            }
            switch s.ritmo {
            case .observado(let v, let n, let de, let a):
                l.append("Ritmo observado \(r(v))/mês (\(n) mês(es) completos, \(de.curto)–\(a.curto)).")
            case .manual(let v): l.append("Ritmo observado insuficiente. Hipótese informada \(r(v))/mês.")
            case .insuficiente: l.append("Ritmo observado insuficiente.")
            }
            if let ch = s.chegada, let m = s.mesesAteChegar { l.append("Chegada no ritmo: \(ch.curto) (\(m) meses).") }
            else if !s.atingida { l.append("Sem data de chegada no ritmo atual.") }
        } else {
            l.append("Meta não definida.")
        }

        // 6 · Gastos ineficientes
        l.append(""); l.append("## \(secoes[5])")
        let achados = DetectorGastos.achados(e, hoje: hoje).filter { e.decisoesGastos[$0.id] != .ignorado }
        if achados.isEmpty {
            l.append("Sem achados com o histórico disponível. Não equivale a zero.")
        } else {
            for a in achados {
                var linha = "\(a.tipo.nome) | \(a.itens.count) gasto(s) | mês \(r(a.valorMes))"
                if let m = a.mediaMensal { linha += " | média \(r(m))/mês (\(a.mesesCobertos)m)" }
                if let an = a.anualizado { linha += " | estimativa \(r(an))/ano (média × 12)" }
                if a.pontual { linha += " | pontual" }
                if e.decisoesGastos[a.id] == .vouCortar { linha += " | marcado para cortar" }
                l.append(linha)
            }
            l.append("Total combinado no mês \(r(DetectorGastos.totalCombinado(achados, noMes: hoje.competencia))) | observado em 12 meses \(r(DetectorGastos.totalCombinado(achados))).")
        }

        // 7 · Gastos futuros
        l.append(""); l.append("## \(secoes[6])")
        let p = e.projecao(hoje: hoje, dias: 60)
        if p.eventos.isEmpty { l.append("Sem compromissos nos próximos 60 dias.") }
        for ev in p.eventos {
            let origem: String
            switch ev.origem {
            case .previsao: origem = "agendado " + mapa.codigo(.agendado, ev.id)
            case .fatura: origem = "fatura de cartão (ver Cartão)"
            case .divida: origem = "parcela de dívida (ver Dívidas)"
            }
            l.append("\(ev.dia.description) | \(origem) | \(Dinheiro.texto(ev.valor, sinal: true))")
        }
        l.append("Saldo projetado em 60 dias \(r(p.saldoFinal)) | menor saldo \(r(p.menorSaldo)) em \(p.diaMenor.description)" +
                 (p.diaNegativo.map { " | negativo a partir de \($0.description)" } ?? "") + ".")
        if p.semValor > 0 { l.append("\(p.semValor) dívida(s) com vencimento sem valor de parcela ficaram fora.") }
        let folha = e.dividasAtivas.filter(\.cobrancaEmFolha)
        if !folha.isEmpty { l.append("Consignado em folha não entra na projeção de caixa (já vem descontado do salário).") }
        return l.joined(separator: "\n") + "\n"
    }
}
