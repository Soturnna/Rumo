import SwiftUI

/// Ajustes: família, cartões (fechamento e vencimento), faturas,
/// assistente e segurança.
struct SettingsView: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var lock: AppLock
    @EnvironmentObject private var navegacao: Navegacao
    @Environment(\.dismiss) private var fechar

    @AppStorage(SettingsKey.requireAuth) private var exigirFaceID = true
    @AppStorage(SettingsKey.agentModel) private var modelo = AgentModelChoice.automatic.rawValue

    @State private var editando: Familiar?
    @State private var confirmarApagar = false
    @State private var mensagem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .bottom) {
                    TituloDoisTons(linha1: "Ajustes", linha2: "Contas da Família")
                    BotaoIcone(icone: "xmark", rotulo: "Fechar") { fechar() }
                }

                if let mensagem {
                    Label(mensagem, systemImage: "checkmark.circle.fill")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.sucesso)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vidro(18)
                }

                grupo("Família") {
                    ForEach(Array(store.familiares.enumerated()), id: \.element.id) { i, pessoa in
                        if i > 0 { divisor }
                        Button { if !pessoa.ehTitular { editando = pessoa } } label: {
                            HStack(spacing: 12) {
                                Avatar(familiar: pessoa, tamanho: 30)
                                Text(pessoa.ehTitular ? "Eu (dona dos cartões)" : pessoa.nome)
                                    .font(Theme.fonte(.body))
                                Spacer()
                                if !pessoa.ehTitular { seta }
                            }
                            .linhaAjuste()
                        }
                        .buttonStyle(.plain)
                        .disabled(pessoa.ehTitular)
                        .accessibilityLabel(pessoa.ehTitular ? "Eu" : "Editar \(pessoa.nome)")
                    }
                    divisor
                    Button {
                        let usadas = Set(store.familiares.map(\.corHex))
                        let cor = Familiar.paleta.first { !usadas.contains($0) } ?? Familiar.paleta[0]
                        editando = Familiar(nome: "", corHex: cor)
                    } label: {
                        Label("Adicionar pessoa", systemImage: "plus")
                            .font(Theme.fonte(.body))
                            .foregroundStyle(Theme.roxoClaro)
                            .linhaAjuste()
                    }
                    .buttonStyle(.plain)
                }

                grupo("Cartões", rodape: "O vencimento decide em qual mês cada fatura aparece. Se ficar em automático, vale o que o banco ou o arquivo informar.") {
                    if store.cartoes.isEmpty {
                        Text("Os cartões aparecem aqui depois de importar uma fatura.")
                            .font(Theme.fonte(.subheadline)).foregroundStyle(Theme.textoSecundario)
                            .linhaAjuste()
                    }
                    ForEach(Array(store.cartoes.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { divisor }
                        EditorCartao(cartao: c)
                    }
                }

                grupo("Faturas", rodape: "Mande o arquivo OFX ou CSV do banco ou, se o banco não tiver, os prints da fatura. Mandar de novo o mesmo cartão e mês substitui a anterior, mantendo quem é dono de cada compra.") {
                    Button {
                        fechar()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { navegacao.mostrarImportar = true }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.badge.plus").foregroundStyle(Theme.roxo)
                            Text("Importar fatura").font(Theme.fonte(.body))
                            Spacer()
                            seta
                        }
                        .linhaAjuste()
                    }
                    .buttonStyle(.plain)
                }

                grupo("Aparência") {
                    HStack {
                        Text("Tamanho do texto").font(Theme.fonte(.body))
                        Spacer()
                        SeletorTamanhoLetra().tint(Theme.roxoClaro)
                    }
                    .linhaAjuste()
                }

                grupo("Assistente") {
                    NavigationLink { AjustesAssistenteView() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.roxo)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Modelo e voz").font(Theme.fonte(.body))
                                Text(resumoAssistente)
                                    .font(Theme.fonte(.caption))
                                    .foregroundStyle(Theme.textoSecundario)
                                    .lineLimit(1)
                            }
                            Spacer()
                            seta
                        }
                        .linhaAjuste()
                    }
                    .buttonStyle(.plain)
                }

                grupo("Segurança") {
                    Toggle("Pedir Face ID para abrir", isOn: Binding(
                        get: { exigirFaceID },
                        set: { novo in Task { if await lock.setRequireAuth(novo) { exigirFaceID = novo } } }))
                        .font(Theme.fonte(.body))
                        .tint(Theme.roxo)
                        .linhaAjuste()
                    divisor
                    Button { confirmarApagar = true } label: {
                        Text("Apagar todos os dados deste iPhone")
                            .font(Theme.fonte(.body))
                            .foregroundStyle(Theme.rosa)
                            .linhaAjuste()
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(Theme.texto)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editando) { pessoa in
            NavigationStack {
                EditorFamiliar(original: pessoa)
                    .environmentObject(store)
                    .tecladoComOK()
            }
            .presentationDetents([.large])
        }
        .alert("Apagar todos os dados?", isPresented: $confirmarApagar) {
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) { Task { await apagar() } }
        } message: {
            Text("As divisões, a família e as faturas importadas serão apagadas deste iPhone. Isso não pode ser desfeito.")
        }
    }

    private var divisor: some View {
        Divider().overlay(Color.white.opacity(0.08))
    }

    private var seta: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.textoSecundario)
    }

    private var resumoAssistente: String {
        let ia = GeminiClient.hasKey ? (AgentModelChoice(rawValue: modelo) ?? .automatic).label : "Só no iPhone"
        let voz = VozAssistente.escolhida?.name ?? "voz padrão"
        return "\(ia) · \(voz)"
    }

    private func grupo<C: View>(_ titulo: String, rodape: String? = nil, @ViewBuilder _ conteudo: () -> C) -> some View {
        GrupoAjustes(titulo: titulo, rodape: rodape, conteudo: conteudo)
    }

    private func apagar() async {
        guard await lock.authenticate(reason: "Apagar todos os dados") else { return }
        KeychainStore.delete(.geminiApiKey)
        await store.apagarTudo()
        mensagem = "Tudo apagado. O app voltou aos dados de exemplo."
    }
}

