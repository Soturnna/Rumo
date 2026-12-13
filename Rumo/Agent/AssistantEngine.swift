import Foundation

struct MensagemChat: Identifiable, Equatable {
    var id = UUID()
    var daAssistente: Bool
    var texto: String
}

/// Uma divisão pronta, esperando o "Sim" da pessoa.
struct Proposta: Identifiable, Equatable {
    var id = UUID()
    var lancamentoID: String
    var modo: ModoDivisao
    var partes: [Parte]
    var texto: String
}

/// A frase serviu para várias compras: a pessoa escolhe qual.
struct Escolha: Equatable {
    var pedido: PedidoDivisao
    var candidatos: [Lancamento]
}

/// A conversa com a assistente. Regra de ouro: nada muda sem o "Sim" na tela,
/// e tudo o que muda pode ser desfeito (o aviso com Desfazer aparece embaixo).
@MainActor
final class AssistantEngine: ObservableObject {
    @Published private(set) var mensagens: [MensagemChat] = []
    @Published private(set) var proposta: Proposta?
    @Published private(set) var escolha: Escolha?
    @Published private(set) var pensando = false
    /// Durante a conversa ao vivo quem fala é o Gemini: a voz do iPhone fica quieta.
    @Published private(set) var aoVivo = false

    private weak var store: FamilyStore?
    private let falador = Falador()

    func conectar(_ store: FamilyStore) {
        self.store = store
        if mensagens.isEmpty {
            mensagens.append(MensagemChat(daAssistente: true, texto:
                "Olá! Me diga o que fazer com uma compra, do seu jeito. Por exemplo: \u{201C}Divida o mercado entre João e Maria\u{201D}."))
        }
    }

    // MARK: Entrada

    func enviar(_ frase: String) async {
        let texto = frase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, !texto.isEmpty, !pensando else { return }
        falador.calar()
        adicionar(MensagemChat(daAssistente: false, texto: String(texto.prefix(300))))
        proposta = nil
        escolha = nil

        let comDono = Set(store.familia.divisoes.keys)
        let cartoes = cartoesFalados(store)
        var resultado = IntentParser(familiares: store.familiares, lancamentos: store.lancamentos(), comDono: comDono,
                                     cartoes: cartoes)
            .interpretar(texto)
        // A compra não está na fatura aberta? Procura nas outras.
        if case .dividir(let pedido, let c) = resultado, c.isEmpty {
            let todas = store.financas.lancamentos.sorted { $0.data > $1.data }
            let p = IntentParser(familiares: store.familiares, lancamentos: todas, comDono: comDono, cartoes: cartoes)
            let dobrado = TextMatch.dobrar(texto)
            let citado = p.cartaoCitado(texto: dobrado, tokens: IntentParser.tokens(dobrado))
            let outras = p.candidatos(texto: dobrado, tokens: IntentParser.tokens(dobrado), ignorar: citado?.termos ?? [])
                .filter { citado == nil || $0.cartaoID == citado?.id }
            if !outras.isEmpty { resultado = .dividir(pedido, candidatos: outras) }
        }

        if case .naoEntendi = resultado, GeminiClient.hasKey {
            pensando = true
            defer { pensando = false }
            let gemini = GeminiInterpreter(familiares: store.familiares,
                                           lancamentos: store.lancamentos(),
                                           esconderNomes: UserDefaults.standard.bool(forKey: SettingsKey.anonymizeNames))
            if let r = try? await gemini.interpretar(texto) { resultado = r }
        }
        tratar(resultado)
    }

    private func tratar(_ r: Interpretacao) {
        guard let store else { return }
        switch r {
        case .naoEntendi(let msg):
            responder(msg)

        case .desfazer:
            if let ultima = store.familia.historico.last {
                store.desfazerUltima()
                responder("Pronto, desfiz: \(ultima.descricao)")
            } else {
                responder("Não há nada para desfazer.")
            }

        case .consulta(let id, let cartaoID):
            responder(textoConsulta(id, cartaoID: cartaoID))

        case .dividir(let pedido, let candidatos):
            if candidatos.count == 1 {
                propor(candidatos[0], pedido)
            } else if candidatos.count > 1 {
                escolha = Escolha(pedido: pedido, candidatos: Array(candidatos.prefix(4)))
                responder("Achei \(min(candidatos.count, 4)) compras parecidas. Qual delas?")
            } else {
                let semDono = store.semDono()
                if semDono.count == 1 {
                    propor(semDono[0], pedido)
                } else if !semDono.isEmpty {
                    escolha = Escolha(pedido: pedido, candidatos: Array(semDono.prefix(4)))
                    responder("Qual compra? Estas ainda estão sem dono:")
                } else {
                    responder("Não achei essa compra. Diga o nome da loja como aparece na fatura.")
                }
            }
        }
    }

    /// Quanto a família (ou uma pessoa) deve na fatura escolhida.
    func textoConsulta(_ id: UUID?, cartaoID: String? = nil) -> String {
        guard let store else { return "" }
        var onde = "Na fatura de \(BillCycle.nome(store.mesSelecionado))"
        if let cartaoID, let c = store.cartao(cartaoID) { onde += " do \(store.config(c).apelido)" }
        // Só o cartão citado; sem cartão, todos.
        let valor: (ResumoPessoa) -> Int = { r in cartaoID.map { r.porCartao[$0] ?? 0 } ?? r.totalCentavos }
        let resumo = store.resumo()
        if let id, let r = resumo.first(where: { $0.familiar.id == id }) {
            if r.pago { return "\(onde), \(r.familiar.nome) já pagou: \(Fmt.reais(valor(r)))." }
            return valor(r) == 0
                ? "\(onde), \(r.familiar.nome) não deve nada para você."
                : "\(onde), \(r.familiar.nome) deve \(Fmt.reais(valor(r))) para você."
        }
        let devendo = resumo.filter { !$0.pago && valor($0) != 0 }
        let total = devendo.reduce(0) { $0 + valor($1) }
        let partes = devendo.map { "\($0.familiar.nome): \(Fmt.reais(valor($0)))" }
        return partes.isEmpty
            ? "\(onde), ninguém deve nada para você."
            : "\(onde), a família deve \(Fmt.reais(total)) para você. \(partes.joined(separator: "; "))."
    }

