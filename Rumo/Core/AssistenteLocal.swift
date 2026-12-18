import Foundation

/// Etapa 17 · Assistente local por texto. Sem rede. Ele só lê e PROPÕE;
/// quem grava é o toque em Confirmar (ExecutorPropostas no RumoStore).
struct PropostaAssistente: Identifiable, Hashable {
    enum Tipo: Hashable {
        case lancamento(Direcao)
        case previsao(Direcao)
        case recategorizar
    }
    var id = UUID()
    var tipo: Tipo
    var valor: Int?
    var dia: DiaCivil?
    /// Quando a data é ambígua: escolha uma (nada é assumido).
    var opcoesDia: [DiaCivil] = []
    var descricao: String = ""
    var contaID: UUID?
    var categoriaID: UUID?
    var categoriaSugerida = false
    var forma: FormaPagamento?
    /// Recategorização: lançamentos que vão mudar (mostrados antes).
    var alvos: [UUID] = []
    /// Versão do estado quando a proposta foi feita: se o app mudou, ela fica velha.
    var versaoEstado: Int

    var titulo: String {
        switch tipo {
        case .lancamento(.saida): return "Proposta: gasto"
        case .lancamento(.entrada): return "Proposta: entrada"
        case .previsao(.saida): return "Proposta: gasto planejado"
        case .previsao(.entrada): return "Proposta: entrada prevista"
        case .recategorizar: return "Proposta: mudar categoria"
        }
    }

    /// O que ainda falta escolher antes de poder confirmar.
    func pendencias(_ e: EstadoPessoal) -> [String] {
        var p: [String] = []
        switch tipo {
        case .lancamento:
            if (valor ?? 0) <= 0 { p.append("valor") }
            if dia == nil { p.append("data") }
            if contaID == nil || e.conta(contaID!) == nil { p.append("conta") }
            if forma == nil { p.append("forma de pagamento") }
            if categoriaID == nil { p.append("categoria") }
        case .previsao:
            if (valor ?? 0) <= 0 { p.append("valor") }
            if dia == nil { p.append("data") }
        case .recategorizar:
            if alvos.isEmpty { p.append("quais lançamentos") }
            if categoriaID == nil { p.append("categoria") }
        }
        return p
    }
}

enum RespostaAssistente: Hashable {
    case texto(String)
    case proposta(PropostaAssistente)
}

enum InterpretadorLocal {
    static let nomesMeses = ["janeiro", "fevereiro", "marco", "abril", "maio", "junho", "julho", "agosto",
                             "setembro", "outubro", "novembro", "dezembro"]

    static let palavrasCategoria: [(String, [String])] = [
        ("Mercado", ["mercado", "supermercado", "feira", "hortifruti", "atacadao"]),
        ("Delivery", ["ifood", "delivery", "rappi", "aiqfome"]),
        ("Transporte", ["uber", "99", "onibus", "metro", "gasolina", "combustivel", "estacionamento", "transporte", "passagem"]),
        ("Alimentação", ["restaurante", "lanche", "almoco", "jantar", "padaria", "cafe", "pizza"]),
        ("Saúde", ["farmacia", "remedio", "medico", "consulta", "dentista", "exame"]),
        ("Casa", ["aluguel", "condominio", "reforma", "moveis"]),
        ("Contas da casa", ["luz", "energia", "agua", "internet", "gas", "telefone", "celular"]),
        ("Assinaturas", ["netflix", "spotify", "assinatura", "streaming", "prime", "youtube"]),
        ("Lazer", ["cinema", "show", "bar", "viagem", "jogo"]),
        ("Educação", ["curso", "livro", "faculdade", "escola"]),
        ("Salário", ["salario", "pagamento do trabalho"]),
        ("Renda extra", ["freela", "bico", "extra"]),
    ]

