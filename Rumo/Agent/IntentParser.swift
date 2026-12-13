import Foundation

/// Como dividir, do jeito que a pessoa falou.
enum TipoPedido: Equatable {
    case iguais
    /// Porcentagens na ordem das pessoas.
    case percentuais([Int])
    /// Valores em centavos na ordem das pessoas.
    case valores([Int])
}

/// "Dividir X entre estas pessoas, deste jeito." Uma pessoa só = o gasto é dela.
struct PedidoDivisao: Equatable {
    var pessoas: [UUID]
    var tipo: TipoPedido
}

/// O que a frase pede. Nada aqui altera dados: o app mostra a proposta e
/// só aplica depois do "Sim" da pessoa.
enum Interpretacao: Equatable {
    /// Dividir ou atribuir. `candidatos` são as compras que combinam com a frase
    /// (vazio = a frase não disse qual compra).
    case dividir(PedidoDivisao, candidatos: [Lancamento])
    /// "Quanto o João me deve?" (nil = "quanto me devem?"); `cartaoID` quando a
    /// frase cita um cartão ("no cartão do Nubank").
    case consulta(UUID?, cartaoID: String? = nil)
    case desfazer
    case naoEntendi(String)
}

/// Um cartão e as palavras com que a pessoa pode chamá-lo ("nubank", "roxinho").
struct CartaoFalado: Equatable {
    var id: String
    var termos: [String]
}

/// Intérprete local, no próprio iPhone, sem internet. Entende os pedidos comuns:
/// "Divida o mercado entre João e Maria", "A farmácia é da Maria",
/// "Posto: 60% João e 40% eu", "Quanto a Ana me deve?", "Desfaz".
struct IntentParser {
    var familiares: [Familiar]
    /// Compras onde procurar (o mês aberto primeiro).
    var lancamentos: [Lancamento]
    /// Quais compras já têm dono (para preferir as que ainda não têm).
    var comDono: Set<String>
    /// Cartões que podem ser citados na frase.
    var cartoes: [CartaoFalado] = []

    static let palavrasTitular: Set<String> = ["eu", "mim", "comigo"]
    static let palavrasTodos = ["todo mundo", "todos", "familia toda", "a familia"]

    /// Apelidos de tipos de loja → palavras que costumam aparecer na fatura.
    static let sinonimos: [String: [String]] = [
        "mercado": ["mercado", "supermercado", "super", "atacadao", "assai", "carrefour", "extra", "hortifruti", "sacolao", "mercearia"],
        "supermercado": ["mercado", "supermercado", "super", "atacadao", "assai", "carrefour", "extra"],
        "farmacia": ["farmacia", "drogaria", "droga", "raia", "drogasil", "pacheco", "pague menos"],
        "remedio": ["farmacia", "drogaria", "droga", "raia", "drogasil", "pacheco"],
        "posto": ["posto", "combustivel", "shell", "ipiranga", "petrobras", "br mania"],
        "gasolina": ["posto", "combustivel", "shell", "ipiranga", "petrobras"],
        "combustivel": ["posto", "combustivel", "shell", "ipiranga", "petrobras"],
        "padaria": ["padaria", "panificadora", "paes"],
        "restaurante": ["restaurante", "lanchonete", "ifood", "churrascaria", "pizzaria"],
        "comida": ["restaurante", "lanchonete", "ifood", "padaria", "pizzaria"],
        "uber": ["uber"],
        "corrida": ["uber", "99app", "99 pop", "taxi"],
        "roupa": ["renner", "riachuelo", "c&a", "cea", "marisa", "pernambucanas"],
        "internet": ["vivo", "claro", "tim", "oi"],
        "celular": ["vivo", "claro", "tim", "oi"]
    ]

    /// Palavras da frase que não descrevem a compra.
    static let palavrasComando: Set<String> = [
        "divida", "dividir", "divide", "dividi", "racha", "rachar", "rache", "reparte", "repartir", "separa",
        "separar", "coloca", "colocar", "coloque", "bota", "botar", "passa", "passar", "entre", "conta", "compra",
        "gasto", "gastos", "essa", "esse", "esta", "este", "aquela", "aquele", "ficou", "fica", "foi", "metade",
        "meio", "igual", "iguais", "partes", "parte", "cento", "reais", "real", "com", "pro", "pra", "para", "por",
        "dela", "dele", "deles", "nos", "nas", "uma", "dois", "duas", "tres", "todo", "todos", "mundo", "familia",
        "toda", "cada", "quero", "queria", "favor", "faz", "fazer", "ponha", "poe", "sao", "minha", "meu",
        "fatura", "cartao", "valor", "ultima", "ultimo", "hoje", "ontem", "mes"
    ]

