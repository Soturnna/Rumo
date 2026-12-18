import SwiftUI

/// Etapa 17 · Assistente local por texto. Sem rede. Responde consultas com os mesmos cálculos do app
/// e propõe lançamentos, agendamentos e categorias. Só o toque em Confirmar grava (e dá para desfazer).
struct TelaAssistente: View {
    struct Mensagem: Identifiable, Hashable {
        enum Conteudo: Hashable { case minha(String), texto(String), proposta(UUID), feito(String, podeDesfazer: Bool) }
        let id = UUID()
        var conteudo: Conteudo
    }

    @EnvironmentObject private var store: RumoStore
    @State private var texto = ""
    @State private var mensagens: [Mensagem] = [
        Mensagem(conteudo: .texto("Oi! Pergunte ou peça um lançamento. Eu mostro uma proposta e nada é gravado sem o seu toque em Confirmar."))
    ]
    @State private var propostas: [UUID: PropostaAssistente] = [:]
    @State private var resolvidas = Set<UUID>()
    @FocusState private var focado: Bool
    /// Etapa 21: voz só no aparelho; o texto ditado vai para a caixa, para revisar antes de enviar.
    @StateObject private var voz = SpeechInput()
    @State private var falador = Falador()
    @Environment(\.scenePhase) private var fase
    @EnvironmentObject private var lock: AppLock

