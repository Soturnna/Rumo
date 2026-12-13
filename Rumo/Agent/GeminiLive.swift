import AVFoundation
import Foundation

/// Modelo da conversa ao vivo. Lista fixa: nada digitado vira parte do pedido.
enum LiveModelChoice: String, CaseIterable, Identifiable {
    case gemini4 = "gemini-4-live"
    case gemini38 = "gemini-3.8-live"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gemini4: return "Gemini 4 Live"
        case .gemini38: return "Gemini 3.8 Live"
        }
    }

    var detalhe: String {
        switch self {
        case .gemini4: return "O mais natural: entende melhor e tem mais vozes"
        case .gemini38: return "Alternativa, se o 4 estiver lotado ou sem limite"
        }
    }

    static var current: LiveModelChoice {
        LiveModelChoice(rawValue: UserDefaults.standard.string(forKey: SettingsKey.liveModel) ?? "") ?? .gemini4
    }
}

/// Vozes prontas do Gemini Live que funcionam nos dois modelos.
struct VozLive: Identifiable, Equatable {
    let nome: String
    let jeito: String
    var id: String { nome }

    static let lista: [VozLive] = [
        VozLive(nome: "Zephyr", jeito: "Clara e animada (padrão)"),
        VozLive(nome: "Sulafat", jeito: "Calorosa"),
        VozLive(nome: "Vindemiatrix", jeito: "Gentil"),
        VozLive(nome: "Achernar", jeito: "Suave"),
        VozLive(nome: "Aoede", jeito: "Leve e tranquila"),
        VozLive(nome: "Kore", jeito: "Firme e segura"),
        VozLive(nome: "Gacrux", jeito: "Madura"),
        VozLive(nome: "Charon", jeito: "Grave, masculina"),
        VozLive(nome: "Puck", jeito: "Alegre, masculina")
    ]

    static var escolhida: VozLive {
        let nome = UserDefaults.standard.string(forKey: SettingsKey.liveVoice) ?? ""
        return lista.first { $0.nome == nome } ?? lista[0]
    }
}

/// Conversa por voz com o Gemini Live: a pessoa fala, o modelo responde falando,
/// e as ações passam pelas mesmas regras da assistente (a divisão aparece na tela
/// e só é guardada com o "sim"; tudo pode ser desfeito).
///
/// Segurança: a chave do Gemini só é usada para pedir um token de uso único,
/// que vale 1 minuto para abrir a conversa; a conversa em si usa esse token.
@MainActor
final class ConversaAoVivo: ObservableObject {
    enum Estado: Equatable { case desligada, conectando, ouvindo, falando }

    @Published private(set) var estado: Estado = .desligada
    /// O que o Gemini entendeu da fala da pessoa até agora.
    @Published private(set) var ouvido = ""
    /// Volume da voz da pessoa (0 a 1), para a esfera da tela reagir.
    @Published private(set) var nivel: Double = 0
    /// Microfone silenciado: o Gemini não ouve nada até religar.
    @Published private(set) var mudo = false
    @Published var erro: String?
    /// Cada etapa da conversa, para achar onde ela trava ("Detalhes técnicos").
    /// Nunca guarda o token, a chave ou o que foi falado.
    @Published private(set) var registro: [String] = []

    var ativa: Bool { estado != .desligada }
    private var vistos: Set<String> = []

    private weak var assistente: AssistantEngine?
    private weak var store: FamilyStore?
    private var canal: CanalLive?
    private var audio: AudioLive?
    private var leitura: Task<Void, Never>?
    private var falaPessoa = ""
    private var falaAssistente = ""
    private var codPessoa: [String: Familiar] = [:]
    private var codCompra: [String: Lancamento] = [:]
    private var codCartao: [String: Cartao] = [:]