    func interpretar(_ frase: String) -> Interpretacao {
        let texto = TextMatch.dobrar(frase)
        let tokens = Self.tokens(texto)
        guard !tokens.isEmpty else { return .naoEntendi("Não ouvi nada. Pode repetir?") }

        // Desfazer
        if tokens.contains(where: { $0.hasPrefix("desfa") }) || texto.contains("volta como estava") {
            return .desfazer
        }

        let pessoas = pessoasCitadas(texto: texto, tokens: tokens)
        let cartao = cartaoCitado(texto: texto, tokens: tokens)

        // Consulta: "quanto o João me deve?", "quanto me devem no Nubank?"
        if tokens.contains("quanto"), tokens.contains(where: { $0.hasPrefix("dev") }) {
            // "quanto a família me deve" é a família toda, não a primeira pessoa da lista.
            let todos = Self.palavrasTodos.contains { texto.contains($0) }
            let parentes = todos ? [] : pessoas.filter { id in familiares.first { $0.id == id }?.ehTitular == false }
            if parentes.isEmpty, !todos, let nome = nomeDesconhecido(em: texto) {
                // Melhor dizer que não achou do que responder o total da família.
                let lista = familiares.filter { !$0.ehTitular }.map(\.nome).joined(separator: ", ")
                return .naoEntendi("Não achei \u{201C}\(nome.capitalized)\u{201D} na família." + (lista.isEmpty ? "" : " Estão cadastrados: \(lista)."))
            }
            return .consulta(parentes.first, cartaoID: cartao?.id)
        }

        guard !pessoas.isEmpty else {
            return .naoEntendi("Não entendi para quem é. Diga o nome, por exemplo: \u{201C}O mercado é do João\u{201D}.")
        }

        let querDividir = tokens.contains { t in
            ["divid", "rach", "repart", "separ"].contains { t.hasPrefix($0) }
        } || texto.contains("metade") || texto.contains("meio a meio")
        var lista = pessoas
        // "Divida o mercado com a Maria" = Maria e ela mesma.
        if querDividir, lista.count == 1, let eu = familiares.first(where: \.ehTitular), lista[0] != eu.id {
            lista.insert(eu.id, at: 0)
        }

        let (percentuais, valores, semNumeros) = numeros(em: texto)
        var tipo = TipoPedido.iguais
        if !percentuais.isEmpty {
            guard let p = completar(percentuais, total: 100, pessoas: lista.count) else {
                return .naoEntendi("As porcentagens precisam somar 100%. Pode falar de novo?")
            }
            tipo = .percentuais(p)
        } else if !valores.isEmpty {
            guard valores.count == lista.count || valores.count == lista.count - 1 else {
                return .naoEntendi("Diga um valor para cada pessoa, por exemplo: \u{201C}50 reais do João e 30 da Maria\u{201D}.")
            }
            tipo = .valores(valores)
        }

        let pedido = PedidoDivisao(pessoas: lista, tipo: lista.count == 1 ? .iguais : tipo)
        var achadas = candidatos(texto: semNumeros, tokens: Self.tokens(semNumeros), ignorar: cartao?.termos ?? [])
        if let cartao { achadas = achadas.filter { $0.cartaoID == cartao.id } }
        return .dividir(pedido, candidatos: achadas)
    }

    // MARK: Pessoas

