import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

// MARK: - Importar

/// Importar a fatura do cartão por OFX ou CSV: lê no iPhone, mostra a prévia e só grava ao confirmar.
struct TelaImportar: View {
    let fechar: () -> Void
    @EnvironmentObject private var store: RumoStore

    @State private var cartaoID: UUID?
    @State private var escolhendoArquivo = false
    @State private var arquivo: FaturaArquivo?
    @State private var hashArquivo: String?
    @State private var previa: PreviaImportacao?
    @State private var selecionados: Set<UUID> = []
    @State private var erro: String?
    @State private var novoCartao = false
    @State private var confirmar = false
    @State private var loteParaDesfazer: LoteImportacao?
    @State private var aviso: String?
    @State private var prints: [PhotosPickerItem] = []
    @State private var lendoPrints = false
    @State private var dividaPorPrint = false

    private var e: EstadoPessoal { store.estado }
    private var cartao: Cartao? { e.cartao(cartaoID) }

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Importar", fechar: fechar)

            if e.cartoesAtivos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Cadastre o cartão primeiro").font(.headline).foregroundStyle(RumoCor.texto)
                    Text("A fatura entra num cartão, com o dia de fechamento e de vencimento dele.")
                        .font(.subheadline).foregroundStyle(RumoCor.secundario)
                    BotaoPilula(titulo: "Cadastrar cartão", icone: "plus", estilo: .verde) { novoCartao = true }
                }
                .cartaoRumo()
            } else {
                TituloSecaoRumo(titulo: "1. Cartão")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(e.cartoesAtivos) { c in
                            PilulaFiltro(titulo: c.apelido, selecionado: cartaoID == c.id) {
                                cartaoID = c.id
                                remontar(ciclo: nil)
                            }
                        }
                    }
                }

                TituloSecaoRumo(titulo: "2. Arquivo")
                Button { escolhendoArquivo = true } label: {
                    HStack(spacing: 12) {
                        IconeLista(icone: "doc.text")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(arquivo?.nomeArquivo ?? "Escolher arquivo da fatura").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text("OFX ou CSV exportado pelo app do banco").font(.footnote).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
                    }
                    .padding(14)
                    .vidroClaro(22)
                }
                .buttonStyle(.plain)
                .disabled(cartaoID == nil)

                PhotosPicker(selection: $prints, maxSelectionCount: LeitorPrints.limitePrints, matching: .images) {
                    HStack(spacing: 12) {
                        IconeLista(icone: "photo.on.rectangle")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Prints da fatura").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text("Para bancos que não exportam arquivo. Escolha na ordem, de cima para baixo.")
                                .font(.footnote).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .vidroClaro(22)
                }
                .buttonStyle(.plain)
                .disabled(cartaoID == nil || lendoPrints)

                if lendoPrints { ProgressView("Lendo os prints no iPhone…").tint(RumoCor.destaque) }

                Button { dividaPorPrint = true } label: {
                    HStack(spacing: 12) {
                        IconeLista(icone: "doc.text.viewfinder")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Print de uma dívida").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text("Preenche os campos para você conferir").font(.footnote).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .vidroClaro(22)
                }
                .buttonStyle(.plain)

                if let erro {
                    Label(erro, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(RumoCor.erro)
                }

                if let previa, let cartao {
                    secaoPrevia(previa, cartao: cartao)
                }

                lotes
            }
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
        .onAppear { if cartaoID == nil { cartaoID = e.cartoesAtivos.first?.id } }
        .sheet(isPresented: $escolhendoArquivo) {
            SeletorArquivo(tipos: SeletorArquivo.tiposFatura) { url in
                escolhendoArquivo = false
                if let url { abrir(.success(url)) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $novoCartao) { EditorCartao() }
        .sheet(isPresented: $dividaPorPrint) { LerDividaPorPrint() }
        .onChange(of: prints) { _, itens in if !itens.isEmpty { lerPrints(itens) } }
        .confirmationDialog("Importar \(selecionados.count) itens?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Importar") { gravar() }
        } message: {
            if let previa { Text("Total líquido: \(Dinheiro.texto(previa.liquido(selecionados))). Dá para desfazer esta importação depois.") }
        }
        .confirmationDialog("Desfazer esta importação?", isPresented: Binding(get: { loteParaDesfazer != nil },
                                                                              set: { if !$0 { loteParaDesfazer = nil } }),
                            titleVisibility: .visible) {
            Button("Desfazer", role: .destructive) {
                if let l = loteParaDesfazer { store.desfazerLote(l.id) }
                loteParaDesfazer = nil
            }
        } message: {
            Text("Só os itens trazidos por este arquivo saem. O que você lançou à mão fica.")
        }
    }

    private func opcaoFutura(icone: String, titulo: String, etapa: String) -> some View {
        HStack(spacing: 12) {
            IconeLista(icone: icone)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                Text("Chega na \(etapa)").font(.footnote).foregroundStyle(RumoCor.secundario)
            }
            Spacer()
        }
        .padding(14)
        .vidroClaro(22)
    }

    // MARK: Leitura

    private func abrir(_ resultado: Result<URL, Error>) {
        erro = nil
        guard case .success(let url) = resultado else { return }
        // O seletor entrega uma CÓPIA dentro do app; lemos e apagamos a cópia (o original fica onde estava).
        let liberado = url.startAccessingSecurityScopedResource()
        defer {
            if liberado { url.stopAccessingSecurityScopedResource() }
            try? FileManager.default.removeItem(at: url)
        }
        do {
            // Confere o tamanho ANTES de carregar o arquivo na memória.
            let tamanho = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard tamanho <= LeitorFatura.limiteBytes else {
                arquivo = nil
                self.erro = "Arquivo grande demais para uma fatura (mais de 5 MB). Exporte só o mês da fatura."
                return
            }
            let dados = try Data(contentsOf: url)
            let lido = try LeitorFatura.ler(dados, nomeArquivo: url.lastPathComponent)
            arquivo = lido
            hashArquivo = Importador.hash(dados)
            remontar(ciclo: nil)
        } catch {
            arquivo = nil
            previa = nil
            self.erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui ler este arquivo."
        }
    }

    /// Etapa 08: texto reconhecido no iPhone, prints sobrepostos juntados sem perder compras.
    /// As imagens e o texto bruto não são guardados.
    private func lerPrints(_ itens: [PhotosPickerItem]) {
        erro = nil
        lendoPrints = true
        Task {
            defer { lendoPrints = false; prints = [] }
            var textos: [[TrechoTexto]] = []
            var juntos = Data()
            for item in itens {
                guard let dados = try? await item.loadTransferable(type: Data.self) else { continue }
                juntos.append(dados)
                textos.append((try? await LeitorImagem.trechos(de: dados)) ?? [])
            }
            do {
                let lido = try LeitorPrints.fatura(prints: textos)
                arquivo = lido
                hashArquivo = Importador.hash(juntos)
                remontar(ciclo: nil)
            } catch {
                arquivo = nil
                previa = nil
                self.erro = (error as? LocalizedError)?.errorDescription ?? "Não encontrei compras nesses prints."
            }
        }
    }

    /// Recalcula a prévia (ao trocar cartão, ciclo ou arquivo). Nada é gravado aqui.
    private func remontar(ciclo: Competencia?) {
        guard let arquivo, let hashArquivo, let cartao else { previa = nil; return }
        let c = ciclo
            ?? arquivo.mesSugerido.flatMap { Competencia(texto: $0) }.map { Ciclo.cicloQueVenceEm($0, cartao: cartao) }
            ?? e.cicloAtual(cartao: cartao)
        let p = Importador.previa(arquivo, hashArquivo: hashArquivo, cartao: cartao, ciclo: c, estado: e)
        previa = p
        selecionados = Set(p.itens.filter(\.marcadoPorPadrao).map(\.id))
    }

    private func gravar() {
        guard let previa else { return }
        if store.confirmarImportacao(previa, selecionados: selecionados) {
            aviso = "Fatura importada: \(selecionados.count) itens."
            arquivo = nil
            hashArquivo = nil
            self.previa = nil
            selecionados = []
        }
    }

    // MARK: Prévia

    @ViewBuilder
    private func secaoPrevia(_ previa: PreviaImportacao, cartao: Cartao) -> some View {
        TituloSecaoRumo(titulo: "3. Conferir", detalhe: "\(previa.itens.count) linhas · \(previa.formato)")

        if previa.arquivoJaImportado {
            Label("Este arquivo já foi importado neste cartão. Nada vem marcado para não duplicar.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline).foregroundStyle(RumoCor.alerta)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(RumoCor.alertaFundo))
        }

        if let arquivo, arquivo.linhasRejeitadas > 0 {
            Label("\(arquivo.linhasRejeitadas) \(arquivo.linhasRejeitadas == 1 ? "linha" : "linhas") do arquivo sem data ou valor legível ficaram de fora. Confira no app do banco.",
                  systemImage: "exclamationmark.circle")
                .font(.footnote).foregroundStyle(RumoCor.alerta)
        }
        if let arquivo, arquivo.sinaisAmbiguos || arquivo.sinaisInvertidos {
            VStack(alignment: .leading, spacing: 6) {
                Text(arquivo.sinaisAmbiguos && !arquivo.sinaisInvertidos
                     ? "O arquivo mistura valores positivos e negativos. Confira: compras devem aparecer como gasto, estornos como crédito."
                     : "Este banco manda as compras com sinal negativo; o app inverteu para compras ficarem como gasto.")
                    .font(.footnote).foregroundStyle(RumoCor.texto)
                Button("Inverter os sinais") {
                    self.arquivo = arquivo.comSinaisTrocados()
                    remontar(ciclo: previa.cicloPorItem ? nil : previa.ciclo)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.destaque).frame(minHeight: 44)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(RumoCor.alertaFundo))
        }

        VStack(alignment: .leading, spacing: 8) {
            if previa.cicloPorItem {
                let faturas = Dictionary(grouping: previa.itens, by: \.ciclo).sorted { $0.key < $1.key }
                Text("Cada compra vai para a fatura da própria data:")
                    .font(.footnote).foregroundStyle(RumoCor.secundario)
                ForEach(faturas, id: \.key) { ciclo, itens in
                    Text("• fatura de \(ciclo.nome) (vence \(Ciclo.vencimento(ciclo, cartao: cartao).curto)): \(itens.count) itens")
                        .font(.footnote.weight(.medium)).foregroundStyle(RumoCor.texto)
                }
            } else {
                Picker("Fatura", selection: Binding(get: { previa.ciclo }, set: { remontar(ciclo: $0) })) {
                    ForEach(-3...2, id: \.self) { d in
                        let c = e.cicloAtual(cartao: cartao).deslocar(d)
                        Text("Fatura de \(c.nome) (vence \(Ciclo.vencimento(c, cartao: cartao).curto))").tag(c)
                    }
                }
                .pickerStyle(.menu)
                .tint(RumoCor.destaque)
            }
            HStack { Text("Compras"); Spacer(); Text(Dinheiro.texto(previa.totalCompras)).monospacedDigit() }
            HStack { Text("Estornos"); Spacer(); Text(Dinheiro.texto(-previa.totalEstornos)).monospacedDigit() }
            Divider()
            HStack {
                Text("Selecionado (\(selecionados.count))").fontWeight(.semibold)
                Spacer()
                Text(Dinheiro.texto(previa.liquido(selecionados))).fontWeight(.semibold).monospacedDigit()
            }
            if previa.formato == FaturaArquivo.Formato.prints.rawValue {
                Text("Confira a soma com o total da fatura no app do banco. Valores incertos aparecem para revisão.")
                    .font(.footnote).foregroundStyle(RumoCor.secundario)
            }
            if previa.liquido(selecionados) != previa.liquido {
                Text("Diferença para o arquivo inteiro: \(Dinheiro.texto(previa.liquido - previa.liquido(selecionados))). Confira os itens desmarcados.")
                    .font(.footnote).foregroundStyle(RumoCor.alerta)
            }
        }
        .font(.subheadline)
        .foregroundStyle(RumoCor.texto)
        .cartaoRumo(24)

        VStack(spacing: 0) {
            ForEach(previa.itens) { item in
                Button {
                    if selecionados.contains(item.id) { selecionados.remove(item.id) } else { selecionados.insert(item.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selecionados.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selecionados.contains(item.id) ? RumoCor.destaque : RumoCor.apagado)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.descricao + (item.rotuloParcela.map { " \($0)" } ?? ""))
                                .font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.texto).lineLimit(1)
                            Text(rotulo(item)).font(.caption).foregroundStyle(cor(item))
                        }
                        Spacer(minLength: 8)
                        Text(Dinheiro.texto(-item.valor, sinal: true))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(item.ehEstorno ? RumoCor.destaque : RumoCor.texto)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selecionados.contains(item.id) ? AccessibilityTraits.isSelected : AccessibilityTraits())
                if item.id != previa.itens.last?.id { Divider().overlay(RumoCor.bordaOpaca.opacity(0.6)) }
            }
        }
        .padding(.horizontal, 16)
        .vidroClaro(26)

        BotaoPilula(titulo: "Importar \(selecionados.count) itens", icone: "square.and.arrow.down", estilo: .verde) {
            confirmar = true
        }
        .disabled(selecionados.isEmpty)
    }

    private func rotulo(_ item: ItemPrevia) -> String {
        let base = item.dia.description + " · fatura de \(item.ciclo.curto)" + (item.ehEstorno ? " · estorno" : "")
        switch item.situacao {
        case .nova: return base
        case .possivelDuplicata(let motivo): return "\(base) · \(motivo)"
        case .arquivoRepetido: return "\(base) · arquivo já importado"
        }
    }

    private func cor(_ item: ItemPrevia) -> Color {
        item.situacao == .nova ? RumoCor.secundario : RumoCor.alerta
    }

    // MARK: Lotes anteriores

    @ViewBuilder
    private var lotes: some View {
        let ativos = e.lotes.filter { !$0.desfeito }.sorted { $0.importadoEm > $1.importadoEm }
        if !ativos.isEmpty {
            TituloSecaoRumo(titulo: "Importações anteriores")
            VStack(spacing: 0) {
                ForEach(ativos) { l in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(e.cartao(l.cartaoID)?.apelido ?? "Cartão") · fatura de \(l.ciclo.curto)")
                                .font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text("\(l.quantidade) itens · \(Dinheiro.texto(l.totalLiquido)) · \(l.formato)")
                                .font(.caption).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                        Button("Desfazer") { loteParaDesfazer = l }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RumoCor.erro)
                            .frame(minHeight: 44)
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 16)
            .vidroClaro(24)
        }
    }
}