    var body: some View {
        ScrollViewReader { rolar in
            TelaRolavel {
                CabecalhoRumo(titulo: "Assistente", subtitulo: "Local, sem internet")
                    .padding(.top, RumoEspaco.p)
                ForEach(mensagens) { m in
                    linha(m).id(m.id)
                }
                if mensagens.count <= 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Experimente").font(.footnote).foregroundStyle(RumoCor.secundario)
                        ForEach(["Quanto gastei este mês?", "Quanto devo?", "Quando me mudo?", "Gastei 35 no mercado no pix"], id: \.self) { s in
                            Button { enviar(s) } label: {
                                Text(s).font(.subheadline).foregroundStyle(RumoCor.texto)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .vidroClaro(22)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .onChange(of: mensagens.count) { _, _ in
                if let u = mensagens.last { withAnimation { rolar.scrollTo(u.id, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { barraDigitar }
        // Ao ir para o fundo ou bloquear: para de ouvir e de falar na hora.
        .onChange(of: fase) { _, f in if f != .active { pararVoz() } }
        .onChange(of: lock.isLocked) { _, bloqueado in if bloqueado { pararVoz() } }
        .onDisappear { pararVoz() }
        .alert("Voz", isPresented: Binding(get: { voz.erro != nil }, set: { if !$0 { voz.erro = nil } })) {
            Button("OK", role: .cancel) { voz.erro = nil }
        } message: { Text(voz.erro ?? "") }
    }

    private func pararVoz() {
        if voz.ouvindo { voz.parar() }
        falador.calar()
    }

    private func microfone() {
        if voz.ouvindo { voz.parar(); return }
        focado = false
        Task {
            await voz.comecar { frase in
                guard !frase.isEmpty else { return }
                texto = frase          // revisar e tocar em Enviar
                focado = true
            }
        }
    }

    // MARK: Conversa

    private func enviar(_ bruto: String) {
        let t = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mensagens.append(Mensagem(conteudo: .minha(t)))
        texto = ""
        focado = false
        switch InterpretadorLocal.responder(t, estado: store.estado, hoje: .hoje(), versao: store.versaoEstado) {
        case .texto(let r):
            mensagens.append(Mensagem(conteudo: .texto(r)))
        case .proposta(let p):
            propostas[p.id] = p
            mensagens.append(Mensagem(conteudo: .proposta(p.id)))
        }
    }

    @ViewBuilder
    private func linha(_ m: Mensagem) -> some View {
        switch m.conteudo {
        case .minha(let t): Balao(texto: t, minha: true)
        case .texto(let t):
            Balao(texto: t, minha: false)
                .contextMenu {
                    Button("Ler em voz alta", systemImage: "speaker.wave.2") {
                        falador.dizer(t, voz: VozAssistente.escolhida, velocidade: VozAssistente.velocidade)
                    }
                }
        case .proposta(let id):
            if let p = propostas[id] {
                CartaoProposta(proposta: Binding(get: { propostas[id] ?? p }, set: { propostas[id] = $0 }),
                               resolvida: resolvidas.contains(id),
                               confirmar: { confirmar(id) },
                               cancelar: {
                                   resolvidas.insert(id)
                                   mensagens.append(Mensagem(conteudo: .texto("Proposta cancelada. Nada foi gravado.")))
                               },
                               refazer: {
                                   resolvidas.insert(id)
                                   var nova = propostas[id]!
                                   nova.id = UUID()
                                   nova.versaoEstado = store.versaoEstado
                                   propostas[nova.id] = nova
                                   mensagens.append(Mensagem(conteudo: .proposta(nova.id)))
                               })
            }
        case .feito(let t, let pode):
            HStack {
                Label(t, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.destaque)
                Spacer()
                if pode && store.podeDesfazer && store.ultimaAcao != nil {
                    Button("Desfazer") {
                        store.desfazer()
                        mensagens.append(Mensagem(conteudo: .texto("Desfeito.")))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(RumoCor.destaque).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func confirmar(_ id: UUID) {
        guard let p = propostas[id] else { return }
        switch store.executar(p) {
        case .feito(let d):
            resolvidas.insert(id)
            mensagens.append(Mensagem(conteudo: .feito(d, podeDesfazer: true)))
        case .jaFeito:
            break
        case .desatualizada:
            mensagens.append(Mensagem(conteudo: .texto("Os dados mudaram depois desta proposta. Toque em Refazer para revisar com os números de agora.")))
        case .incompleta(let faltam):
            mensagens.append(Mensagem(conteudo: .texto("Falta escolher: \(faltam.joined(separator: ", ")).")))
        case .falhou(let erro):
            mensagens.append(Mensagem(conteudo: .texto(erro)))
            store.erro = nil
        }
    }

    private var barraDigitar: some View {
        HStack(spacing: 10) {
            Button(action: microfone) {
                Image(systemName: voz.ouvindo ? "stop.fill" : "mic.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(voz.ouvindo ? .white : RumoCor.texto)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(voz.ouvindo ? RumoCor.erro : Color.white.opacity(0.7)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voz.ouvindo ? "Parar de ouvir" : "Ditar")
            TextField(voz.ouvindo ? (voz.textoParcial.isEmpty ? "Ouvindo…" : voz.textoParcial) : "Pergunte ou peça um lançamento",
                      text: $texto, axis: .vertical)
                .lineLimit(1...4)
                .focused($focado)
                .submitLabel(.send)
                .onSubmit { enviar(texto) }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .vidroClaro(24)
                .accessibilityIdentifier("campo-assistente")
            Button { enviar(texto) } label: {
                Image(systemName: "arrow.up").font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(texto.isEmpty ? RumoCor.apagado : RumoCor.texto))
            }
            .buttonStyle(.plain)
            .disabled(texto.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Enviar")
        }
        .padding(.horizontal, RumoEspaco.margem)
        .padding(.vertical, 10)
        .background(FaixaFosca())
    }
}

/// Cartão editável da proposta: data completa, valor, campos e o efeito antes/depois.
struct CartaoProposta: View {
    @Binding var proposta: PropostaAssistente
    let resolvida: Bool
    let confirmar: () -> Void
    let cancelar: () -> Void
    let refazer: () -> Void
    @EnvironmentObject private var store: RumoStore
    @State private var valorTexto = ""

    var body: some View {
        let e = store.estado
        let velha = proposta.versaoEstado != store.versaoEstado
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icone).foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                Text(proposta.titulo).font(.headline).foregroundStyle(RumoCor.texto)
            }
            if case .recategorizar = proposta.tipo {
                camposRecategorizar(e)
            } else {
                camposLancamento(e)
            }
            Text(impacto(e)).font(.footnote).foregroundStyle(RumoCor.secundario)
            if resolvida {
                Text("Encerrada.").font(.footnote).foregroundStyle(RumoCor.apagado)
            } else if velha {
                Text("Os dados mudaram depois desta proposta.").font(.footnote).foregroundStyle(RumoCor.alerta)
                HStack {
                    BotaoPilula(titulo: "Refazer", icone: "arrow.clockwise", estilo: .verde, acao: refazer)
                    BotaoPilula(titulo: "Cancelar", estilo: .vidro, acao: cancelar)
                }
            } else {
                let faltam = proposta.pendencias(e)
                if !faltam.isEmpty {
                    Text("Escolha: \(faltam.joined(separator: ", ")).").font(.footnote).foregroundStyle(RumoCor.alerta)
                }
                HStack {
                    BotaoPilula(titulo: "Confirmar", icone: "checkmark", estilo: .verde, acao: confirmar)
                        .disabled(!faltam.isEmpty)
                        .opacity(faltam.isEmpty ? 1 : 0.5)
                    BotaoPilula(titulo: "Cancelar", estilo: .vidro, acao: cancelar)
                }
            }
        }
        .padding(16)
        .vidroClaro(24)
        .disabled(resolvida)
        .onAppear { valorTexto = proposta.valor.map { Dinheiro.campo($0) } ?? "" }
    }

    private var icone: String {
        switch proposta.tipo {
        case .previsao: return "calendar.badge.clock"
        case .recategorizar: return "tag"
        case .lancamento(.entrada): return "arrow.down.left"
        case .lancamento: return "arrow.up.right"
        }
    }

    @ViewBuilder
    private func camposLancamento(_ e: EstadoPessoal) -> some View {
        let direcao: Direcao = { if case .lancamento(let d) = proposta.tipo { return d }; if case .previsao(let d) = proposta.tipo { return d }; return .saida }()
        HStack {
            Text("Valor").font(.subheadline)
            Spacer()
            TextField("0,00", text: $valorTexto)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 140)
                .onChange(of: valorTexto) { _, n in proposta.valor = Dinheiro.ler(n) }
                .accessibilityLabel("Valor da proposta")
        }
        if let d = proposta.dia {
            DatePicker("Data", selection: Binding(get: { d.data }, set: { proposta.dia = DiaCivil($0) }), displayedComponents: .date)
                .font(.subheadline)
            Text(d.description).font(.caption).foregroundStyle(RumoCor.secundario)
        } else if !proposta.opcoesDia.isEmpty {
            Text("Qual data?").font(.subheadline)
            HStack {
                ForEach(proposta.opcoesDia, id: \.self) { op in
                    Button(op.description) { proposta.dia = op }.buttonStyle(.bordered)
                }
                Button("Outra") { proposta.dia = .hoje() }.buttonStyle(.bordered)
            }
            .font(.footnote)
        } else {
            Button("Escolher data") { proposta.dia = .hoje() }.font(.subheadline)
        }
        HStack {
            Text("Descrição").font(.subheadline)
            TextField("Descrição", text: $proposta.descricao).multilineTextAlignment(.trailing)
        }
        let contas = e.contas.filter { !$0.arquivada }
        linhaPicker("Conta") {
            Picker("Conta", selection: $proposta.contaID) {
                Text(isPrevisao ? "Nenhuma" : "Escolha").tag(UUID?.none)
                ForEach(contas) { Text($0.nome).tag(UUID?.some($0.id)) }
            }
        }
        if !isPrevisao {
            linhaPicker("Forma") {
                Picker("Forma", selection: $proposta.forma) {
                    Text("Escolha").tag(FormaPagamento?.none)
                    ForEach(FormaPagamento.allCases) { Text($0.nome).tag(FormaPagamento?.some($0)) }
                }
            }
        }
        let cats = e.categorias.filter { !$0.arquivada && $0.tipo == (direcao == .entrada ? .entrada : .gasto) }
        linhaPicker(proposta.categoriaSugerida ? "Categoria (sugestão)" : "Categoria") {
            Picker("Categoria", selection: Binding(
                get: { proposta.categoriaID }, set: { proposta.categoriaID = $0; proposta.categoriaSugerida = false })) {
                Text(isPrevisao ? "Nenhuma" : "Escolha").tag(UUID?.none)
                ForEach(cats) { Text($0.nome).tag(UUID?.some($0.id)) }
            }
        }
    }

    @ViewBuilder
    private func camposRecategorizar(_ e: EstadoPessoal) -> some View {
        if proposta.alvos.isEmpty {
            Text("Não achei gastos para mudar.").font(.subheadline)
        } else {
            Text("Vão mudar:").font(.subheadline)
            ForEach(proposta.alvos, id: \.self) { id in
                if let l = e.lancamentos.first(where: { $0.id == id }) {
                    Text("• \(l.dia.curto) · \(l.descricao.isEmpty ? "Gasto" : l.descricao) · \(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(l.valor)) · \(e.categoria(l.categoriaID)?.nome ?? "sem categoria")")
                        .font(.footnote)
                }
            }
        }
        linhaPicker("Nova categoria") {
            Picker("Nova categoria", selection: $proposta.categoriaID) {
                Text("Escolha").tag(UUID?.none)
                ForEach(e.categorias.filter { !$0.arquivada && $0.tipo == .gasto }) { Text($0.nome).tag(UUID?.some($0.id)) }
            }
        }
    }

    /// Fora de um Form o Picker mostra só o valor: o rótulo fica visível à esquerda.
    private func linhaPicker<P: View>(_ rotulo: String, @ViewBuilder _ picker: () -> P) -> some View {
        HStack {
            Text(rotulo).font(.subheadline)
            Spacer()
            picker().labelsHidden().pickerStyle(.menu).font(.subheadline)
        }
    }

    private var isPrevisao: Bool { if case .previsao = proposta.tipo { return true }; return false }

    /// Antes → depois, com os mesmos cálculos das telas.
    private func impacto(_ e: EstadoPessoal) -> String {
        if e.ocultarSaldo { return "Efeito: valores ocultos." }
        let v = proposta.valor ?? 0
        switch proposta.tipo {
        case .lancamento(let d):
            let antes = e.saldoTotal
            let depois = antes + (d == .entrada ? v : -v)
            return "Saldo nas contas: \(Dinheiro.texto(antes)) → \(Dinheiro.texto(depois))."
        case .previsao(let d):
            let hoje = DiaCivil.hoje()
            let antes = e.projecao(hoje: hoje).saldoFinal
            var copia = e
            if let dia = proposta.dia {
                copia.previsoes.append(Previsao(direcao: d, valor: v, dia: dia, descricao: proposta.descricao))
            }
            let depois = copia.projecao(hoje: hoje).saldoFinal
            return "Saldo de hoje não muda. Em 30 dias: \(Dinheiro.texto(antes)) → \(Dinheiro.texto(depois))."
        case .recategorizar:
            return "Só muda a categoria; valores e saldo ficam iguais."
        }
    }
}

private struct Balao: View {
    let texto: String
    let minha: Bool

    var body: some View {
        HStack {
            if minha { Spacer(minLength: 48) }
            Text(texto)
                .font(.body)
                .foregroundStyle(minha ? .white : RumoCor.texto)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background {
                    if minha { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(RumoCor.destaque) }
                }
                .modifier(VidroBalao(ativo: !minha))
            if !minha { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((minha ? "Você: " : "Assistente: ") + texto)
    }
}

private struct VidroBalao: ViewModifier {
    let ativo: Bool
    func body(content: Content) -> some View {
        if ativo { content.vidroClaro(22) } else { content }
    }
}

/// Faixa fosca atrás da caixa de texto, que se dissolve para cima.
private struct FaixaFosca: View {
    @Environment(\.accessibilityReduceTransparency) private var semTransparencia

    var body: some View {
        Group {
            if semTransparencia {
                RumoCor.fundo
            } else {
                Rectangle().fill(.ultraThinMaterial)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                 .init(color: .black, location: 0.35)],
                                         startPoint: .top, endPoint: .bottom))
            }
        }
    }
}