/// Grupo de ajustes: título pequeno, lista em vidro e um rodapé opcional.
struct GrupoAjustes<C: View>: View {
    var titulo: String
    var rodape: String?
    private let conteudo: C

    init(titulo: String, rodape: String? = nil, @ViewBuilder conteudo: () -> C) {
        self.titulo = titulo
        self.rodape = rodape
        self.conteudo = conteudo()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo)
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
                .textCase(.uppercase)
                .padding(.leading, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { conteudo }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vidro(22)
            if let rodape {
                Text(rodape)
                    .font(Theme.fonte(.footnote))
                    .foregroundStyle(Theme.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
    }
}

extension View {
    /// Linha de lista com altura mínima de toque.
    func linhaAjuste() -> some View {
        frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// Nome, cor, dia de fechamento e dia de vencimento de um cartão.
struct EditorCartao: View {
    @EnvironmentObject private var store: FamilyStore
    let cartao: Cartao
    @State private var config = CartaoConfig(apelido: "", corHex: "#1E1E1E", diaFechamento: nil)
    @State private var carregado = false

    private let cores = ["#6B3A9E", "#1E1E1E", "#1F5FA8", "#B23A3A", "#C7922B", "#2E7D5B"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                MiniCartao(cor: Color(hex: config.corHex), largura: 36)
                VStack(alignment: .leading, spacing: 1) {
                    TextField("Nome do cartão", text: $config.apelido)
                        .font(Theme.fonte(.body, peso: .semibold))
                        .submitLabel(.done)
                        .onSubmit(salvar)
                    Text("\(cartao.nomeBanco)\(cartao.final4.map { " · final \($0)" } ?? "")")
                        .font(Theme.fonte(.caption)).foregroundStyle(Theme.textoSecundario)
                }
            }
            .padding(.top, 12)

            HStack(spacing: 8) {
                ForEach(cores, id: \.self) { cor in
                    Button { config.corHex = cor; salvar() } label: {
                        Circle().fill(Color(hex: cor))
                            .frame(width: 26, height: 26)
                            .overlay(Circle().stroke(Color.white, lineWidth: config.corHex == cor ? 2.5 : 0.6))
                            .frame(width: 38, height: 38)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cor do cartão")
                    .accessibilityAddTraits(config.corHex == cor ? .isSelected : [])
                }
            }

            seletorDia("Fecha no dia", valor: $config.diaFechamento, doBanco: cartao.diaFechamentoBanco)
            seletorDia("Vence no dia", valor: $config.diaVencimento, doBanco: cartao.diaVencimentoBanco)
                .padding(.bottom, 6)
        }
        .onAppear {
            guard !carregado else { return }
            carregado = true
            config = store.config(cartao)
        }
        .onChange(of: config.diaFechamento) { _, _ in salvar() }
        .onChange(of: config.diaVencimento) { _, _ in salvar() }
    }

    /// "Vence no dia [Automático (10) ▾]".
    private func seletorDia(_ titulo: String, valor: Binding<Int?>, doBanco: Int?) -> some View {
        HStack {
            Text(titulo).font(Theme.fonte(.body))
            Spacer()
            Picker(titulo, selection: valor) {
                Text(doBanco.map { "Automático (\($0))" } ?? "Automático").tag(Int?.none)
                ForEach(1...31, id: \.self) { d in Text("\(d)").tag(Int?.some(d)) }
            }
            .pickerStyle(.menu)
            .tint(Theme.roxoClaro)
        }
        .frame(minHeight: 44)
    }

    private func salvar() { store.salvarConfig(config, para: cartao) }
}

/// Nome e cor de uma pessoa da família.
struct EditorFamiliar: View {
    @EnvironmentObject private var store: FamilyStore
    @Environment(\.dismiss) private var fechar
    let original: Familiar
    @State private var pessoa: Familiar
    @State private var aviso: String?
    @State private var confirmarTirar = false

    init(original: Familiar) {
        self.original = original
        _pessoa = State(initialValue: original)
    }

    private var ehNova: Bool { store.familiar(original.id) == nil }
    private var podeSalvar: Bool { !FamilyStore.limparNome(pessoa.nome).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    TituloDoisTons(linha1: ehNova ? "Nova pessoa" : pessoa.nome, linha2: "Família")
                    BotaoIcone(icone: "xmark", rotulo: "Cancelar") { fechar() }
                }
                HStack(spacing: 12) {
                    Avatar(familiar: Familiar(id: pessoa.id, nome: pessoa.nome.isEmpty ? "?" : pessoa.nome, corHex: pessoa.corHex), tamanho: 48)
                    TextField("Nome", text: $pessoa.nome)
                        .font(Theme.fonte(.body, peso: .semibold))
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(fecharTeclado)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .vidro(16)
                }
                Text("Cor")
                    .font(Theme.fonte(.footnote, peso: .semibold))
                    .foregroundStyle(Theme.textoSecundario)
                    .textCase(.uppercase)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                    ForEach(Familiar.paleta, id: \.self) { cor in
                        Button { pessoa.corHex = cor } label: {
                            Circle().fill(Color(hex: cor)).frame(width: 36, height: 36)
                                .overlay(Circle().stroke(Color.white, lineWidth: pessoa.corHex == cor ? 3 : 0.6))
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cor \(Familiar.paleta.firstIndex(of: cor).map { $0 + 1 } ?? 0)")
                        .accessibilityAddTraits(pessoa.corHex == cor ? .isSelected : [])
                    }
                }
                if let aviso {
                    Label(aviso, systemImage: "exclamationmark.triangle")
                        .font(Theme.fonte(.subheadline)).foregroundStyle(Theme.alertaTexto)
                }
                BotaoPrincipal(titulo: "Salvar", habilitado: podeSalvar) {
                    store.salvarFamiliar(pessoa)
                    fechar()
                }
                if !ehNova {
                    Button { confirmarTirar = true } label: {
                        Text("Tirar da família")
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .foregroundStyle(Theme.rosa)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(Theme.texto)
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Tirar \(original.nome) da família?", isPresented: $confirmarTirar, titleVisibility: .visible) {
            Button("Tirar da família", role: .destructive) {
                if store.removerFamiliar(original) { fechar() } else {
                    aviso = "\(original.nome) tem gastos. Troque o dono desses gastos antes de tirar."
                }
            }
        }
    }
}