// MARK: - Relatório

/// Relatório: sete seções, aviso de privacidade e Compartilhar inerte.
struct TelaRelatorio: View {
    let fechar: () -> Void
    @State private var aviso: String?

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Relatório", fechar: fechar)
            if Amostras.ativas {
                HStack { SeloExemplo(); Text("Dezembro de 2026 · corte 13/12").font(.subheadline).foregroundStyle(RumoCor.secundario); Spacer() }
            } else {
                Text("Sem dados para relatar ainda. Estas são as seções que o relatório vai ter.")
                    .font(.subheadline).foregroundStyle(RumoCor.secundario)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Amostras.secoesRelatorio.enumerated()), id: \.offset) { i, secao in
                    HStack(spacing: 12) {
                        Text("\(i + 1)")
                            .font(.footnote.weight(.bold).monospacedDigit())
                            .foregroundStyle(RumoCor.destaque)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(RumoCor.destaqueClaro))
                            .accessibilityHidden(true)
                        Text(secao).foregroundStyle(RumoCor.texto)
                        Spacer()
                        if Amostras.ativas {
                            Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.destaque)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                    if i < Amostras.secoesRelatorio.count - 1 {
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield").foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                    Text("Privacidade").font(.headline).foregroundStyle(RumoCor.texto)
                }
                Text("Nomes de pessoas, lojas e credores viram códigos (P01, C01, D01). Notas, prints e números de conta não entram. Depois de compartilhado, o arquivo sai do controle do app.")
                    .font(.subheadline).foregroundStyle(RumoCor.texto)
            }
            .cartaoRumo(24)

            if Amostras.ativas {
            VStack(alignment: .leading, spacing: 6) {
                Text("Prévia").font(.footnote).foregroundStyle(RumoCor.secundario)
                Text("# RUMO-MD/1 • 2026-12\n## Resumo do mês\nEntradas R$ 1.800,00 | Saídas R$ 130,00 …")
                    .font(.footnote.monospaced())
                    .foregroundStyle(RumoCor.texto)
            }
            .cartaoRumo(24)
            }

            BotaoPilula(titulo: "Compartilhar", icone: "square.and.arrow.up", estilo: .escuro) {
                aviso = "Demonstração: nada foi compartilhado. O relatório chega na Etapa 19."
            }
            .desligado(!Amostras.ativas)
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
    }
}