    /// Pessoas na ordem em que aparecem na frase.
    func pessoasCitadas(texto: String, tokens: [String]) -> [UUID] {
        if Self.palavrasTodos.contains(where: { texto.contains($0) }) {
            return familiares.map(\.id)
        }
        var achadas: [(pos: Int, id: UUID)] = []
        for f in familiares {
            if f.ehTitular {
                if let i = tokens.firstIndex(where: { Self.palavrasTitular.contains($0) }) {
                    achadas.append((i, f.id))
                }
            } else {
                let partes = Self.tokens(TextMatch.dobrar(f.nome))
                guard let primeiro = partes.first else { continue }
                // Mesmo som primeiro (Matheus = Mateus); se não houver, quase igual.
                if let i = tokens.firstIndex(where: { TextMatch.som($0) == TextMatch.som(primeiro) }) {
                    achadas.append((i, f.id))
                } else if let i = tokens.firstIndex(where: { t in
                    TextMatch.parecidos(t, primeiro) && !outroFamiliarSoaComo(t, exceto: f.id)
                }) {
                    achadas.append((i, f.id))
                }
            }
        }
        return achadas.sorted { $0.pos < $1.pos }.map(\.id).uniqued()
    }

    /// Outra pessoa da família tem exatamente esse som (Marina x Mariana): não chuta.
    private func outroFamiliarSoaComo(_ token: String, exceto id: UUID) -> Bool {
        familiares.contains { f in
            f.id != id && !f.ehTitular
                && Self.tokens(TextMatch.dobrar(f.nome)).first.map { TextMatch.som($0) == TextMatch.som(token) } == true
        }
    }