    func iniciar(assistente: AssistantEngine, store: FamilyStore) async {
        guard !ativa else { return }
        erro = nil
        registro = []
        vistos = []
        etapa("Começando (\(LiveModelChoice.current.label), voz \(VozLive.escolhida.nome))")
        guard GeminiClient.hasKey else {
            erro = GeminiError.missingKey.errorDescription
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            erro = "Para conversar, permita o microfone em Ajustes do iPhone."
            return
        }
        self.assistente = assistente
        self.store = store
        estado = .conectando

        do {
            // 1ª tentativa: configuração completa. Se o Google recusar a configuração,
            // tenta de novo com a mais simples (sem os ajustes opcionais).
            for completa in [true, false] {
                etapa("Pedindo token de acesso…")
                let token = try await Self.pedirToken()
                etapa("Token recebido. Abrindo a conexão…")
                let canal = CanalLive(token: token)
                canal.aoMarco = { [weak self] texto in
                    Task { @MainActor in self?.etapa(texto) }
                }
                self.canal = canal
                canal.enviar(montarSetup(store: store, completa: completa))
                etapa(completa ? "Configuração enviada." : "Configuração simples enviada.")
                do {
                    try await esperarSetup(canal)
                    etapa("O Gemini aceitou a configuração.")
                    break
                } catch {
                    etapa("Falhou: \(canal.diagnostico(error))")
                    let recusou = canal.fechouPeloServidor
                    canal.fechar()
                    self.canal = nil
                    guard completa, recusou else { throw ErroLive(mensagem: canal.motivoFechamento ?? Self.mensagem(error)) }
                    etapa("Tentando de novo com a configuração simples…")
                }
            }
            guard let canal else { throw ErroLive(mensagem: "Não foi possível começar a conversa ao vivo.") }

            let audio = AudioLive(enviar: { [canal] pcm in canal.enviarAudio(pcm) },
                                  aoNivel: { [weak self] v in
                                      Task { @MainActor in self?.nivel = v }
                                  })
            try audio.comecar()
            self.audio = audio
            etapa("Microfone ligado (\(audio.formatoMicrofone)).")
        } catch {
            let msg = Self.mensagem(error)
            etapa("Parou: \(msg)")
            desligar()
            erro = msg
            return
        }

        estado = .ouvindo
        assistente.modoAoVivo(true)
        GeminiInterpreter.registrarAoVivo(modelo: LiveModelChoice.current.rawValue, compras: codCompra.count)
        leitura = Task { [weak self] in await self?.lerMensagens() }
    }

    private func etapa(_ texto: String) {
        let hora = Self.relogio.string(from: Date())
        registro.append("\(hora)  \(texto)")
        if registro.count > 60 { registro.removeFirst(registro.count - 60) }
    }

    private static let relogio: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static func mensagem(_ error: Error) -> String {
        if let e = error as? GeminiError { return e.errorDescription ?? "Erro do Gemini." }
        if let e = error as? ErroLive { return e.mensagem }
        if let e = error as? URLError { return GeminiClient.describe(e) }
        let ns = error as NSError
        return "Não foi possível começar a conversa ao vivo (\(ns.domain) \(ns.code))."
    }

    func alternarMudo() {
        guard let audio else { return }
        mudo.toggle()
        audio.mudo = mudo
        nivel = 0
        // Avisa que o áudio parou, para o Gemini não esperar o resto da frase.
        if mudo { canal?.enviar(["realtimeInput": ["audioStreamEnd": true]]) }
    }

    /// A pessoa tocou em parar (ou saiu da tela).
    func encerrar() {
        guard ativa else { return }
        guardarFalas()
        desligar()
    }

    private func desligar() {
        leitura?.cancel()
        leitura = nil
        audio?.parar()
        audio = nil
        canal?.fechar()
        canal = nil
        estado = .desligada
        ouvido = ""
        nivel = 0
        mudo = false
        falaPessoa = ""
        falaAssistente = ""
        assistente?.modoAoVivo(false)
    }

    // MARK: Mensagens do servidor