// MARK: - Ajustes

/// Ajustes: segurança, contas, cartões, categorias e versão.
struct TelaAjustes: View {
    let fechar: () -> Void
    @EnvironmentObject private var store: RumoStore
    @EnvironmentObject private var lock: AppLock
    @AppStorage(SettingsKey.requireAuth) private var exigirFaceID = true
    @State private var mostrarGaleria = false
    @State private var editarConta: Conta?
    @State private var novaConta = false
    @State private var editarCartao: Cartao?
    @State private var novoCartao = false
    @State private var categorias = false
    @State private var orcamento = false
    @State private var exportar = false
    @State private var restaurar = false

    private var e: EstadoPessoal { store.estado }

    private var versao: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        let c = info?["RumoCommit"] as? String ?? "local"
        return "Versão \(v) · build \(b) · \(String(c.prefix(7)))"
    }

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Ajustes", fechar: fechar)

            grupo("Segurança") {
                Toggle("Face ID ao abrir", isOn: Binding(get: { exigirFaceID }, set: { novo in
                    Task { _ = await lock.setRequireAuth(novo) }
                }))
                .frame(minHeight: 48)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                Toggle("Ocultar saldo", isOn: Binding(get: { e.ocultarSaldo }, set: { store.definirOcultarSaldo($0) }))
                    .frame(minHeight: 48)
            }
            Text("Desligar o Face ID pede o Face ID. Com ele ligado, o app pede de novo depois de 1 minuto fora.")
                .font(.footnote).foregroundStyle(RumoCor.secundario)

            grupo("Contas") {
                ForEach(e.contas) { c in
                    Button { editarConta = c } label: {
                        linha(c.nome + (c.arquivada ? " (arquivada)" : ""),
                              e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(e.saldo(conta: c.id)), icone: c.tipo.icone)
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                }
                Button { novaConta = true } label: { linha("Nova conta", "", icone: "plus") }.buttonStyle(.plain)
            }
            grupo("Cartões") {
                ForEach(e.cartoes) { c in
                    Button { editarCartao = c } label: {
                        linha(c.apelido + (c.arquivado ? " (arquivado)" : ""), "fecha \(c.diaFechamento) · vence \(c.diaVencimento)",
                              icone: "creditcard")
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                }
                Button { novoCartao = true } label: { linha("Novo cartão", "", icone: "plus") }.buttonStyle(.plain)
            }
            grupo("Organização") {
                Button { categorias = true } label: {
                    linha("Categorias", "\(e.categorias.filter { !$0.arquivada }.count)", icone: "tag")
                }
                .buttonStyle(.plain)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                Button { orcamento = true } label: {
                    linha("Orçamento do mês", e.orcamentoMensal.map { Dinheiro.texto($0) } ?? "sem orçamento", icone: "chart.bar")
                }
                .buttonStyle(.plain)
            }
            grupo("Cópia de segurança") {
                Button { exportar = true } label: { linha("Exportar cópia cifrada", "", icone: "lock.doc") }
                    .buttonStyle(.plain)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                Button { restaurar = true } label: { linha("Restaurar de uma cópia", "", icone: "arrow.counterclockwise") }
                    .buttonStyle(.plain)
            }
            Text("Os dados ficam só neste iPhone, fora do backup do iCloud. Se o iPhone for perdido ou a assinatura do app mudar, só uma cópia exportada devolve seus dados. Guarde o arquivo e a senha em lugares diferentes.")
                .font(.footnote).foregroundStyle(RumoCor.secundario)

            grupo("Assistente") {
                linha("Chave do Gemini", "desligado por enquanto", icone: "key")
            }
            .desligado()

            #if DEBUG
            grupo("Protótipo") {
                Button { mostrarGaleria = true } label: {
                    linha("Galeria de estados", "vazio, carregando, erro", icone: "square.grid.2x2")
                }
                .buttonStyle(.plain)
            }
            #endif

            Text(versao)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(RumoCor.secundario)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .tint(RumoCor.destaque)
        .sheet(item: $editarConta) { EditorConta(conta: $0) }
        .sheet(isPresented: $novaConta) { EditorConta() }
        .sheet(item: $editarCartao) { EditorCartao(cartao: $0) }
        .sheet(isPresented: $novoCartao) { EditorCartao() }
        .sheet(isPresented: $categorias) { ListaCategorias() }
        .sheet(isPresented: $orcamento) { EditorOrcamento(atual: e.orcamentoMensal) }
        .sheet(isPresented: $exportar) { ExportarCopia() }
        .sheet(isPresented: $restaurar) { RestaurarCopia() }
        .sheet(isPresented: $mostrarGaleria) {
            ZStack {
                FundoRumo()
                #if DEBUG
                GaleriaEstados(fechar: { mostrarGaleria = false })
                #endif
            }
        }
    }

    private func grupo<C: View>(_ titulo: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.secundario)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { conteudo() }
                .foregroundStyle(RumoCor.texto)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .vidroClaro(24)
        }
    }

    private func linha(_ rotulo: String, _ valor: String, icone: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icone).foregroundStyle(RumoCor.destaque).frame(width: 24).accessibilityHidden(true)
            Text(rotulo).foregroundStyle(RumoCor.texto)
            Spacer()
            Text(valor).foregroundStyle(RumoCor.secundario).monospacedDigit()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Lista de categorias: criar, renomear e arquivar (o histórico continua ligado).