    static func responder(_ textoOriginal: String, estado e: EstadoPessoal, hoje: DiaCivil, versao: Int) -> RespostaAssistente {
        let t = TextMatch.dobrar(textoOriginal).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .texto(ajuda) }
        if ["confirmo", "confirmar", "sim", "ok", "pode", "pode gravar", "confirma"].contains(t) {
            return .texto("Para gravar, toque em Confirmar no cartão da proposta. Mensagem não grava nada.")
        }
        if let c = consulta(t, e, hoje) { return .texto(c) }
        if t.contains("categoriz") || t.contains("categoria") { return recategorizar(t, e, versao) }
        return lancamentoOuPrevisao(textoOriginal, t, e, hoje, versao)
    }

    static let ajuda = """
    Posso responder: "quanto gastei este mês?", "quanto devo?", "quando me mudo?", "qual meu saldo?".
    E propor: "gastei 35 no mercado", "recebi 1.500 de salário", "dia 26 vou gastar R$ 200 em presente", "categorize os dois últimos gastos como transporte".
    Nada é gravado sem você tocar em Confirmar.
    """

    // MARK: Consultas (só leitura)

    static func consulta(_ t: String, _ e: EstadoPessoal, _ hoje: DiaCivil) -> String? {
        if t.contains("quanto gastei") || t.contains("quanto eu gastei") || t.contains("gastos do mes") {
            var c = hoje.competencia
            if t.contains("mes passado") { c = c.deslocar(-1) }
            for (i, nome) in nomesMeses.enumerated() where t.contains(nome) {
                c = Competencia(ano: i + 1 > hoje.mes ? hoje.ano - 1 : hoje.ano, mes: i + 1)
            }
            let r = e.resumo(c, hoje: hoje)
            var txt = "Em \(c.nome) você gastou \(Dinheiro.texto(r.consumo)) (à vista \(Dinheiro.texto(r.consumoAvista)), cartão \(Dinheiro.texto(r.consumoCartao))"
            if r.juros > 0 { txt += ", juros \(Dinheiro.texto(r.juros))" }
            txt += ")."
            if let o = r.orcamento { txt += " Orçamento: \(Dinheiro.texto(o))." }
            return txt
        }
        if t.contains("quanto devo") || t.contains("minhas dividas") || t.contains("quanto eu devo") {
            let m = e.compromissoMensal
            var txt = "Você deve \(Dinheiro.texto(e.totalDevido)) em \(e.dividasAtivas.count) dívida(s)."
            if m.folha + m.caixa > 0 { txt += " Sai por mês \(Dinheiro.texto(m.folha + m.caixa))" + (m.folha > 0 ? " (\(Dinheiro.texto(m.folha)) na folha)." : ".") }
            if e.dividasSemParcela > 0 { txt += " Falta o valor da parcela em \(e.dividasSemParcela)." }
            return txt
        }
        if t.contains("quando me mudo") || t.contains("me mudar") || t.contains("mudanca") {
            guard let s = e.situacaoMeta(hoje: hoje) else { return "Você ainda não criou a meta da mudança (aba Meta)." }
            if s.atingida { return "A meta da mudança já está completa: \(Dinheiro.texto(s.total)) reservados." }
            var txt = "Faltam \(Dinheiro.texto(s.restante)) de \(Dinheiro.texto(s.total))."
            if let c = s.chegada, let m = s.mesesAteChegar, let r = s.ritmo.valor {
                txt += " No ritmo de \(Dinheiro.texto(r))/mês, você chega em \(c.nome) (\(m) meses)."
            } else {
                txt += " Ainda não dá para estimar a data: falta ritmo de aportes."
            }
            if let m = s.esforcoMensal { txt += " Para o mês desejado, guarde \(Dinheiro.texto(m)) por mês." }
            return txt
        }
        if t.contains("saldo") && !t.contains("dia") {
            return "Saldo nas contas: \(Dinheiro.texto(e.saldoTotal))."
        }
        return nil
    }

    // MARK: Recategorizar

    static func recategorizar(_ t: String, _ e: EstadoPessoal, _ versao: Int) -> RespostaAssistente {
        let numeros = ["um": 1, "uma": 1, "dois": 2, "duas": 2, "tres": 3, "quatro": 4, "cinco": 5]
        var n = 1
        for (palavra, v) in numeros where t.range(of: "\\b\(palavra)\\b", options: .regularExpression) != nil { n = v }
        if let r = t.range(of: #"\b(\d{1,2})\s+ultim"#, options: .regularExpression),
           let v = Int(t[r].prefix { $0.isNumber }) { n = v }
        let gastos = e.lancamentos.enumerated()
            .filter { $0.element.direcao == .saida && !$0.element.ehInterno }
            .sorted { ($0.element.dia, $0.offset) > ($1.element.dia, $1.offset) }
            .prefix(n).map(\.element.id)
        // Categoria depois de "como" ou "para".
        var categoria: Categoria?
        let ativas = e.categorias.filter { !$0.arquivada && $0.tipo == .gasto }
        for c in ativas where t.contains(TextMatch.dobrar(c.nome)) { categoria = c }
        var p = PropostaAssistente(tipo: .recategorizar, versaoEstado: versao)
        p.alvos = Array(gastos)
        p.categoriaID = categoria?.id
        return .proposta(p)
    }

    // MARK: Lançamento e previsão

    static func lancamentoOuPrevisao(_ original: String, _ t: String, _ e: EstadoPessoal, _ hoje: DiaCivil, _ versao: Int) -> RespostaAssistente {
        let entrada = ["recebi", "receber", "recebo", "ganhei", "entrou", "vai entrar", "salario"].contains { t.contains($0) }
        let futuro = ["vou ", "vai ", "irei", "preciso pagar", "tenho que pagar", "agendar", "agenda ", "vence", "vencer"].contains { t.contains($0) }
            || t.contains("amanha")
        let gastoVerbo = ["gastei", "paguei", "comprei", "gastar", "pagar", "comprar", "gasto", "conta de"].contains { t.contains($0) }
        guard entrada || gastoVerbo || futuro else { return .texto("Não entendi. " + ajuda) }
        let direcao: Direcao = entrada ? .entrada : .saida

        // Datas primeiro (para "dia 26" não virar valor).
        var resto = t
        var dia: DiaCivil?
        var opcoes: [DiaCivil] = []
        if resto.contains("anteontem") { dia = hoje.somandoDias(-2); resto = resto.replacingOccurrences(of: "anteontem", with: " ") }
        else if resto.contains("ontem") { dia = hoje.somandoDias(-1); resto = resto.replacingOccurrences(of: "ontem", with: " ") }
        else if resto.contains("amanha") { dia = hoje.somandoDias(1); resto = resto.replacingOccurrences(of: "amanha", with: " ") }
        else if resto.contains("hoje") { dia = hoje; resto = resto.replacingOccurrences(of: "hoje", with: " ") }
        if dia == nil, let r = resto.range(of: #"\b(\d{1,2})/(\d{1,2})(/(\d{2,4}))?\b"#, options: .regularExpression) {
            let partes = resto[r].split(separator: "/").compactMap { Int($0) }
            var ano = hoje.ano
            if partes.count == 3 { ano = partes[2] < 100 ? 2000 + partes[2] : partes[2] }
            if partes[1] >= 1 && partes[1] <= 12 {
                dia = Competencia(ano: ano, mes: partes[1]).dia(partes[0])
            }
            resto.replaceSubrange(r, with: " ")
        }
        if dia == nil, let r = resto.range(of: #"\bdia\s+(\d{1,2})(\s+de\s+([a-z]+))?"#, options: .regularExpression) {
            let trecho = String(resto[r])
            let n = Int(trecho.split(separator: " ")[1]) ?? 0
            if (1...31).contains(n) {
                if let i = nomesMeses.firstIndex(where: { trecho.contains($0) }) {
                    var c = Competencia(ano: hoje.ano, mes: i + 1)
                    if futuro && c < hoje.competencia { c = Competencia(ano: hoje.ano + 1, mes: i + 1) }
                    dia = c.dia(n)
                } else {
                    let esteMes = hoje.competencia.dia(n)
                    if futuro {
                        if esteMes >= hoje { dia = esteMes } else { opcoes = [hoje.competencia.deslocar(1).dia(n)] }
                    } else {
                        if esteMes <= hoje { dia = esteMes } else { opcoes = [hoje.competencia.deslocar(-1).dia(n)] }
                    }
                }
            }
            resto.replaceSubrange(r, with: " ")
        }
        if dia == nil && opcoes.isEmpty && !futuro { dia = hoje }

        // Valor: "R$ 200", "200 reais", "1.234,56", ou o número que sobrou.
        var valor: Int?
        let padroes = [#"r\$\s*(\d[\d\.]*(,\d{1,2})?)"#, #"(\d[\d\.]*(,\d{1,2})?)\s*(reais|real|conto)"#, #"\b(\d[\d\.]*(,\d{1,2})?)\b"#]
        for padrao in padroes where valor == nil {
            if let r = resto.range(of: padrao, options: .regularExpression) {
                let trecho = String(resto[r]).replacingOccurrences(of: "r$", with: "")
                    .replacingOccurrences(of: "reais", with: "").replacingOccurrences(of: "real", with: "")
                    .replacingOccurrences(of: "conto", with: "").trimmingCharacters(in: .whitespaces)
                valor = Dinheiro.ler(trecho)
                if valor != nil { resto.replaceSubrange(r, with: " ") }
            }
        }

        // Descrição: o que vem depois de "em/no/na/com/de/pra/para", no texto original (com acentos).
        var descricao = ""
        let originalSemValor = original
        if let r = originalSemValor.range(of: #"(?i)\b(em|no|na|com|de|do|da|pra|para)\s+([^\d].*)$"#, options: .regularExpression) {
            var d = String(originalSemValor[r])
            d = d.replacingOccurrences(of: #"(?i)^(em|no|na|com|de|do|da|pra|para)\s+"#, with: "", options: .regularExpression)
            d = d.replacingOccurrences(of: #"(?i)\b(hoje|ontem|anteontem|amanhã|amanha)\b"#, with: "", options: .regularExpression)
            d = d.replacingOccurrences(of: #"(?i)\bdia\s+\d{1,2}.*$"#, with: "", options: .regularExpression)
            d = d.replacingOccurrences(of: #"(?i)\b(no|com|pelo|via)\s+(pix|débito|debito|dinheiro|boleto|cartão|cartao)\b"#, with: "", options: .regularExpression)
            descricao = d.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        }
        if descricao.count > 80 { descricao = String(descricao.prefix(80)) }

        var p = PropostaAssistente(tipo: futuro ? .previsao(direcao) : .lancamento(direcao), versaoEstado: versao)
        p.valor = valor
        p.dia = dia
        p.opcoesDia = opcoes
        p.descricao = descricao.prefix(1).uppercased() + descricao.dropFirst()
        // Conta: só preenche sozinho quando há uma conta, ou o nome dela aparece no texto.
        let contas = e.contas.filter { !$0.arquivada }
        if contas.count == 1 { p.contaID = contas[0].id }
        else if let c = contas.first(where: { t.contains(TextMatch.dobrar($0.nome)) }) { p.contaID = c.id }
        // Forma: só se foi dita.
        if t.contains("pix") { p.forma = .pix }
        else if t.contains("debito") { p.forma = .debito }
        else if t.contains("dinheiro") || t.contains("especie") { p.forma = .dinheiro }
        else if t.contains("boleto") { p.forma = .boleto }
        else if t.contains("transferencia") || t.contains("ted") { p.forma = .transferencia }
        // Categoria: sugestão por palavra-chave (marcada como sugestão, editável).
        let tipoCat: Categoria.Tipo = direcao == .entrada ? .entrada : .gasto
        let alvo = TextMatch.dobrar(descricao + " " + t)
        for (nome, palavras) in palavrasCategoria where palavras.contains(where: { alvo.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }) {
            if let c = e.categorias.first(where: { $0.nome == nome && $0.tipo == tipoCat && !$0.arquivada }) {
                p.categoriaID = c.id
                p.categoriaSugerida = true
                break
            }
        }
        return .proposta(p)
    }
}

/// Resultado de tocar em Confirmar.
enum ResultadoExecucao: Equatable {
    case feito(String)
    case jaFeito
    case desatualizada
    case incompleta([String])
    case falhou(String)
}