    private func esperarSetup(_ canal: CanalLive) async throws {
        // A primeira resposta deve ser "setupComplete"; o servidor fecha a conexão
        // se algo estiver errado (modelo, limite, token).
        let espera = Task {
            try await Task.sleep(nanoseconds: 15_000_000_000)
            canal.expirou = true
            canal.fechar()
        }
        defer { espera.cancel() }
        while true {
            let msg = try await canal.receber()
            if msg["setupComplete"] != nil { return }
            etapa("Mensagem antes da confirmação: \(msg.keys.sorted().joined(separator: ", "))")
        }
    }

    private func lerMensagens() async {
        while !Task.isCancelled, let canal {
            do {
                let msg = try await canal.receber()
                tratar(msg)
            } catch {
                guard !Task.isCancelled, ativa else { return }
                etapa("Conexão fechada: \(canal.diagnostico(error))")
                let motivo = canal.motivoFechamento
                guardarFalas()
                desligar()
                erro = motivo ?? "A conversa ao vivo caiu. Toque no microfone para falar de novo."
                return
            }
        }
    }

    /// Anota só a primeira vez que cada tipo de mensagem chega.
    private func primeiraVez(_ tipo: String, _ texto: String) {
        guard !vistos.contains(tipo) else { return }
        vistos.insert(tipo)
        etapa(texto)
    }

    private func tratar(_ msg: [String: Any]) {
        let conhecidas: Set<String> = ["serverContent", "toolCall", "toolCallCancellation", "goAway",
                                       "sessionResumptionUpdate", "usageMetadata", "voiceActivity", "setupComplete"]
        for chave in msg.keys where !conhecidas.contains(chave) {
            primeiraVez("?" + chave, "Mensagem desconhecida do Gemini: \(chave)")
        }
        if msg["voiceActivity"] != nil { primeiraVez("voz", "O Gemini detectou a sua voz.") }
        if let conteudo = msg["serverContent"] as? [String: Any] {
            if conteudo["inputTranscription"] != nil { primeiraVez("ouviu", "O Gemini transcreveu a sua fala.") }
            if conteudo["modelTurn"] != nil { primeiraVez("resposta", "Primeira resposta do Gemini chegou.") }
            if let t = (conteudo["inputTranscription"] as? [String: Any])?["text"] as? String {
                falaPessoa += t
                ouvido = falaPessoa.trimmingCharacters(in: .whitespaces)
            }
            if let t = (conteudo["outputTranscription"] as? [String: Any])?["text"] as? String {
                guardarFalaPessoa()
                falaAssistente += t
            }
            if let turno = conteudo["modelTurn"] as? [String: Any],
               let partes = turno["parts"] as? [[String: Any]] {
                for parte in partes {
                    if let dados = (parte["inlineData"] as? [String: Any])?["data"] as? String,
                       let pcm = Data(base64Encoded: dados) {
                        guardarFalaPessoa()
                        primeiraVez("audio", "Tocando o áudio da resposta.")
                        audio?.tocar(pcm)
                        estado = .falando
                    }
                }
            }
            if conteudo["interrupted"] as? Bool == true {
                // A pessoa falou por cima: para a voz na hora.
                audio?.interromper()
                guardarFalaAssistente(cortada: true)
                estado = .ouvindo
            }
            if conteudo["turnComplete"] as? Bool == true {
                guardarFalas()
                estado = .ouvindo
            }
        }
        if let chamada = msg["toolCall"] as? [String: Any],
           let funcoes = chamada["functionCalls"] as? [[String: Any]] {
            guardarFalaPessoa()
            let respostas: [[String: Any]] = funcoes.map { f in
                let nome = f["name"] as? String ?? ""
                etapa("O Gemini pediu: \(nome)")
                let resultado = executar(nome, f["args"] as? [String: Any] ?? [:])
                var r: [String: Any] = ["name": nome, "response": ["result": resultado]]
                if let id = f["id"] { r["id"] = id }
                return r
            }
            canal?.enviar(["toolResponse": ["functionResponses": respostas]])
        }
        if msg["goAway"] != nil {
            etapa("O Gemini avisou que vai encerrar (limite de tempo).")
            erro = "A conversa ao vivo chegou ao limite de tempo. Toque no microfone para continuar."
        }
    }