struct ListaCategorias: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var editar: Categoria?
    @State private var nova = false

    var body: some View {
        NavigationStack {
            List {
                ForEach([Categoria.Tipo.gasto, .entrada], id: \.self) { tipo in
                    Section(tipo == .gasto ? "Gastos" : "Entradas") {
                        ForEach(store.estado.categorias.filter { $0.tipo == tipo }) { c in
                            Button { editar = c } label: {
                                Label(c.nome + (c.arquivada ? " (arquivada)" : ""), systemImage: c.icone)
                                    .foregroundStyle(c.arquivada ? RumoCor.apagado : RumoCor.texto)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Categorias")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
                ToolbarItem(placement: .primaryAction) { Button("Nova") { nova = true } }
            }
            .sheet(item: $editar) { EditorCategoria(categoria: $0) }
            .sheet(isPresented: $nova) { EditorCategoria() }
        }
        .tint(RumoCor.destaque)
    }
}

// MARK: - Galeria de estados (só em builds de depuração)

#if DEBUG

/// Vazio, carregando, erro e sucesso, para validar o visual de cada um.
struct GaleriaEstados: View {
    let fechar: () -> Void

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Estados", fechar: fechar)
            estado(icone: "tray", cor: RumoCor.secundario, fundo: .white.opacity(0.8),
                   titulo: "Nada por aqui ainda", texto: "Importe a fatura ou lance o primeiro gasto.", botao: "Lançar gasto")
            VStack(spacing: 12) {
                ProgressView().controlSize(.large).tint(RumoCor.destaque)
                Text("Lendo a fatura…").font(.subheadline).foregroundStyle(RumoCor.texto)
            }
            .frame(maxWidth: .infinity)
            .cartaoRumo()
            .accessibilityElement(children: .combine)
            estado(icone: "exclamationmark.triangle.fill", cor: RumoCor.erro, fundo: RumoCor.erroFundo,
                   titulo: "Não consegui ler o arquivo", texto: "Use o OFX ou o CSV exportado pelo banco.", botao: "Tentar de novo")
            estado(icone: "checkmark.circle.fill", cor: RumoCor.destaque, fundo: RumoCor.destaqueClaro,
                   titulo: "Fatura importada", texto: "3 compras, total de R$ 239,30.", botao: nil)
        }
    }

    private func estado(icone: String, cor: Color, fundo: Color, titulo: String, texto: String, botao: String?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icone)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(cor)
                .frame(width: 60, height: 60)
                .background(Circle().fill(fundo))
                .accessibilityHidden(true)
            Text(titulo).font(.headline).foregroundStyle(RumoCor.texto).multilineTextAlignment(.center)
            Text(texto).font(.subheadline).foregroundStyle(RumoCor.secundario).multilineTextAlignment(.center)
            if let botao {
                BotaoPilula(titulo: botao, estilo: .escuro) {}
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .cartaoRumo()
    }
}
#endif

// MARK: - Seletor de arquivos (cópia)

/// Seletor nativo do iOS em modo "cópia": o arquivo vem para uma pasta temporária do app.
/// Funciona com arquivos do iCloud, OneDrive, Drive e Downloads, que nem sempre abrem "no lugar".
struct SeletorArquivo: UIViewControllerRepresentable {
    static let tiposFatura: [UTType] = {
        var t: [UTType] = [.commaSeparatedText, .plainText, .text, .data, .item]
        for ext in ["ofx", "OFX", "qfx"] {
            if let u = UTType(filenameExtension: ext) { t.insert(u, at: 0) }
        }
        for id in ["br.com.soturnna.rumo.ofx", "com.intuit.ofx", "com.microsoft.money.ofx"] {
            if let u = UTType(id) { t.insert(u, at: 0) }
        }
        return t
    }()

    let tipos: [UTType]
    let aoTerminar: (URL?) -> Void

    func makeCoordinator() -> Coordenador { Coordenador(aoTerminar: aoTerminar) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: tipos, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordenador: NSObject, UIDocumentPickerDelegate {
        let aoTerminar: (URL?) -> Void
        init(aoTerminar: @escaping (URL?) -> Void) { self.aoTerminar = aoTerminar }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            aoTerminar(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            aoTerminar(nil)
        }
    }
}
