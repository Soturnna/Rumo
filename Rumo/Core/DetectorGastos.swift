import Foundation

/// Etapa 15 · Gastos a revisar: achados com evidência. Nada é presumido cortável;
/// cada achado mostra de onde veio, e você decide (vou cortar, ignorar, mudar categoria).
struct ItemGasto: Hashable, Identifiable {
    enum Origem: Hashable { case lancamento(UUID), compra(UUID) }
    var id: String
    var origem: Origem
    var dia: DiaCivil
    var descricao: String
    /// Valor líquido de estornos ligados à compra.
    var valor: Int
    var categoria: String?
    var parcelado: Bool
}

struct AchadoGasto: Hashable, Identifiable {
    enum Tipo: String, CaseIterable, Hashable {
        case assinatura, delivery, tarifas, pequenas
        var nome: String {
            switch self {
            case .assinatura: return "Assinaturas"
            case .delivery: return "Delivery"
            case .tarifas: return "Tarifas e juros"
            case .pequenas: return "Compras pequenas"
            }
        }
    }
    var id: String
    var tipo: Tipo
    var titulo: String
    var evidencia: String
    var itens: [ItemGasto]
    /// No mês atual.
    var valorMes: Int
    /// Média por mês nos meses completos cobertos (nil = sem mês completo).
    var mediaMensal: Int?
    var mesesCobertos: Int
    /// Média × 12, só para o que é recorrente (rótulo: estimativa).
    var anualizado: Int?
    /// Soma de tudo o que foi visto na janela (12 meses).
    var totalObservado: Int
    /// Aconteceu uma vez: não vira promessa de economia todo mês.
    var pontual: Bool
}

enum DetectorGastos {
    static let palavrasDelivery = ["ifood", "rappi", "delivery", "ubereats", "uber eats", "aiqfome", "ze delivery", "james delivery"]
    static let palavrasTarifas = ["tarifa", "juros", "iof", "multa", "anuidade", "encargo", "mora", "cesta de servicos"]