    private func guardarFalaPessoa() {
        let t = falaPessoa.trimmingCharacters(in: .whitespacesAndNewlines)
        falaPessoa = ""
        ouvido = ""
        if !t.isEmpty { assistente?.anotar(t, daAssistente: false) }
    }

    private func guardarFalaAssistente(cortada: Bool = false) {
        let t = falaAssistente.trimmingCharacters(in: .whitespacesAndNewlines)
        falaAssistente = ""
        if !t.isEmpty { assistente?.anotar(cortada ? t + "…" : t, daAssistente: true) }
    }

    private func guardarFalas() {
        guardarFalaPessoa()
        guardarFalaAssistente()
    }

    // MARK: Ferramentas (o que o modelo pode pedir ao app)

    private func executar(_ nome: String, _ args: [String: Any]) -> String {
        guard let assistente else { return "O app não está disponível agora." }
        switch nome {
        case "propor_divisao":
            guard let cod = args["compra"] as? String, let compra = codCompra[cod] else {
                return "Compra não encontrada. Use um código da lista de compras ou pergunte qual é a compra."
            }
            let codigos = args["pessoas"] as? [String] ?? []
            let pessoas = codigos.compactMap { codPessoa[$0]?.id }.uniqued()
            guard !pessoas.isEmpty, pessoas.count == codigos.count else {
                return "Pessoa desconhecida. Use só códigos da lista de pessoas."
            }
            var tipo = TipoPedido.iguais
            let percentuais = (args["percentuais"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            let valores = (args["valores"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } ?? []
            if percentuais.count == pessoas.count, percentuais.reduce(0, +) == 100, percentuais.allSatisfy({ $0 >= 0 }) {
                tipo = .percentuais(percentuais)
            } else if valores.count == pessoas.count, valores.allSatisfy({ $0 >= 0 && $0 < 1_000_000 }) {
                tipo = .valores(valores.map { Int(($0 * 100).rounded()) })
            }
            return assistente.proporAoVivo(compra, PedidoDivisao(pessoas: pessoas, tipo: tipo))
        case "confirmar_proposta":
            return assistente.confirmarAoVivo()
        case "cancelar_proposta":
            return assistente.cancelarAoVivo()
        case "quanto_devem":
            let id = (args["pessoa"] as? String).flatMap { codPessoa[$0] }.flatMap { $0.ehTitular ? nil : $0.id }
            let cartao = (args["cartao"] as? String).flatMap { codCartao[$0] }
            return assistente.textoConsulta(id, cartaoID: cartao?.id)
        case "desfazer_ultima":
            return assistente.desfazerAoVivo()
        default:
            return "Função desconhecida."
        }
    }

    // MARK: Configuração da conversa

    private func montarSetup(store: FamilyStore, completa: Bool) -> [String: Any] {
        let compras = Array(store.lancamentos().prefix(80))
        codPessoa = Dictionary(uniqueKeysWithValues: store.familiares.enumerated().map { ("P\($0.offset + 1)", $0.element) })
        codCompra = Dictionary(uniqueKeysWithValues: compras.enumerated().map { ("e\($0.offset + 1)", $0.element) })
        codCartao = Dictionary(uniqueKeysWithValues: store.cartoes.enumerated().map { ("c\($0.offset + 1)", $0.element) })
        let cartoesTxt = codCartao.keys.sorted(by: Self.porNumero).map { cod -> String in
            let c = codCartao[cod]!
            return "\(cod): \(store.config(c).apelido) (\(c.nomeBanco))"
        }.joined(separator: "\n")

        let pessoasTxt = codPessoa.keys.sorted(by: Self.porNumero).map { cod -> String in
            let f = codPessoa[cod]!
            return "\(cod): \(f.ehTitular ? "a própria usuária (eu, mim, comigo); nome \(f.nome)" : f.nome)"
        }.joined(separator: "\n")
        let comprasTxt = codCompra.keys.sorted(by: Self.porNumero).map { cod -> String in
            let l = codCompra[cod]!
            let cartao = codCartao.first { $0.value.id == l.cartaoID }?.key ?? "?"
            var linha = "\(cod): \(l.descricao), \(Fmt.reais(l.valorCentavos)), dia \(Fmt.data(l.data)), cartão \(cartao)"
            if let donos = store.donos(de: l.id) { linha += ", hoje com \(donos)" }
            return linha
        }.joined(separator: "\n")

        let instrucao = """
        Você é a assistente do app Contas da Família e conversa por voz, em português do Brasil, com uma senhora \
        que divide a fatura do cartão de crédito com a família. Fale de forma calma, simples e curta (uma ou duas frases), \
        com valores em reais por extenso natural ("cento e vinte reais e cinquenta centavos").
        Regras:
        - Nunca diga os códigos (P1, e3) em voz alta; diga o nome da pessoa e da loja.
        - Para dizer de quem é uma compra ou dividir, chame propor_divisao. A proposta aparece na tela; leia o resumo \
        e pergunte se está certo.
        - Só chame confirmar_proposta depois que ela disser claramente que sim. Se ela disser não, chame cancelar_proposta.
        - Para saber quanto alguém deve, chame quanto_devem; se ela citar um cartão, passe o código dele. Para desfazer a última mudança, chame desfazer_ultima.
        - Se não tiver certeza de qual compra é, pergunte, citando no máximo três opções.
        - Use só as compras e pessoas das listas abaixo. Não invente valores.
        - Fatura de \(BillCycle.nome(store.mesSelecionado)).
        Pessoas:
        \(pessoasTxt)
        Cartões:
        \(cartoesTxt)
        Compras da fatura:
        \(comprasTxt.isEmpty ? "(nenhuma compra importada)" : comprasTxt)
        """

        let vocabulario = (store.familiares.map(\.nome) + store.cartoes.map { store.config($0).apelido }
            + compras.map(\.descricao)).uniqued().prefix(50)
        let modelo = LiveModelChoice.current
        var fala: [String: Any] = ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": VozLive.escolhida.nome]]]
        var ferramentas = Self.ferramentas
        var transcricao: [String: Any] = [:]
        var setup: [String: Any] = [
            "model": "models/\(modelo.rawValue)",
            "systemInstruction": ["parts": [["text": instrucao]]],
            "outputAudioTranscription": [String: Any]()
        ]
        if completa {
            fala["languageCode"] = "pt-BR"
            transcricao = ["languageCodes": ["pt-BR"], "customVocabulary": Array(vocabulario)]
            // Espera 0,8 s de silêncio antes de responder: pausas curtas não cortam a frase.
            setup["realtimeInputConfig"] = ["automaticActivityDetection": ["silenceDurationMs": 800]]
        } else {
            // Simples: sem idioma fixo, vocabulário nem "behavior" nas funções.
            ferramentas = ferramentas.map { var f = $0; f["behavior"] = nil; return f }
        }
        setup["generationConfig"] = ["responseModalities": ["AUDIO"], "speechConfig": fala] as [String: Any]
        setup["tools"] = [["functionDeclarations": ferramentas]]
        setup["inputAudioTranscription"] = transcricao
        return ["setup": setup]
    }

    private static func porNumero(_ a: String, _ b: String) -> Bool {
        (Int(a.dropFirst()) ?? 0) < (Int(b.dropFirst()) ?? 0)
    }

    private static let ferramentas: [[String: Any]] = [
        [
            "name": "propor_divisao",
            "description": "Mostra na tela de quem é uma compra (uma pessoa) ou como dividi-la (várias). Não guarda nada.",
            "behavior": "BLOCKING",
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "compra": ["type": "STRING", "description": "Código da compra, por exemplo e3"],
                    "pessoas": ["type": "ARRAY", "items": ["type": "STRING"], "description": "Códigos das pessoas, por exemplo P1"],
                    "percentuais": ["type": "ARRAY", "items": ["type": "INTEGER"],
                                    "description": "Opcional: percentual de cada pessoa, na mesma ordem, somando 100"],
                    "valores": ["type": "ARRAY", "items": ["type": "NUMBER"],
                                "description": "Opcional: valor em reais de cada pessoa, na mesma ordem"]
                ] as [String: Any],
                "required": ["compra", "pessoas"]
            ] as [String: Any]
        ],
        ["name": "confirmar_proposta", "behavior": "BLOCKING",
         "description": "Guarda a proposta que está na tela. Só depois de um sim claro."],
        ["name": "cancelar_proposta", "behavior": "BLOCKING",
         "description": "Descarta a proposta que está na tela."],
        [
            "name": "quanto_devem",
            "description": "Diz quanto cada pessoa deve na fatura, ou só uma pessoa.",
            "behavior": "BLOCKING",
            "parameters": [
                "type": "OBJECT",
                "properties": ["pessoa": ["type": "STRING", "description": "Opcional: código da pessoa"],
                               "cartao": ["type": "STRING", "description": "Opcional: código do cartão, por exemplo c1"]]
            ] as [String: Any]
        ],
        ["name": "desfazer_ultima", "behavior": "BLOCKING",
         "description": "Desfaz a última mudança feita nas divisões."]
    ]

    // MARK: Token de uso único

    private static let host = "generativelanguage.googleapis.com"

    /// Troca a chave por um token que só abre UMA conversa, e só no próximo minuto.
    private static func pedirToken() async throws -> String {
        guard let chave = KeychainStore.read(.geminiApiKey) else { throw GeminiError.missingKey }
        guard let url = URL(string: "https://\(host)/v1beta/auth_tokens") else { throw GeminiError.invalidResponse }
        let agora = Date()
        let iso = ISO8601DateFormatter()
        let corpo: [String: Any] = [
            "uses": 1,
            "expireTime": iso.string(from: agora.addingTimeInterval(30 * 60)),
            "newSessionExpireTime": iso.string(from: agora.addingTimeInterval(60))
        ]
        var pedido = URLRequest(url: url)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue(chave, forHTTPHeaderField: "x-goog-api-key")
        pedido.httpBody = try JSONSerialization.data(withJSONObject: corpo)

        let resultado: (Data, URLResponse)
        do {
            resultado = try await CanalLive.sessaoHTTP.data(for: pedido)
        } catch let e as URLError {
            throw GeminiError.network(GeminiClient.describe(e), retryable: false)
        }
        let (dados, resposta) = resultado
        guard let http = resposta as? HTTPURLResponse, http.url?.host == host else { throw GeminiError.invalidResponse }
        if let e = GeminiClient.erroHTTP(http.statusCode, dados) { throw e }
        guard let raiz = try? JSONSerialization.jsonObject(with: dados) as? [String: Any],
              let nome = raiz["name"] as? String, !nome.isEmpty else { throw GeminiError.invalidResponse }
        return nome
    }
}

struct ErroLive: Error {
    let mensagem: String
}

/// A conexão WebSocket com o Gemini Live (endereço fixo, token no cabeçalho).
final class CanalLive: @unchecked Sendable {
    static let sessaoHTTP: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    private let tarefa: URLSessionWebSocketTask
    /// Avisos para o registro da tela (primeiro áudio enviado, erros de envio).
    var aoMarco: (@Sendable (String) -> Void)?
    var expirou = false
    private let trava = NSLock()
    private var pacotes = 0
    private var erroDeEnvio = false

