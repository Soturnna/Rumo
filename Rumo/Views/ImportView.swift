import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Importar a fatura de um cartão: arquivo OFX/CSV ou prints da tela do banco
/// (para bancos sem exportação, como o Inter). Importar de novo para o mesmo
/// cartão e mês SUBSTITUI a fatura anterior.
struct ImportView: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao
    @Environment(\.dismiss) private var fechar

    @State private var escolhendo = false
    @State private var arquivo: FaturaArquivo?
    @State private var erro: String?
    @State private var cartaoID: String = ImportView.novo
    @State private var nomeNovo = ""
    @State private var mes: String = BillCycle.mesAtual(diaFechamento: nil)
    @State private var verTodas = false
    @State private var escolhendoPrints = false
    @State private var printsEscolhidos: [PhotosPickerItem] = []
    @State private var lendo: String?
    @FocusState private var editandoNome: Bool

    private static let novo = "__novo__"
    private static let tipos: [UTType] = [
        UTType(filenameExtension: "ofx") ?? .data,
        .commaSeparatedText, .plainText, .text
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Importar fatura")
                        .font(Theme.fonte(.title2, peso: .bold))
                        .foregroundStyle(Theme.texto)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    BotaoIcone(icone: "xmark", rotulo: "Fechar") { fechar() }
                }

                if let lendo {
                    HStack(spacing: 12) {
                        ProgressView().tint(Theme.roxoClaro)
                        Text(lendo).font(Theme.fonte(.subheadline))
                    }
                    .foregroundStyle(Theme.texto)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vidro(22)
                } else if let arquivo {
                    linhaArquivo(arquivo)
                    escolhaCartao
                    escolhaMes
                    if let aviso = avisoSubstituicao { avisoView(aviso) }
                    previa(arquivo)
                    BotaoPrincipal(titulo: tituloBotao(arquivo)) { importar(arquivo) }
                        .padding(.top, 4)
                } else {
                    vazio
                }

                if let erro {
                    Label(erro, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.fonte(.subheadline, peso: .medium))
                        .foregroundStyle(Theme.alertaTexto)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .background { LiquidBackground().overlay(Color.black.opacity(0.25)) }
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(isPresented: $escolhendo, allowedContentTypes: Self.tipos) { resultado in
            switch resultado {
            case .success(let url): abrir(url)
            case .failure: erro = "Não consegui abrir o arquivo."
            }
        }
        .photosPicker(isPresented: $escolhendoPrints, selection: $printsEscolhidos,
                      maxSelectionCount: LeitorPrints.limitePrints, selectionBehavior: .ordered, matching: .images)
        .onChange(of: printsEscolhidos) { _, itens in
            guard !itens.isEmpty else { return }
            printsEscolhidos = []
            Task { await lerPrints(itens) }
        }
        .onAppear {
            if let url = navegacao.arquivoRecebido {
                navegacao.arquivoRecebido = nil
                abrir(url)
            } else if !navegacao.printsRecebidos.isEmpty {
                let itens = navegacao.printsRecebidos
                navegacao.printsRecebidos = []
                Task { await lerPrints(itens) }
            }
        }
    }

    // MARK: Partes

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "doc.badge.arrow.up")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Theme.roxoClaro)
            Text("Escolha a fatura")
                .font(Theme.fonte(.headline, peso: .semibold))
            Text("Se o app do banco exporta a fatura em OFX ou CSV, use o arquivo. Se não exporta (como o Inter), tire prints da lista de compras da fatura, de cima para baixo, e escolha os prints na mesma ordem.")
                .font(Theme.fonte(.subheadline))
                .foregroundStyle(Theme.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
            BotaoPrincipal(titulo: "Escolher arquivo", icone: "folder") { escolhendo = true }
            BotaoVidro(titulo: "Escolher prints", icone: "photo.on.rectangle") { escolhendoPrints = true }
        }
        .foregroundStyle(Theme.texto)
        .padding(18)
        .vidro(24)
    }

    private func linhaArquivo(_ a: FaturaArquivo) -> some View {
        HStack(spacing: 12) {
            Text(a.formato.rawValue)
                .font(Theme.fonte(.caption2, peso: .heavy))
                .foregroundStyle(Theme.azul)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.azul.opacity(0.16)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.azul.opacity(0.5), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(a.nomeArquivo).font(Theme.fonte(.subheadline, peso: .semibold)).lineLimit(1).truncationMode(.middle)
                Text("\(a.compras.count) \(a.compras.count == 1 ? "compra" : "compras") · \(Fmt.reais(a.totalCentavos))")
                    .font(Theme.fonte(.footnote))
                    .foregroundStyle(Theme.textoSecundario)
            }
            Spacer(minLength: 8)
            Button("Trocar") { if a.formato == .prints { escolhendoPrints = true } else { escolhendo = true } }
                .font(Theme.fonte(.subheadline, peso: .semibold))
                .foregroundStyle(Theme.roxoClaro)
                .frame(minHeight: 44)
        }
        .foregroundStyle(Theme.texto)
        .padding(14)
        .vidro(22)
    }

    private var escolhaCartao: some View {
        VStack(alignment: .leading, spacing: 8) {
            rotulo("Cartão")
            Segmentos(opcoes: store.cartoes.map { (id: $0.id, titulo: store.config($0).apelido) } + [(id: Self.novo, titulo: "+ Novo")],
                      selecao: $cartaoID)
            if cartaoID == Self.novo {
                TextField("", text: $nomeNovo, prompt: Text("Nome do cartão (ex.: Nubank)").foregroundStyle(Theme.textoSecundario))
                    .font(Theme.fonte(.body))
                    .foregroundStyle(Theme.texto)
                    .focused($editandoNome)
                    .submitLabel(.done)
                    .onSubmit { editandoNome = false }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .vidro(20)
            }
        }
    }

    private var escolhaMes: some View {
        VStack(alignment: .leading, spacing: 8) {
            rotulo("Fatura que vence em")
            HStack(spacing: 8) {
                ForEach([-1, 0, 1], id: \.self) { d in
                    let m = BillCycle.deslocar(base, por: d)
                    let ativo = m == mes
                    Button { withAnimation(.snappy) { mes = m } } label: {
                        Text(BillCycle.nome(m).capitalized)
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(ativo ? Theme.principalTexto : Theme.texto)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(ativo ? Theme.principalFundo : Color.clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .vidroBotao(22)
                    .accessibilityAddTraits(ativo ? .isSelected : [])
                }
            }
            Text(arquivo?.formato == .prints ? "Detectado pelos prints. Você pode trocar." : "Detectado pelo arquivo. Você pode trocar.")
                .font(Theme.fonte(.caption))
                .foregroundStyle(Theme.textoSecundario)
        }
    }

    private func avisoView(_ texto: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
            Text(texto).fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.fonte(.footnote, peso: .medium))
        .foregroundStyle(Theme.alertaTexto)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.alerta.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.alerta.opacity(0.4), lineWidth: 1))
    }

    private func previa(_ a: FaturaArquivo) -> some View {
        let mostrar = verTodas ? a.compras : Array(a.compras.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            rotulo(a.formato == .prints ? "Confira as compras lidas" : "Prévia")
            if a.formato == .prints {
                Text("Compare o total \(Fmt.reais(a.totalCentavos)) com o do app do banco. Se algo foi lido errado, tire no X.")
                    .font(Theme.fonte(.caption))
                    .foregroundStyle(Theme.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(Array(mostrar.enumerated()), id: \.offset) { i, c in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.descricao).font(Theme.fonte(.subheadline)).lineLimit(1)
                            Text([Fmt.data(c.data), c.parcela.map { "parcela \($0) de \(c.totalParcelas ?? $0)" }].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.fonte(.caption))
                                .foregroundStyle(Theme.textoSecundario)
                        }
                        Spacer(minLength: 8)
                        Text(c.valorCentavos < 0 ? "−\(Fmt.reais(-c.valorCentavos))" : Fmt.reais(c.valorCentavos))
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .foregroundStyle(c.valorCentavos < 0 ? Theme.sucesso : Theme.texto)
                        if a.formato == .prints {
                            Button { remover(indice: i) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Theme.textoSecundario)
                                    .frame(width: 36, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tirar \(c.descricao)")
                        }
                    }
                    .padding(.vertical, 10)
                    if i < mostrar.count - 1 { Divider().overlay(Color.white.opacity(0.08)) }
                }
                if a.compras.count > 3 {
                    Divider().overlay(Color.white.opacity(0.08))
                    Button(verTodas ? "Mostrar menos" : "Ver todas as \(a.compras.count)") { withAnimation { verTodas.toggle() } }
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.roxoClaro)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .foregroundStyle(Theme.texto)
            .padding(.horizontal, 14)
            .vidro(20)
        }
    }

    private func rotulo(_ t: String) -> some View {
        Text(t).font(Theme.fonte(.footnote, peso: .semibold)).foregroundStyle(Theme.textoSecundario)
    }

    // MARK: Regras da tela

    /// Os três meses oferecidos ficam em volta do mês sugerido pelo arquivo.
    private var base: String { arquivo?.mesSugerido ?? BillCycle.mesAtual(diaFechamento: nil) }

    private var avisoSubstituicao: String? {
        guard cartaoID != Self.novo, let cartao = store.cartao(cartaoID) else { return nil }
        let nomeCartao = store.config(cartao).apelido
        let existentes = store.financas.lancamentos.filter { $0.cartaoID == cartaoID && $0.mesFatura == mes }.count
        guard existentes > 0 else { return nil }
        var texto = "Substitui a fatura de \(BillCycle.nome(mes)) do \(nomeCartao)"
        if let antes = store.importacao(cartaoID: cartaoID, mes: mes) {
            texto += ", importada \(Fmt.quando(antes.importadoEm))"
        }
        texto += " (\(existentes) \(existentes == 1 ? "compra" : "compras")). Quem paga cada compra é mantido quando a compra continua no arquivo."
        return texto
    }

    private func tituloBotao(_ a: FaturaArquivo) -> String {
        avisoSubstituicao != nil ? "Substituir fatura de \(BillCycle.nome(mes))" : "Importar \(a.compras.count) \(a.compras.count == 1 ? "compra" : "compras")"
    }

    private func abrir(_ url: URL) {
        erro = nil
        let acesso = url.startAccessingSecurityScopedResource()
        defer { if acesso { url.stopAccessingSecurityScopedResource() } }
        do {
            let tamanho = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard tamanho <= LeitorFatura.limiteBytes else { erro = "Arquivo grande demais para uma fatura."; return }
            let dados = try Data(contentsOf: url)
            let lido = try LeitorFatura.ler(dados, nomeArquivo: url.lastPathComponent)
            arquivo = lido
            verTodas = false
            mes = lido.mesSugerido ?? BillCycle.mesAtual(diaFechamento: nil)
            sugerirCartao(lido, banco: url.lastPathComponent.lowercased().contains("nubank") ? "Nubank" : nil)
        } catch let e as ErroArquivo {
            arquivo = nil
            erro = e.errorDescription
        } catch {
            arquivo = nil
            erro = "Não consegui ler o arquivo."
        }
    }

    /// Cartão: o de mesmo final; senão, o do mesmo banco; senão, o único; senão, um novo.
    private func sugerirCartao(_ lido: FaturaArquivo, banco: String?) {
        let banco = lido.bancoSugerido ?? banco
        func doBanco(_ c: Cartao) -> Bool {
            guard let banco else { return false }
            let b = TextMatch.dobrar(banco)
            return TextMatch.dobrar(store.config(c).apelido).contains(b) || TextMatch.dobrar(c.nomeBanco).contains(b)
        }
        if let f = lido.final4, let c = store.cartoes.first(where: { $0.final4 == f }) {
            cartaoID = c.id
        } else if let c = store.cartoes.first(where: doBanco) {
            cartaoID = c.id
        } else if banco != nil {
            cartaoID = Self.novo
        } else if store.cartoes.count == 1, let c = store.cartoes.first {
            cartaoID = c.id
        } else {
            cartaoID = store.cartoes.first?.id ?? Self.novo
        }
        if cartaoID == Self.novo, nomeNovo.isEmpty, let banco { nomeNovo = banco }
    }

    /// Lê os prints no próprio iPhone e monta a fatura para conferir.
    private func lerPrints(_ itens: [PhotosPickerItem]) async {
        erro = nil
        arquivo = nil
        var prints: [[TrechoTexto]] = []
        for (i, item) in itens.prefix(LeitorPrints.limitePrints).enumerated() {
            lendo = "Lendo o print \(i + 1) de \(min(itens.count, LeitorPrints.limitePrints))…"
            guard let dados = try? await item.loadTransferable(type: Data.self),
                  let trechos = try? await LeitorImagem.trechos(de: dados) else { continue }
            prints.append(trechos)
        }
        lendo = nil
        do {
            let lido = try LeitorPrints.fatura(prints: prints)
            arquivo = lido
            verTodas = true
            mes = lido.mesSugerido ?? BillCycle.mesAtual(diaFechamento: nil)
            sugerirCartao(lido, banco: nil)
        } catch let e as ErroArquivo {
            erro = e.errorDescription
        } catch {
            erro = "Não consegui ler os prints."
        }
    }

    private func remover(indice: Int) {
        guard var a = arquivo, a.compras.indices.contains(indice) else { return }
        a.compras.remove(at: indice)
        arquivo = a.compras.isEmpty ? nil : a
    }

    private func importar(_ a: FaturaArquivo) {
        fecharTeclado()
        guard let r = store.importar(a, cartaoID: cartaoID == Self.novo ? nil : cartaoID,
                                     nomeNovoCartao: nomeNovo, mes: mes) else {
            erro = "Não consegui importar esta fatura."
            return
        }
        navegacao.abrirGastos(cartaoID: r.cartaoID)
        fechar()
    }
}
