import SwiftUI
import PhotosUI

/// Etapa 12: lê o print de um empréstimo no iPhone (Vision) e propõe os campos.
/// Cada campo mostra de onde veio e o grau de confiança; nada é gravado sem revisão.
struct LerDividaPorPrint: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar

    @State private var item: PhotosPickerItem?
    @State private var lendo = false
    @State private var rascunho: RascunhoDivida?
    @State private var erro: String?
    @State private var restantesEscolha: Int?
    @State private var tipo: Divida.Tipo = .financeira
    @State private var atualizarID: UUID?
    @State private var revisar: Divida?

    var body: some View {
        NavigationStack {
            ZStack {
                FundoRumo()
                TelaRolavel {
                    PhotosPicker(selection: $item, matching: .images) {
                        HStack(spacing: 12) {
                            IconeLista(icone: "doc.text.viewfinder")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rascunho == nil ? "Escolher print" : "Escolher outro print")
                                    .font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                                Text("Tela do empréstimo ou do contrato. Lido no iPhone, sem internet.")
                                    .font(.footnote).foregroundStyle(RumoCor.secundario)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .vidroClaro(22)
                    }
                    .buttonStyle(.plain)

                    if lendo { ProgressView("Lendo o print…").tint(RumoCor.destaque) }
                    if let erro {
                        Label(erro, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(RumoCor.erro)
                    }
                    if let r = rascunho { revisao(r) }
                }
            }
            .navigationTitle("Dívida por print")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(RumoCor.destaque)
        .onChange(of: item) { _, novo in if let novo { ler(novo) } }
        .sheet(item: $revisar) { d in
            if let id = atualizarID, let existente = store.estado.divida(id) {
                // Atualizar: mantém id, histórico e o que o print não trouxe.
                EditorDivida(divida: mesclar(existente, com: d))
            } else {
                EditorDivida(rascunho: d)
            }
        }
    }

    private func ler(_ item: PhotosPickerItem) {
        lendo = true
        erro = nil
        rascunho = nil
        Task {
            defer { lendo = false }
            guard let dados = try? await item.loadTransferable(type: Data.self) else {
                erro = "Não consegui abrir a imagem."
                return
            }
            let trechos = (try? await LeitorImagem.trechos(de: dados)) ?? []
            // Imagem e texto bruto ficam só aqui e somem ao fechar.
            let linhas = LeitorPrints.agrupar(trechos).map(\.texto)
            let r = LeitorDivida.ler(linhas: linhas)
            if r.vazio {
                erro = "Não encontrei valores de dívida nesse print."
            } else {
                rascunho = r
                restantesEscolha = nil
            }
            self.item = nil
        }
    }

    @ViewBuilder
    private func revisao(_ r: RascunhoDivida) -> some View {
        TituloSecaoRumo(titulo: "O que encontrei", detalhe: "confira cada campo")
        VStack(spacing: 0) {
            campo("Credor", r.credor?.valor, r.credor?.confianca, r.credor?.origem)
            campo("Saldo devedor", r.saldo.map { Dinheiro.texto($0.valor) }, r.saldo?.confianca, r.saldo?.origem)
            if let q = r.valorQuitacao {
                campo("Valor para quitar hoje", Dinheiro.texto(q.valor), q.confianca,
                      "\(q.origem) — não é o saldo: pode incluir desconto de juros")
            }
            campo("Valor original", r.original.map { Dinheiro.texto($0.valor) }, r.original?.confianca, r.original?.origem)
            campo("Parcela", r.parcela.map { Dinheiro.texto($0.valor) }, r.parcela?.confianca, r.parcela?.origem)
            campo("Parcelas restantes", r.parcelasRestantes.map { String($0.valor) }, r.parcelasRestantes?.confianca,
                  r.parcelasRestantes?.origem)
            campo("Próximo vencimento", r.proximoVencimento?.valor.description, r.proximoVencimento?.confianca,
                  r.proximoVencimento?.origem)
            campo("Juros ao mês", r.taxaMensal?.valor.texto, r.taxaMensal?.confianca, r.taxaMensal?.origem)
        }
        .padding(.horizontal, 16)
        .vidroClaro(24)

        if let anual = r.avisoTaxaAnual, r.taxaMensal == nil {
            Label("Achei só taxa anual ou CET (\(anual)). Não converto para mensal: informe a taxa ao mês se souber.",
                  systemImage: "info.circle")
                .font(.footnote).foregroundStyle(RumoCor.alerta)
        }

        if let amb = r.parcelaAmbigua {
            VStack(alignment: .leading, spacing: 8) {
                Text("O print diz \"\(amb.atual) de \(amb.total)\". Quantas parcelas faltam pagar?")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(RumoCor.texto)
                HStack(spacing: 8) {
                    PilulaFiltro(titulo: "\(amb.total - amb.atual + 1) (a \(amb.atual)ª ainda não foi paga)",
                                 selecionado: restantesEscolha == amb.total - amb.atual + 1) {
                        restantesEscolha = amb.total - amb.atual + 1
                    }
                    PilulaFiltro(titulo: "\(amb.total - amb.atual) (já paguei a \(amb.atual)ª)",
                                 selecionado: restantesEscolha == amb.total - amb.atual) {
                        restantesEscolha = amb.total - amb.atual
                    }
                }
            }
            .cartaoRumo(24)
        }

        VStack(alignment: .leading, spacing: 8) {
            Picker("Tipo", selection: $tipo) {
                ForEach(Divida.Tipo.allCases) { Text($0.nome).tag($0) }
            }
            .pickerStyle(.segmented)
            let parecidas = possiveisDuplicatas(r)
            if !parecidas.isEmpty {
                Label("Parece com uma dívida já cadastrada. Escolha atualizar para não duplicar.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(RumoCor.alerta)
            }
            Picker("Gravar como", selection: $atualizarID) {
                Text("Nova dívida").tag(UUID?.none)
                ForEach(store.estado.dividas) { d in Text("Atualizar \(d.credor)").tag(Optional(d.id)) }
            }
        }
        .cartaoRumo(24)

        BotaoPilula(titulo: "Revisar e salvar", icone: "checkmark", estilo: .verde) {
            revisar = montar(r)
        }
        .disabled(r.parcelaAmbigua != nil && restantesEscolha == nil)
    }

    private func campo(_ rotulo: String, _ valor: String?, _ c: RascunhoDivida.Confianca?, _ origem: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(rotulo).foregroundStyle(RumoCor.secundario)
                Spacer()
                Text(valor ?? "não encontrado").fontWeight(.medium)
                    .foregroundStyle(valor == nil ? RumoCor.apagado : RumoCor.texto)
            }
            if let origem, let c {
                Text("\(c == .alta ? "Confiança alta" : c == .media ? "Confiança média" : "Confira") · \"\(origem)\"")
                    .font(.caption).foregroundStyle(c == .alta ? RumoCor.secundario : RumoCor.alerta)
                    .lineLimit(2)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func possiveisDuplicatas(_ r: RascunhoDivida) -> [Divida] {
        store.estado.dividas.filter { d in
            let mesmoNome = r.credor.map { TextMatch.chave($0.valor) == TextMatch.chave(d.credor) } ?? false
            let mesmaParcela = r.parcela.map { $0.valor == d.parcela } ?? false
            return mesmoNome || mesmaParcela
        }
    }

    private func montar(_ r: RascunhoDivida) -> Divida {
        var d = Divida(credor: r.credor?.valor ?? "", tipo: tipo, saldoBase: r.saldo?.valor ?? 0, dataBase: .hoje())
        d.valorOriginal = r.original?.valor
        d.parcela = r.parcela?.valor
        d.parcelasRestantes = restantesEscolha ?? r.parcelasRestantes?.valor
        if let v = r.proximoVencimento?.valor {
            d.primeiroVencimento = v
            d.diaVencimento = v.dia
        }
        d.taxa = r.taxaMensal?.valor
        return d
    }

    /// Atualiza só o que o print trouxe; o resto (id, nota, histórico) fica.
    private func mesclar(_ existente: Divida, com novo: Divida) -> Divida {
        var d = existente
        if novo.saldoBase > 0 { d.saldoBase = novo.saldoBase; d.dataBase = novo.dataBase }
        if let v = novo.valorOriginal { d.valorOriginal = v }
        if let v = novo.parcela { d.parcela = v }
        if let v = novo.parcelasRestantes { d.parcelasRestantes = v }
        if let v = novo.primeiroVencimento { d.primeiroVencimento = v; d.diaVencimento = novo.diaVencimento }
        if let v = novo.taxa { d.taxa = v }
        return d
    }
}