    init(token: String) {
        // O token vai no endereço (access_token), como manda a documentação do Live.
        // Não é a chave: vale para uma única conversa e só no próximo minuto.
        // (O cabeçalho Authorization não serve: o iOS o reserva e pode descartá-lo.)
        var partes = URLComponents(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained")!
        partes.queryItems = [URLQueryItem(name: "access_token", value: token)]
        tarefa = Self.sessaoHTTP.webSocketTask(with: URLRequest(url: partes.url!))
        tarefa.maximumMessageSize = 16 * 1024 * 1024
        tarefa.resume()
    }

    func enviar(_ objeto: [String: Any]) {
        guard let dados = try? JSONSerialization.data(withJSONObject: objeto),
              let texto = String(data: dados, encoding: .utf8) else { return }
        tarefa.send(.string(texto)) { [weak self] erro in
            guard let self, let erro else { return }
            self.trava.lock()
            let primeiro = !self.erroDeEnvio
            self.erroDeEnvio = true
            self.trava.unlock()
            if primeiro { self.aoMarco?("Erro ao enviar: \((erro as NSError).domain) \((erro as NSError).code)") }
        }
    }

    func enviarAudio(_ pcm: Data) {
        enviar(["realtimeInput": ["audio": ["data": pcm.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]]])
        trava.lock()
        pacotes += 1
        let n = pacotes
        trava.unlock()
        if n == 1 || n == 50 || n % 500 == 0 { aoMarco?("Áudio do microfone enviado: \(n) pacotes.") }
    }

    /// O servidor fechou a conexão (e não a internet, nem o tempo de espera).
    var fechouPeloServidor: Bool { !expirou && tarefa.closeCode != .invalid }

    /// Detalhe técnico para o registro: código de fechamento, motivo e HTTP.
    func diagnostico(_ erro: Error) -> String {
        if expirou { return "o Gemini não respondeu em 15 segundos" }
        var partes: [String] = []
        if let http = tarefa.response as? HTTPURLResponse { partes.append("HTTP \(http.statusCode)") }
        if tarefa.closeCode != .invalid {
            partes.append("código \(tarefa.closeCode.rawValue)")
            if let r = tarefa.closeReason, !r.isEmpty {
                partes.append(String(decoding: r.prefix(200), as: UTF8.self))
            }
        }
        let ns = erro as NSError
        partes.append("\(ns.domain) \(ns.code)")
        return partes.joined(separator: " · ")
    }

    func receber() async throws -> [String: Any] {
        let mensagem = try await tarefa.receive()
        let dados: Data
        switch mensagem {
        case .data(let d): dados = d
        case .string(let s): dados = Data(s.utf8)
        @unknown default: dados = Data()
        }
        return (try? JSONSerialization.jsonObject(with: dados)) as? [String: Any] ?? [:]
    }

    func fechar() {
        tarefa.cancel(with: .normalClosure, reason: nil)
    }

    /// Explica por que o Google fechou a conversa (limite, modelo, chave).
    /// Só palavras-chave do motivo são usadas; o texto não é guardado.
    var motivoFechamento: String? {
        // Recusado já na abertura (antes de virar WebSocket): o código HTTP diz por quê.
        if let http = tarefa.response as? HTTPURLResponse, http.statusCode != 101,
           let e = GeminiClient.erroHTTP(http.statusCode, Data()) {
            return "\(e.errorDescription ?? "Erro") (abertura: \(http.statusCode))"
        }
        guard tarefa.closeCode != .invalid else { return nil }
        let original = tarefa.closeReason.map { String(decoding: $0.prefix(300), as: UTF8.self) } ?? ""
        let motivo = original.lowercased()
        if motivo.contains("quota") || motivo.contains("exhausted") || motivo.contains("rate") {
            return GeminiError.quotaExceeded.errorDescription
        }
        if motivo.contains("not found") && motivo.contains("model") {
            return "Este modelo ao vivo não está disponível para a sua chave. Troque em Ajustes › Assistente."
        }
        if motivo.contains("api key") || motivo.contains("token") || motivo.contains("permission") || motivo.contains("auth") {
            return GeminiError.invalidKey.errorDescription
        }
        // Motivo desconhecido: mostra o que o Google disse, para dar para corrigir.
        let detalhe = original.trimmingCharacters(in: .whitespacesAndNewlines)
        return "O Gemini encerrou a conversa ao vivo (código \(tarefa.closeCode.rawValue))"
            + (detalhe.isEmpty ? "." : ": \(detalhe.prefix(160))")
    }
}

/// Microfone (16 kHz, como o Gemini pede) e alto-falante (24 kHz, como ele responde).
/// O processamento de voz do iPhone tira o eco: a assistente não ouve a si mesma.
final class AudioLive: @unchecked Sendable {
    private let motor = AVAudioEngine()
    private let tocador = AVAudioPlayerNode()
    private let formatoResposta = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private let formatoEnvio = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var conversor: AVAudioConverter?
    private let enviar: @Sendable (Data) -> Void
    private let aoNivel: @Sendable (Double) -> Void
    var mudo = false
    private(set) var formatoMicrofone = "?"