    private func cartoesFalados(_ store: FamilyStore) -> [CartaoFalado] {
        store.cartoes.map { c in
            CartaoFalado(id: c.id, termos: IntentParser.termosCartao(apelido: store.config(c).apelido, nomeBanco: c.nomeBanco))
        }
    }

    private func propor(_ l: Lancamento, _ pedido: PedidoDivisao) {
        switch montarProposta(l, pedido) {
        case .success(let p):
            proposta = p
            responder("Entendi assim: \(p.texto) Está certo?")
        case .failure(let e):
            responder(e.mensagem)
        }
    }

    private struct Recusa: Error { let mensagem: String }

    private func montarProposta(_ l: Lancamento, _ pedido: PedidoDivisao) -> Result<Proposta, Recusa> {
        guard let store else { return .failure(Recusa(mensagem: "O app não está pronto.")) }
        guard let montado = MontadorDivisao.partes(pedido, total: l.valorCentavos) else {
            return .failure(Recusa(mensagem: "Os valores não fecham com o total da compra, que é \(Fmt.reais(l.valorCentavos)). Pode falar de novo?"))
        }
        let (modo, partes) = montado
        let nome: (UUID) -> String = { id in
            guard let f = store.familiar(id) else { return "?" }
            return f.ehTitular ? "você" : f.nome
        }
        var texto = "\(l.descricao), de \(Fmt.reais(l.valorCentavos))"
        if partes.count == 1 {
            texto += ", fica toda com \(nome(partes[0].familiarID))."
        } else {
            let lista = partes.map { "\(nome($0.familiarID)) \(Fmt.reais($0.valorCentavos))" }
            texto += ", dividida assim: \(lista.dropLast().joined(separator: ", ")) e \(lista.last!)."
        }
        if let hoje = store.donos(de: l.id) { texto += " Hoje ela está com \(hoje)." }
        return .success(Proposta(lancamentoID: l.id, modo: modo, partes: partes, texto: texto))
    }

    // MARK: Conversa ao vivo (o Gemini Live chama estas funções)

    func modoAoVivo(_ ativo: Bool) {
        aoVivo = ativo
        if ativo { falador.calar() }
    }

    /// Guarda no histórico o que foi dito na conversa ao vivo.
    func anotar(_ texto: String, daAssistente: Bool) {
        adicionar(MensagemChat(daAssistente: daAssistente, texto: String(texto.prefix(600))))
    }

    func proporAoVivo(_ l: Lancamento, _ pedido: PedidoDivisao) -> String {
        escolha = nil
        switch montarProposta(l, pedido) {
        case .success(let p):
            proposta = p
            return "Proposta na tela: \(p.texto) Pergunte se está certo."
        case .failure(let e):
            proposta = nil
            return e.mensagem
        }
    }

    func confirmarAoVivo() -> String {
        guard proposta != nil else { return "Não há proposta na tela (talvez ela já tenha tocado em Confirmar ou Mudar)." }
        confirmar()
        return mensagens.last?.texto ?? "Feito."
    }

    func cancelarAoVivo() -> String {
        proposta = nil
        escolha = nil
        return "Proposta descartada; nada mudou."
    }

    func desfazerAoVivo() -> String {
        guard let store, let ultima = store.familia.historico.last else { return "Não há nada para desfazer." }
        store.desfazerUltima()
        adicionar(MensagemChat(daAssistente: true, texto: "Desfiz: \(ultima.descricao)"))
        return "Desfeito: \(ultima.descricao)"
    }

    // MARK: Botões da tela

    func escolher(_ l: Lancamento) {
        guard let e = escolha else { return }
        escolha = nil
        adicionar(MensagemChat(daAssistente: false, texto: l.descricao))
        propor(l, e.pedido)
    }

    func confirmar() {
        guard let p = proposta, let store, let l = store.lancamento(p.lancamentoID) else { return }
        proposta = nil
        let ok = store.dividir(l, modo: p.modo, partes: p.partes, origem: .assistente)
        responder(ok ? "Pronto, está feito. Se mudar de ideia, toque em Desfazer lá embaixo."
                     : "Não consegui guardar essa divisão. Tente pela aba Gastos.")
    }

    func recusar() {
        proposta = nil
        escolha = nil
        responder("Tudo bem, não mudei nada. Pode falar de novo do seu jeito.")
    }

    func aceitar(_ s: Sugestao) {
        guard let store else { return }
        store.atribuir(s.lancamento, a: s.familiar, origem: .sugestao)
        responder("Pronto: \(s.lancamento.descricao) agora é de \(s.familiar.ehTitular ? "você" : s.familiar.nome).")
    }

    func calar() { falador.calar() }

    /// Aviso da própria assistente (ex.: ao receber prints da fatura).
    func dizer(_ texto: String) { responder(texto) }

    // MARK: Conversa

    private func responder(_ texto: String) {
        adicionar(MensagemChat(daAssistente: true, texto: texto))
        if !aoVivo { falador.falar(texto) }
    }

    private func adicionar(_ m: MensagemChat) {
        mensagens.append(m)
        if mensagens.count > 40 { mensagens.removeFirst(mensagens.count - 40) }
    }
}
