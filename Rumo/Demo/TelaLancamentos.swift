import SwiftUI

/// Lançamentos: cartões no topo, busca, filtros, lista por dia (caixa e cartão) e agenda.
struct TelaLancamentos: View {
    let abrir: (AtalhoRumo) -> Void

    @EnvironmentObject private var store: RumoStore

    private enum Filtro: String, CaseIterable { case tudo = "Tudo", entradas = "Entradas", gastos = "Gastos", cartao = "Cartão", agenda = "Agenda" }

    enum Folha: Identifiable {
        case lancamento(Lancamento), novo(Direcao), transferencia, compra(UUID), editarCompra(CompraCartao),
             agendar, previsao(Previsao), cartao(Cartao), novoCartao, conta
        var id: String {
            switch self {
            case .lancamento(let l): return "l\(l.id)"
            case .novo(let d): return "n\(d.rawValue)"
            case .transferencia: return "t"
            case .compra(let c): return "c\(c)"
            case .editarCompra(let c): return "e\(c.id)"
            case .agendar: return "a"
            case .previsao(let p): return "p\(p.id)"
            case .cartao(let c): return "k\(c.id)"
            case .novoCartao: return "nk"
            case .conta: return "conta"
            }
        }
    }

    @State private var busca = ""
    @State private var filtro: Filtro = .tudo
    @State private var folha: Folha?

    private var e: EstadoPessoal { store.estado }