    init(enviar: @escaping @Sendable (Data) -> Void, aoNivel: @escaping @Sendable (Double) -> Void) {
        self.enviar = enviar
        self.aoNivel = aoNivel
    }

    func comecar() throws {
        let sessao = AVAudioSession.sharedInstance()
        do {
            try sessao.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker])
            try sessao.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            throw ErroLive(mensagem: "Não foi possível usar o microfone.")
        }
        let entrada = motor.inputNode
        try? entrada.setVoiceProcessingEnabled(true)
        motor.attach(tocador)
        motor.connect(tocador, to: motor.mainMixerNode, format: formatoResposta)

        let formatoMic = entrada.outputFormat(forBus: 0)
        formatoMicrofone = "\(Int(formatoMic.sampleRate)) Hz, \(formatoMic.channelCount) canal(is)"
        guard formatoMic.sampleRate > 0, let conversor = AVAudioConverter(from: formatoMic, to: formatoEnvio) else {
            throw ErroLive(mensagem: "Não foi possível usar o microfone.")
        }
        self.conversor = conversor
        entrada.installTap(onBus: 0, bufferSize: 2048, format: formatoMic) { [weak self] buffer, _ in
            self?.converterEEnviar(buffer)
        }
        motor.prepare()
        do {
            try motor.start()
        } catch {
            entrada.removeTap(onBus: 0)
            throw ErroLive(mensagem: "Não foi possível usar o microfone.")
        }
        tocador.play()
    }