    /// Consumo confirmado dos últimos 12 meses (lançamentos de gasto e compras no cartão, líquidos de estornos).
    static func itens(_ e: EstadoPessoal, hoje: DiaCivil) -> [ItemGasto] {
        let inicio = hoje.competencia.deslocar(-12).dia(1)
        var r: [ItemGasto] = []
        for l in e.lancamentos where l.direcao == .saida && !l.ehInterno && l.dia >= inicio && l.dia <= hoje {
            r.append(ItemGasto(id: "l-\(l.id)", origem: .lancamento(l.id), dia: l.dia,
                               descricao: l.descricao.isEmpty ? (e.categoria(l.categoriaID)?.nome ?? "Gasto") : l.descricao,
                               valor: l.valor, categoria: e.categoria(l.categoriaID)?.nome, parcelado: false))
        }
        var estornos: [UUID: Int] = [:]
        for c in e.compras where c.tipo == .estorno { if let o = c.compraOrigemID { estornos[o, default: 0] += c.valorTotal } }
        for c in e.compras where c.tipo == .compra && c.dia >= inicio && c.dia <= hoje {
            let liquido = c.valorTotal - (estornos[c.id] ?? 0)
            guard liquido > 0 else { continue }
            let parcelado = c.parcelas > 1 || c.parcelaInformada != nil
                || c.descricao.range(of: #"\b\d{1,2}\s*/\s*\d{1,2}\b"#, options: .regularExpression) != nil
            r.append(ItemGasto(id: "c-\(c.id)", origem: .compra(c.id), dia: c.dia, descricao: c.descricao, valor: liquido,
                               categoria: e.categoria(c.categoriaID)?.nome, parcelado: parcelado))
        }
        return r.sorted { ($0.dia, $0.id) < ($1.dia, $1.id) }
    }

    /// "NETFLIX.COM 12/12" e "Netflix.com" viram o mesmo favorecido.
    static func favorecido(_ descricao: String) -> String {
        TextMatch.palavras(descricao).prefix(2).joined(separator: " ")
    }

    static func achados(_ e: EstadoPessoal, hoje: DiaCivil = .hoje()) -> [AchadoGasto] {
        let lim = e.limitesGastos ?? LimitesGastos()
        let todos = itens(e, hoje: hoje)
        guard !todos.isEmpty else { return [] }
        let atual = hoje.competencia
        // Meses completos cobertos: do primeiro mês com consumo registrado até o mês passado (no máximo 12).
        let primeiro = todos.map(\.dia.competencia).min()!
        let ultimoCompleto = atual.deslocar(-1)
        let mesesCobertos = primeiro <= ultimoCompleto ? min(EstadoPessoal.mesesEntre(primeiro, ultimoCompleto) + 1, 12) : 0
        let inicioCompletos = ultimoCompleto.deslocar(-(max(mesesCobertos, 1) - 1))

        func montar(_ tipo: AchadoGasto.Tipo, _ chave: String, _ titulo: String, _ evidencia: String,
                    _ itens: [ItemGasto], recorrente: Bool) -> AchadoGasto {
            let mes = itens.filter { $0.dia.competencia == atual }.reduce(0) { $0 + $1.valor }
            var media: Int?
            if mesesCobertos > 0 {
                let soma = itens.filter { $0.dia.competencia >= inicioCompletos && $0.dia.competencia <= ultimoCompleto }
                    .reduce(0) { $0 + $1.valor }
                media = soma / mesesCobertos
            }
            let pontual = itens.count == 1
            return AchadoGasto(id: "\(tipo.rawValue)|\(chave)", tipo: tipo, titulo: titulo, evidencia: evidencia, itens: itens,
                               valorMes: mes, mediaMensal: media, mesesCobertos: mesesCobertos,
                               anualizado: recorrente && !pontual ? media.map { $0 * 12 } : nil,
                               totalObservado: itens.reduce(0) { $0 + $1.valor }, pontual: pontual)
        }

        var r: [AchadoGasto] = []

        // Assinaturas: mesmo favorecido, ao menos N cobranças em meses seguidos, variação até X%, sem parcelamento.
        let porFavorecido = Dictionary(grouping: todos.filter { !$0.parcelado }, by: { favorecido($0.descricao) })
        for (fav, itens) in porFavorecido where !fav.isEmpty {
            let porMes = Dictionary(grouping: itens, by: \.dia.competencia)
            guard porMes.values.allSatisfy({ $0.count == 1 }) else { continue }   // uma cobrança por mês
            let meses = porMes.keys.sorted()
            var melhor: [Competencia] = [], corrida: [Competencia] = []
            for m in meses {
                if let u = corrida.last, EstadoPessoal.mesesEntre(u, m) == 1 { corrida.append(m) } else { corrida = [m] }
                if corrida.count > melhor.count { melhor = corrida }
            }
            guard melhor.count >= lim.minimoAssinatura else { continue }
            let cobrancas = melhor.compactMap { porMes[$0]?.first }
            let valores = cobrancas.map(\.valor).sorted()
            let mediana = valores[valores.count / 2]
            guard valores.allSatisfy({ abs($0 - mediana) * 100 <= mediana * lim.variacaoAssinatura }) else { continue }
            let mediaCobranca = valores.reduce(0, +) / valores.count
            var a = montar(.assinatura, fav, cobrancas.last!.descricao,
                           "\(cobrancas.count) cobranças mensais seguidas de \(Dinheiro.texto(mediaCobranca)) em média", cobrancas,
                           recorrente: true)
            a.mediaMensal = mediaCobranca
            a.anualizado = mediaCobranca * 12
            r.append(a)
        }

        // Delivery e tarifas: pela categoria ou por palavras (regras locais revisáveis).
        func contem(_ item: ItemGasto, _ palavras: [String]) -> Bool {
            let t = TextMatch.dobrar(item.descricao)
            return palavras.contains { t.contains($0) }
        }
        let delivery = todos.filter { $0.categoria == "Delivery" || contem($0, palavrasDelivery) }
        if !delivery.isEmpty {
            r.append(montar(.delivery, "delivery", "Delivery", "\(delivery.count) pedidos em 12 meses (categoria Delivery ou nome do app)",
                            delivery, recorrente: true))
        }
        let tarifas = todos.filter { $0.categoria == "Tarifas e juros" || contem($0, palavrasTarifas) }
        if !tarifas.isEmpty {
            r.append(montar(.tarifas, "tarifas", "Tarifas, juros, IOF e multas",
                            tarifas.count == 1 ? "Uma cobrança só, pontual" : "\(tarifas.count) cobranças em 12 meses",
                            tarifas, recorrente: tarifas.count > 1))
        }

        // Compras pequenas: até R$ X, ao menos N do mesmo grupo no mesmo mês.
        let pequenas = todos.filter { $0.valor <= lim.valorPequeno }
        let porGrupoMes = Dictionary(grouping: pequenas, by: { "\(favorecido($0.descricao))#\($0.dia.competencia)" })
        var porGrupo: [String: [ItemGasto]] = [:]
        for (k, itens) in porGrupoMes where itens.count >= lim.minimoPequenas {
            let g = String(k.split(separator: "#").first ?? "")
            porGrupo[g, default: []] += itens
        }
        for (g, itens) in porGrupo {
            let ordenados = itens.sorted { $0.dia < $1.dia }
            r.append(montar(.pequenas, g, "Compras pequenas · \(ordenados.last!.descricao)",
                            "\(lim.minimoPequenas)+ compras de até \(Dinheiro.texto(lim.valorPequeno)) no mesmo mês", ordenados,
                            recorrente: true))
        }
        return r.sorted { ($0.tipo.rawValue, -$0.totalObservado, $0.id) < ($1.tipo.rawValue, -$1.totalObservado, $1.id) }
    }

    /// Total sem contar duas vezes o mesmo gasto que aparece em mais de um achado.
    static func totalCombinado(_ achados: [AchadoGasto], noMes c: Competencia? = nil) -> Int {
        var vistos = Set<String>(), soma = 0
        for a in achados {
            for i in a.itens where (c == nil || i.dia.competencia == c) && !vistos.contains(i.id) {
                vistos.insert(i.id)
                soma += i.valor
            }
        }
        return soma
    }
}