    var body: some View {
        TelaRolavel {
            CabecalhoRumo(titulo: "Lançamentos", subtitulo: Amostras.mesAtual) {
                BotaoRedondo(icone: "square.and.arrow.down", nome: "Importar fatura") { abrir(.importar) }
                Menu {
                    Button { folha = .novo(.saida) } label: { Label("Gasto", systemImage: "arrow.up.right") }
                    Button { folha = .novo(.entrada) } label: { Label("Entrada", systemImage: "arrow.down.left") }
                    Button { folha = .transferencia } label: { Label("Transferência entre contas", systemImage: "arrow.left.arrow.right") }
                    if let c = e.cartoesAtivos.first {
                        Button { folha = .compra(c.id) } label: { Label("Compra no cartão", systemImage: "creditcard") }
                    }
                    Button { folha = .agendar } label: { Label("Agendar compromisso", systemImage: "calendar.badge.plus") }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(RumoCor.texto)
                        .frame(width: 48, height: 48)
                        .vidroClaro(24)
                }
                .accessibilityLabel("Novo")
                .disabled(e.contasAtivas.isEmpty)
            }
            .padding(.top, RumoEspaco.p)

            if e.contasAtivas.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Cadastre uma conta primeiro").font(.headline).foregroundStyle(RumoCor.texto)
                    Text("Os lançamentos sempre saem ou entram numa conta.").font(.subheadline).foregroundStyle(RumoCor.secundario)
                    BotaoPilula(titulo: "Cadastrar conta", icone: "plus", estilo: .verde) { folha = .conta }
                }
                .cartaoRumo()
            } else {
                cartoes
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(RumoCor.secundario).accessibilityHidden(true)
                    TextField("Buscar", text: $busca)
                        .foregroundStyle(RumoCor.texto)
                        .submitLabel(.search)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .vidroClaro(26)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filtro.allCases, id: \.self) { f in
                            PilulaFiltro(titulo: f.rawValue, selecionado: filtro == f) { filtro = f }
                        }
                    }
                    .padding(.vertical, 2)
                }
                lista
            }
        }
        .sheet(item: $folha) { f in
            switch f {
            case .lancamento(let l): EditorLancamento(lancamento: l)
            case .novo(let d): EditorLancamento(direcao: d, contaPadrao: e.contasAtivas.first?.id)
            case .transferencia: EditorTransferencia()
            case .compra(let id):
                EditorCompra(cartaoID: id, ciclo: e.cartao(id).map { e.cicloAtual(cartao: $0) } ?? DiaCivil.hoje().competencia)
            case .editarCompra(let c): EditorCompra(compra: c, cartaoID: c.cartaoID, ciclo: c.cicloInicial)
            case .agendar: EditorPrevisao()
            case .previsao(let p): DetalhePrevisao(previsao: p)
            case .cartao(let c): DetalheCartao(cartaoID: c.id)
            case .novoCartao: EditorCartao()
            case .conta: EditorConta()
            }
        }
    }

    // MARK: Cartões

    private var cartoes: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(e.cartoesAtivos) { c in
                    let f = e.fatura(cartao: c.id, ciclo: e.cicloAtual(cartao: c))
                    Button { folha = .cartao(c) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(c.apelido, systemImage: "creditcard").font(.subheadline.weight(.semibold))
                            Text(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(f.total))
                                .font(.headline.monospacedDigit())
                            Text("fatura de \(f.ciclo.curto) · vence \(f.vencimento.curto)").font(.caption)
                                .foregroundStyle(RumoCor.secundario)
                        }
                        .foregroundStyle(RumoCor.texto)
                        .padding(14)
                        .frame(minWidth: 170, alignment: .leading)
                        .vidroClaro(22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
                Button { folha = .novoCartao } label: {
                    Label("Cartão", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RumoCor.destaque)
                        .padding(14)
                        .frame(minHeight: 84)
                        .vidroClaro(22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cadastrar cartão")
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: Lista

    private struct Linha: Identifiable {
        enum Tipo { case caixa(Lancamento), cartao(CompraCartao), agenda(Previsao) }
        var id: String
        var dia: DiaCivil
        var tipo: Tipo
    }

    private func linhas() -> [Linha] {
        let termo = busca.trimmingCharacters(in: .whitespaces)
        func casa(_ t: String) -> Bool { termo.isEmpty || t.localizedCaseInsensitiveContains(termo) }
        var r: [Linha] = []
        if filtro == .agenda {
            r = e.previsoesPendentes.filter { casa($0.descricao) }.map { Linha(id: "p\($0.id)", dia: $0.dia, tipo: .agenda($0)) }
            return r
        }
        if filtro != .cartao {
            for l in e.lancamentos where casa(l.descricao) {
                if filtro == .entradas && l.direcao != .entrada { continue }
                if filtro == .gastos && l.direcao != .saida { continue }
                r.append(Linha(id: "l\(l.id)", dia: l.dia, tipo: .caixa(l)))
            }
        }
        if filtro == .tudo || filtro == .gastos || filtro == .cartao {
            for c in e.compras where casa(c.descricao) {
                r.append(Linha(id: "c\(c.id)", dia: c.dia, tipo: .cartao(c)))
            }
        }
        return r.sorted { $0.dia > $1.dia }
    }

    @ViewBuilder
    private var lista: some View {
        let todas = linhas()
        if todas.isEmpty {
            EstadoVazioRumo(icone: filtro == .agenda ? "calendar" : "list.bullet.rectangle.portrait",
                            titulo: busca.isEmpty ? "Nada por aqui ainda" : "Nada encontrado",
                            texto: filtro == .agenda ? "Use o + para agendar um compromisso."
                                                     : "Use o + para lançar, ou importe a fatura do cartão.")
        } else {
            let dias = Array(Set(todas.map(\.dia))).sorted(by: >)
            ForEach(dias, id: \.self) { dia in
                let doDia = todas.filter { $0.dia == dia }
                VStack(alignment: .leading, spacing: 8) {
                    Text(dia.rotulo()).font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.secundario)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(doDia) { linha in
                            celula(linha)
                            if linha.id != doDia.last?.id { Divider().overlay(RumoCor.bordaOpaca.opacity(0.6)) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .vidroClaro(26)
                }
            }
        }
    }

    @ViewBuilder
    private func celula(_ linha: Linha) -> some View {
        switch linha.tipo {
        case .caixa(let l):
            Button { folha = .lancamento(l) } label: {
                LinhaRumo(icone: icone(l), titulo: l.descricao.isEmpty ? (e.categoria(l.categoriaID)?.nome ?? l.direcao.nome) : l.descricao,
                          detalhe: detalhe(l), valor: l.assinado, oculto: e.ocultarSaldo, destaque: l.direcao == .entrada && !l.ehInterno)
            }
            .buttonStyle(.plain)
        case .cartao(let c):
            Button { folha = .editarCompra(c) } label: {
                LinhaRumo(icone: c.tipo == .estorno ? "arrow.uturn.backward" : "creditcard",
                          titulo: c.descricao,
                          detalhe: detalheCompra(c),
                          valor: c.tipo == .estorno ? c.valorTotal : -c.valorTotal,
                          oculto: e.ocultarSaldo, destaque: c.tipo == .estorno)
            }
            .buttonStyle(.plain)
        case .agenda(let p):
            Button { folha = .previsao(p) } label: {
                LinhaRumo(icone: "calendar", titulo: p.descricao, detalhe: "previsto",
                          valor: p.direcao == .entrada ? p.valor : -p.valor, oculto: e.ocultarSaldo, destaque: false)
            }
            .buttonStyle(.plain)
        }
    }

    private func icone(_ l: Lancamento) -> String {
        switch l.origem {
        case .transferencia: return "arrow.left.arrow.right"
        case .pagamentoFatura: return "creditcard.and.123"
        default: return e.categoria(l.categoriaID)?.icone ?? (l.direcao == .entrada ? "arrow.down.left" : "arrow.up.right")
        }
    }

    private func detalhe(_ l: Lancamento) -> String {
        let conta = e.conta(l.contaID)?.nome ?? ""
        switch l.origem {
        case .transferencia: return "Transferência · \(conta)"
        case .pagamentoFatura: return "Pagamento de fatura · \(conta)"
        default:
            let cat = e.categoria(l.categoriaID)?.nome
            return [cat, l.forma.nome, conta].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private func detalheCompra(_ c: CompraCartao) -> String {
        let cartao = e.cartao(c.cartaoID)?.apelido ?? "Cartão"
        if c.tipo == .estorno { return "Estorno · \(cartao)" }
        let parc = c.parcelas > 1
            ? "\(c.parcelas)x de \(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(c.valoresParcelas.first ?? 0))" : "à vista"
        return "\(cartao) · \(parc) · fatura de \(c.cicloInicial.curto)"
    }
}

/// Linha padrão de lista com ícone, título, detalhe e valor.
struct LinhaRumo: View {
    let icone: String
    let titulo: String
    let detalhe: String
    let valor: Int
    let oculto: Bool
    let destaque: Bool

    var body: some View {
        HStack(spacing: 12) {
            IconeLista(icone: icone, cor: destaque ? RumoCor.destaque : RumoCor.texto,
                       fundo: destaque ? RumoCor.destaqueClaro : Color.white.opacity(0.85))
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto).lineLimit(1)
                Text(detalhe).font(.footnote).foregroundStyle(RumoCor.secundario).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(oculto ? "R$ ••••" : Dinheiro.texto(valor, sinal: true))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(destaque ? RumoCor.destaque : RumoCor.texto)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Detalhe do cartão: fatura atual, próximas, pagamento e compras.
struct DetalheCartao: View {
    let cartaoID: UUID
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var ciclo: Competencia?
    @State private var pagar: Fatura?
    @State private var novaCompra = false
    @State private var estorno = false
    @State private var editarCartao = false
    @State private var editarCompra: CompraCartao?

    var body: some View {
        let e = store.estado
        if let cartao = e.cartao(cartaoID) {
            let atual = e.cicloAtual(cartao: cartao)
            let c = ciclo ?? atual
            let f = e.fatura(cartao: cartao.id, ciclo: c)
            NavigationStack {
                ZStack {
                    FundoRumo()
                    TelaRolavel {
                        HStack {
                            Button { ciclo = c.deslocar(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                                .accessibilityLabel("Fatura anterior")
                            Spacer()
                            VStack(spacing: 2) {
                                Text("Fatura de \(c.nome)").font(.headline).foregroundStyle(RumoCor.texto)
                                Text(c == atual ? "aberta agora" : (c < atual ? "fechada" : "futura"))
                                    .font(.caption).foregroundStyle(RumoCor.secundario)
                            }
                            Spacer()
                            Button { ciclo = c.deslocar(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                                .accessibilityLabel("Próxima fatura")
                        }
                        .foregroundStyle(RumoCor.texto)

                        VStack(alignment: .leading, spacing: 8) {
                            ValorGrande(centavos: f.total, oculto: e.ocultarSaldo, tamanho: 42)
                            HStack {
                                Text("Fecha \(f.fechamento.curto) · vence \(f.vencimento.curto)")
                                Spacer()
                                Text(f.pago > 0 ? "Pago \(Dinheiro.texto(f.pago))" : "Nada pago")
                            }
                            .font(.footnote).foregroundStyle(RumoCor.secundario)
                            if f.pago > 0 {
                                Text(f.credito > 0 ? "Crédito de \(Dinheiro.texto(f.credito))" : "Em aberto: \(Dinheiro.texto(f.aberto))")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(RumoCor.texto)
                            }
                            HStack(spacing: 10) {
                                BotaoPilula(titulo: "Pagar", icone: "checkmark", estilo: .verde) { pagar = f }
                                    .disabled(f.aberto == 0)
                                BotaoPilula(titulo: "Compra", icone: "plus", estilo: .vidro) { novaCompra = true }
                            }
                        }
                        .cartaoRumo()

                        if f.itens.isEmpty {
                            EstadoVazioRumo(icone: "creditcard", titulo: "Fatura sem compras",
                                            texto: "Lance compras com o botão Compra ou importe o arquivo da fatura.")
                        } else {
                            VStack(spacing: 0) {
                                ForEach(f.itens) { item in
                                    Button {
                                        editarCompra = e.compras.first { $0.id == item.compraID }
                                    } label: {
                                        LinhaRumo(icone: item.valor < 0 ? "arrow.uturn.backward" : (e.categoria(item.categoriaID)?.icone ?? "bag"),
                                                  titulo: item.descricao,
                                                  detalhe: [item.dia.curto, item.rotuloParcela].compactMap { $0 }.joined(separator: " · "),
                                                  valor: -item.valor, oculto: e.ocultarSaldo, destaque: item.valor < 0)
                                    }
                                    .buttonStyle(.plain)
                                    if item.id != f.itens.last?.id { Divider().overlay(RumoCor.bordaOpaca.opacity(0.6)) }
                                }
                            }
                            .padding(.horizontal, 16)
                            .vidroClaro(26)
                        }

                        let proximas = e.proximasFaturas(cartao: cartao)
                        if !proximas.isEmpty {
                            TituloSecaoRumo(titulo: "Próximas faturas", detalhe: "parcelas já conhecidas")
                            VStack(spacing: 0) {
                                ForEach(proximas, id: \.ciclo) { p in
                                    Button { ciclo = p.ciclo } label: {
                                        HStack {
                                            Text(p.ciclo.nomeTitulo).foregroundStyle(RumoCor.texto)
                                            Spacer()
                                            Text(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(p.total))
                                                .monospacedDigit().foregroundStyle(RumoCor.texto)
                                        }
                                        .frame(minHeight: 48)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                            .vidroClaro(24)
                        }

                        Button("Registrar estorno") { estorno = true }
                            .foregroundStyle(RumoCor.destaque)
                            .frame(minHeight: 44)
                    }
                }
                .navigationTitle(cartao.apelido)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
                    ToolbarItem(placement: .primaryAction) { Button("Editar") { editarCartao = true } }
                }
            }
            .tint(RumoCor.destaque)
            .sheet(item: $pagar) { PagarFatura(fatura: $0) }
            .sheet(isPresented: $novaCompra) { EditorCompra(cartaoID: cartao.id, ciclo: c) }
            .sheet(isPresented: $estorno) { EditorCompra(cartaoID: cartao.id, tipo: .estorno, ciclo: c) }
            .sheet(isPresented: $editarCartao) { EditorCartao(cartao: cartao) }
            .sheet(item: $editarCompra) { EditorCompra(compra: $0, cartaoID: $0.cartaoID, ciclo: $0.cicloInicial) }
        } else {
            Text("Cartão não encontrado").onAppear { fechar() }
        }
    }
}

extension Fatura: Identifiable {
    var id: String { "\(cartaoID)-\(ciclo)" }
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