    func parar() {
        motor.inputNode.removeTap(onBus: 0)
        tocador.stop()
        motor.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Áudio da resposta: PCM 16 bits, 24 kHz, mono.
    func tocar(_ pcm: Data) {
        let amostras = pcm.count / 2
        guard amostras > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: formatoResposta, frameCapacity: AVAudioFrameCount(amostras)),
              let destino = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(amostras)
        pcm.withUnsafeBytes { bruto in
            for i in 0..<amostras {
                let v = Int16(littleEndian: bruto.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                destino[i] = Float(v) / 32_768
            }
        }
        tocador.scheduleBuffer(buffer)
        if !tocador.isPlaying { tocador.play() }
    }

    /// Para a voz na hora (a pessoa falou por cima).
    func interromper() {
        tocador.stop()
        tocador.play()
    }

    private func converterEEnviar(_ buffer: AVAudioPCMBuffer) {
        guard let conversor, buffer.frameLength > 0, !mudo else { return }
        let razao = formatoEnvio.sampleRate / buffer.format.sampleRate
        let capacidade = AVAudioFrameCount(Double(buffer.frameLength) * razao) + 64
        guard let saida = AVAudioPCMBuffer(pcmFormat: formatoEnvio, frameCapacity: capacidade) else { return }
        var entregue = false
        var falha: NSError?
        conversor.convert(to: saida, error: &falha) { _, status in
            if entregue {
                status.pointee = .noDataNow
                return nil
            }
            entregue = true
            status.pointee = .haveData
            return buffer
        }
        guard falha == nil, saida.frameLength > 0, let canal = saida.int16ChannelData?[0] else { return }
        let n = Int(saida.frameLength)
        enviar(Data(bytes: canal, count: n * 2))
        var soma: Double = 0
        for i in 0..<n {
            let v = Double(canal[i]) / 32_768
            soma += v * v
        }
        aoNivel(min(1, (soma / Double(n)).squareRoot() * 4))
    }
}