    /// "quanto o Pedro me deve" sem nenhum Pedro na família: devolve "pedro".
    func nomeDesconhecido(em texto: String) -> String? {
        let re = try! NSRegularExpression(pattern: #"quanto\s+(?:que\s+)?(?:o|a|os|as)\s+([a-z]{3,})"#)
        guard let m = re.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto)),
              let r = Range(m.range(at: 1), in: texto) else { return nil }
        let palavra = String(texto[r])
        let comuns: Set<String> = ["familia", "gente", "pessoal", "todos", "todo", "mundo", "meu", "minha", "meus", "minhas",
                                   "filho", "filha", "filhos", "cartao", "fatura", "conta", "total", "mais"]
        if comuns.contains(palavra) || cartoes.contains(where: { $0.termos.contains(palavra) }) { return nil }
        return palavra
    }

    // MARK: Cartões

    /// O cartão citado na frase ("no cartão do Nubank"). Nil se nenhum, ou se ficar ambíguo.
    func cartaoCitado(texto: String, tokens: [String]) -> CartaoFalado? {
        let frase = " " + tokens.joined(separator: " ") + " "
        let citados = cartoes.filter { c in
            c.termos.contains { termo in
                termo.contains(" ") ? frase.contains(" \(termo) ") : tokens.contains(termo)
            }
        }
        return citados.count == 1 ? citados[0] : nil
    }

    /// Palavras pelas quais um cartão pode ser chamado: o apelido, o nome do banco e
    /// apelidos comuns (o Nubank é "o roxinho"; o reconhecedor às vezes ouve "new bank").
    static func termosCartao(apelido: String, nomeBanco: String) -> [String] {
        let genericas: Set<String> = ["cartao", "credito", "banco", "visa", "master", "mastercard", "elo", "black",
                                      "platinum", "gold", "internacional", "nacional", "final", "conta", "digital",
                                      "infinite", "signature", "the"]
        var termos = (TextMatch.palavras(apelido) + TextMatch.palavras(nomeBanco)).filter { !genericas.contains($0) }
        let tudo = TextMatch.dobrar(apelido + " " + nomeBanco)
        if tudo.contains("nubank") || tudo.contains("nu bank") {
            termos += ["nubank", "nu bank", "new bank", "nubanc", "roxinho"]
        }
        if tudo.contains("inter") { termos += ["inter", "laranjinha"] }
        if tudo.contains("itau") { termos += ["itau"] }
        return termos.uniqued()
    }

    // MARK: Números

    /// Separa porcentagens ("60%", "60 por cento") e valores ("R$ 50", "50 reais", "50,90").
    /// Devolve também o texto sem eles, para procurar a loja.
    func numeros(em texto: String) -> (percentuais: [Int], valores: [Int], resto: String) {
        var resto = texto
        var percentuais: [Int] = []
        let rePerc = try! NSRegularExpression(pattern: #"(\d{1,3})\s*(%|por\s*cento)"#)
        for m in rePerc.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)) {
            if let r = Range(m.range(at: 1), in: texto), let v = Int(texto[r]) { percentuais.append(v) }
        }
        resto = rePerc.stringByReplacingMatches(in: resto, range: NSRange(resto.startIndex..., in: resto), withTemplate: " ")

        var valores: [Int] = []
        let reValor = try! NSRegularExpression(pattern: #"(?:r\$\s*)?(\d{1,6})(?:[.,](\d{1,2}))?(?:\s*(?:reais|real|conto|pila))?"#)
        let comValor = reValor.matches(in: resto, range: NSRange(resto.startIndex..., in: resto))
        for m in comValor {
            guard let rInt = Range(m.range(at: 1), in: resto), let inteiro = Int(resto[rInt]) else { continue }
            var centavos = inteiro * 100
            if let rDec = Range(m.range(at: 2), in: resto) {
                let dec = String(resto[rDec])
                centavos += (Int(dec) ?? 0) * (dec.count == 1 ? 10 : 1)
            }
            valores.append(centavos)
        }
        resto = reValor.stringByReplacingMatches(in: resto, range: NSRange(resto.startIndex..., in: resto), withTemplate: " ")
        return (percentuais, valores, resto)
    }

    /// Completa a última parte quando a pessoa falou uma a menos
    /// ("70% João e o resto eu"). Nil se não fechar.
    func completar(_ partes: [Int], total: Int, pessoas: Int) -> [Int]? {
        let soma = partes.reduce(0, +)
        if partes.count == pessoas { return soma == total ? partes : nil }
        if partes.count == pessoas - 1, soma < total { return partes + [total - soma] }
        return nil
    }

    // MARK: Compras

    /// Compras cuja descrição combina com as palavras da frase. As sem dono vêm primeiro;
    /// se nenhuma combinar, devolve vazio (o app pergunta qual compra).
    func candidatos(texto: String, tokens: [String], ignorar: [String] = []) -> [Lancamento] {
        let nomes = Set(familiares.flatMap { Self.tokens(TextMatch.dobrar($0.nome)) }.map(TextMatch.som))
        let fora = Set(ignorar.flatMap { Self.tokens($0) })
        let busca = tokens.filter { $0.count >= 3 && !Self.palavrasComando.contains($0)
            && !Self.palavrasTitular.contains($0) && !nomes.contains(TextMatch.som($0)) && !fora.contains($0) }
        guard !busca.isEmpty else { return [] }

        var termos: [String] = []
        for palavra in busca {
            termos.append(palavra)
            termos.append(contentsOf: Self.sinonimos[palavra] ?? [])
        }
        let achados = lancamentos.filter { l in
            let desc = TextMatch.dobrar(l.descricao)
            let palavrasDesc = Self.tokens(desc)
            return termos.contains { termo in
                termo.contains(" ") ? desc.contains(termo) : palavrasDesc.contains { $0.hasPrefix(termo) }
            }
        }
        let semDono = achados.filter { !comDono.contains($0.id) }
        return (semDono.isEmpty ? achados : semDono).sorted { $0.data > $1.data }
    }

    static func tokens(_ texto: String) -> [String] {
        texto.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}

/// Monta as partes de uma divisão a partir do pedido. Nil se os números não fecharem.
enum MontadorDivisao {
    static func partes(_ pedido: PedidoDivisao, total: Int) -> (ModoDivisao, [Parte])? {
        let pessoas = pedido.pessoas.uniqued()
        guard !pessoas.isEmpty else { return nil }
        if pessoas.count == 1 { return (.unico, SplitCalculator.unico(total: total, para: pessoas[0])) }
        switch pedido.tipo {
        case .iguais:
            return (.iguais, SplitCalculator.iguais(total: total, pessoas: pessoas))
        case .percentuais(let p):
            guard p.count == pessoas.count,
                  let partes = SplitCalculator.porPercentual(total: total, percentuais: Array(zip(pessoas, p))) else { return nil }
            return (.porcentagem, partes)
        case .valores(var v):
            if v.count == pessoas.count - 1 {
                let resto = total - v.reduce(0, +)
                guard resto >= 0 else { return nil }
                v.append(resto)
            }
            guard v.count == pessoas.count,
                  let partes = SplitCalculator.porValores(total: total, valores: Array(zip(pessoas, v))) else { return nil }
            return (.valores, partes)
        }
    }
}
