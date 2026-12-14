import SwiftUI

/// Lançamentos: busca, filtros em pílula, lista por dia, formulário de exemplo e Importar.
struct TelaLancamentos: View {
    let abrir: (AtalhoRumo) -> Void

    private enum Filtro: String, CaseIterable { case tudo = "Tudo", entradas = "Entradas", gastos = "Gastos", assinaturas = "Assinaturas" }

    @State private var busca = ""
    @State private var filtro: Filtro = .tudo
    @State private var mostrarFormulario = false

    var body: some View {
        TelaRolavel {
            CabecalhoRumo(titulo: "Lançamentos", subtitulo: Amostras.mesAtual) {
                BotaoRedondo(icone: "square.and.arrow.down", nome: "Importar fatura") { abrir(.importar) }
                BotaoRedondo(icone: "plus", nome: "Novo lançamento") { mostrarFormulario = true }
                    .desligado(!Amostras.ativas)
            }
            .padding(.top, RumoEspaco.p)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(RumoCor.secundario).accessibilityHidden(true)
                TextField("Buscar lançamentos", text: $busca)
                    .foregroundStyle(RumoCor.texto)
                    .submitLabel(.search)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .vidroClaro(26)
            .desligado(!Amostras.ativas)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filtro.allCases, id: \.self) { f in
                        PilulaFiltro(titulo: f.rawValue, selecionado: filtro == f) { filtro = f }
                    }
                }
                .padding(.vertical, 2)
            }
            .desligado(!Amostras.ativas)

            if Amostras.ativas {
                grupo("Hoje", itens: filtrar(Amostras.hoje))
                grupo("Ontem", itens: filtrar(Amostras.ontem))
            } else {
                EstadoVazioRumo(icone: "list.bullet.rectangle.portrait",
                                titulo: "Nenhum lançamento",
                                texto: "Os lançamentos manuais e a importação da fatura chegam nas próximas atualizações.")
            }
        }
        .sheet(isPresented: $mostrarFormulario) {
            ZStack {
                FundoRumo()
                FormularioExemplo(fechar: { mostrarFormulario = false })
            }
            .presentationDetents([.large])
        }
    }

    private func filtrar(_ itens: [Amostras.Lancamento]) -> [Amostras.Lancamento] {
        let porTipo: [Amostras.Lancamento]
        switch filtro {
        case .tudo: porTipo = itens
        case .entradas: porTipo = itens.filter { $0.tipo == .entrada }
        case .gastos: porTipo = itens.filter { $0.tipo != .entrada }
        case .assinaturas: porTipo = itens.filter { $0.tipo == .assinatura }
        }
        let termo = busca.trimmingCharacters(in: .whitespaces)
        guard !termo.isEmpty else { return porTipo }
        return porTipo.filter { $0.titulo.localizedCaseInsensitiveContains(termo) || $0.categoria.localizedCaseInsensitiveContains(termo) }
    }

    @ViewBuilder
    private func grupo(_ titulo: String, itens: [Amostras.Lancamento]) -> some View {
        if !itens.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(titulo).font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.secundario)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(itens.enumerated()), id: \.element.id) { i, l in
                        LinhaLancamento(item: l)
                        if i < itens.count - 1 {
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .vidroClaro(26)
            }
        }
    }
}

struct LinhaLancamento: View {
    let item: Amostras.Lancamento

    var body: some View {
        HStack(spacing: 12) {
            IconeLista(icone: item.icone,
                       cor: item.tipo == .entrada ? RumoCor.destaque : RumoCor.texto,
                       fundo: item.tipo == .entrada ? RumoCor.destaqueClaro : Color.white.opacity(0.85))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                Text("\(item.categoria) · \(item.hora)").font(.footnote).foregroundStyle(RumoCor.secundario)
            }
            Spacer(minLength: 8)
            Text(DinheiroDemo.texto(item.valor, sinal: true))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(item.valor > 0 ? RumoCor.destaque : RumoCor.texto)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

/// Formulário fictício: mostra os campos da Etapa 4, sem gravar nada.
struct FormularioExemplo: View {
    let fechar: () -> Void

    @State private var valor = "35,90"
    @State private var descricao = "Pix para a padaria"
    @State private var gasto = true
    @State private var categoria = "Alimentação"
    @State private var aviso: String?

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Novo lançamento", fechar: fechar)
            HStack { SeloExemplo(); Spacer() }

            HStack(spacing: 8) {
                PilulaFiltro(titulo: "Gasto", selecionado: gasto) { gasto = true }
                PilulaFiltro(titulo: "Entrada", selecionado: !gasto) { gasto = false }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Valor").font(.subheadline).foregroundStyle(RumoCor.secundario)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("R$").font(.title2.weight(.light)).foregroundStyle(RumoCor.apagado)
                    TextField("0,00", text: $valor)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 44, weight: .light).monospacedDigit())
                        .foregroundStyle(RumoCor.texto)
                }
            }
            .cartaoRumo()

            VStack(spacing: 0) {
                campo("Descrição", texto: $descricao)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Categoria", valor: categoria)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Conta", valor: "Conta corrente")
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Forma", valor: "Pix")
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Data", valor: "13/12/2026")
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)

            BotaoPilula(titulo: "Salvar", icone: "checkmark", estilo: .verde) {
                aviso = "Demonstração: nada foi salvo. Os lançamentos chegam na Etapa 4."
            }
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
    }

    private func campo(_ rotulo: String, texto: Binding<String>) -> some View {
        HStack {
            Text(rotulo).foregroundStyle(RumoCor.secundario)
            TextField(rotulo, text: texto)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(RumoCor.texto)
        }
        .frame(minHeight: 52)
    }

    private func linha(_ rotulo: String, valor: String) -> some View {
        HStack {
            Text(rotulo).foregroundStyle(RumoCor.secundario)
            Spacer()
            Text(valor).foregroundStyle(RumoCor.texto)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}
