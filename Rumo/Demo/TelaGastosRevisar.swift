import SwiftUI

/// Etapa 15 · Cartão no Início: quantos achados e quanto somam no mês (sem contar o mesmo gasto duas vezes).
struct CartaoGastosRevisar: View {
    @EnvironmentObject private var store: RumoStore
    @State private var abrir = false

    var body: some View {
        let e = store.estado
        let hoje = DiaCivil.hoje()
        let achados = DetectorGastos.achados(e, hoje: hoje).filter { e.decisoesGastos[$0.id] != .ignorado }
        if !achados.isEmpty {
            Button { abrir = true } label: {
                HStack(spacing: 12) {
                    IconeLista(icone: "magnifyingglass")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gastos a revisar").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                        Text("\(achados.count) \(achados.count == 1 ? "achado" : "achados") · \(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(DetectorGastos.totalCombinado(achados, noMes: hoje.competencia))) neste mês")
                            .font(.footnote).foregroundStyle(RumoCor.secundario)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado)
                }
                .padding(14)
                .vidroClaro(22)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $abrir) { TelaGastosRevisar() }
        }
    }
}

struct TelaGastosRevisar: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var filtro: AchadoGasto.Tipo?
    @State private var mostrarIgnorados = false
    @State private var recategorizar: AchadoGasto?
    @State private var limites = false

    var body: some View {
        let e = store.estado
        let hoje = DiaCivil.hoje()
        let todos = DetectorGastos.achados(e, hoje: hoje)
        let visiveis = todos.filter { (filtro == nil || $0.tipo == filtro) && (mostrarIgnorados || e.decisoesGastos[$0.id] != .ignorado) }
        let oculto = e.ocultarSaldo
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            PilulaFiltro(titulo: "Tudo", selecionado: filtro == nil) { filtro = nil }
                            ForEach(AchadoGasto.Tipo.allCases, id: \.self) { t in
                                PilulaFiltro(titulo: t.nome, selecionado: filtro == t) { filtro = t }
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    HStack {
                        Text("Total combinado neste mês")
                        Spacer()
                        Text(oculto ? "R$ ••••" : Dinheiro.texto(DetectorGastos.totalCombinado(visiveis, noMes: hoje.competencia)))
                            .monospacedDigit().fontWeight(.semibold)
                    }
                    HStack {
                        Text("Observado em 12 meses")
                        Spacer()
                        Text(oculto ? "R$ ••••" : Dinheiro.texto(DetectorGastos.totalCombinado(visiveis))).monospacedDigit()
                    }
                } footer: {
                    Text("Um mesmo gasto pode aparecer em dois achados (ex.: delivery e compra pequena), mas conta uma vez no total. São indícios para você revisar, não cortes garantidos.")
                }
                if visiveis.isEmpty {
                    Text("Nada para revisar com este filtro.").foregroundStyle(RumoCor.secundario)
                }
                ForEach(visiveis) { a in
                    Section { achado(a, decisao: e.decisoesGastos[a.id], oculto: oculto) }
                }
                Section {
                    Toggle("Mostrar ignorados", isOn: $mostrarIgnorados)
                    Button("Ajustar limites dos achados") { limites = true }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Gastos a revisar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
            .sheet(item: $recategorizar) { RecategorizarAchado(achado: $0) }
            .sheet(isPresented: $limites) { EditorLimitesGastos(atual: e.limitesGastos ?? LimitesGastos()) }
        }
        .tint(RumoCor.destaque)
    }

    @ViewBuilder
    private func achado(_ a: AchadoGasto, decisao: DecisaoAchado?, oculto: Bool) -> some View {
        let v: (Int) -> String = { oculto ? "R$ ••••" : Dinheiro.texto($0) }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(a.tipo.nome.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(RumoCor.destaque)
                if decisao == .vouCortar { Text("· vou cortar").font(.caption2.weight(.bold)).foregroundStyle(RumoCor.texto) }
                if decisao == .ignorado { Text("· ignorado").font(.caption2.weight(.bold)).foregroundStyle(RumoCor.apagado) }
                if a.pontual { Text("· pontual").font(.caption2.weight(.bold)).foregroundStyle(RumoCor.alerta) }
            }
            Text(a.titulo).font(.headline)
            Text(a.evidencia).font(.footnote).foregroundStyle(RumoCor.secundario)
            HStack(spacing: 16) {
                VStack(alignment: .leading) { Text("Este mês").font(.caption); Text(v(a.valorMes)).monospacedDigit() }
                if let m = a.mediaMensal {
                    VStack(alignment: .leading) { Text("Média/mês (\(a.mesesCobertos)m)").font(.caption); Text(v(m)).monospacedDigit() }
                }
                if let an = a.anualizado {
                    VStack(alignment: .leading) { Text("Estimativa/ano (×12)").font(.caption); Text(v(an)).monospacedDigit() }
                }
            }
            .font(.subheadline)
            if a.pontual {
                Text("Aconteceu uma vez: não é economia que se repete todo mês.").font(.caption).foregroundStyle(RumoCor.secundario)
            }
            DisclosureGroup("Ver \(a.itens.count) \(a.itens.count == 1 ? "gasto" : "gastos") (total \(v(a.totalObservado)))") {
                ForEach(a.itens) { i in
                    HStack {
                        Text("\(i.dia.curto) · \(i.descricao)").font(.footnote).lineLimit(1)
                        Spacer()
                        Text(v(i.valor)).font(.footnote.monospacedDigit())
                    }
                }
            }
            .font(.footnote)
            HStack(spacing: 16) {
                Button(decisao == .vouCortar ? "Desmarcar" : "Vou cortar") {
                    store.decidirAchado(a.id, decisao == .vouCortar ? nil : .vouCortar)
                }
                Button(decisao == .ignorado ? "Reabrir" : "Ignorar") {
                    store.decidirAchado(a.id, decisao == .ignorado ? nil : .ignorado)
                }
                Button("Mudar categoria") { recategorizar = a }
            }
            .buttonStyle(.borderless)
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 44)
        }
    }
}

/// Mostra os gastos antes de mudar; só o toque em Confirmar grava (dá para desfazer).
struct RecategorizarAchado: View {
    let achado: AchadoGasto
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var categoriaID: UUID?

    var body: some View {
        let cats = store.estado.categorias.filter { $0.tipo == .gasto && !$0.arquivada }
        NavigationStack {
            Form {
                Section("Vão mudar") {
                    ForEach(achado.itens) { i in
                        Text("\(i.dia.curto) · \(i.descricao) · \(i.categoria ?? "sem categoria")").font(.footnote)
                    }
                }
                Section {
                    Picker("Nova categoria", selection: $categoriaID) {
                        Text("Escolha").tag(UUID?.none)
                        ForEach(cats) { Text($0.nome).tag(UUID?.some($0.id)) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Mudar categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirmar") {
                        guard let categoriaID else { return }
                        var l: [UUID] = [], c: [UUID] = []
                        for i in achado.itens {
                            switch i.origem {
                            case .lancamento(let id): l.append(id)
                            case .compra(let id): c.append(id)
                            }
                        }
                        if store.recategorizar(lancamentos: l, compras: c, para: categoriaID) { fechar() }
                    }
                    .disabled(categoriaID == nil)
                }
            }
        }
        .tint(RumoCor.destaque)
    }
}

struct EditorLimitesGastos: View {
    @State var atual: LimitesGastos
    @EnvironmentObject private var store: RumoStore
    @State private var pequenoTexto = ""

    var body: some View {
        FormularioRumo(titulo: "Limites", podeSalvar: Dinheiro.ler(pequenoTexto.isEmpty ? Dinheiro.campo(atual.valorPequeno) : pequenoTexto) != nil) {
            var l = atual
            if let v = Dinheiro.ler(pequenoTexto), !pequenoTexto.isEmpty { l.valorPequeno = v }
            store.salvarLimitesGastos(l)
        } conteudo: {
            Section("Compras pequenas") {
                HStack {
                    Text("Até")
                    Spacer()
                    TextField(Dinheiro.campo(atual.valorPequeno), text: $pequenoTexto)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                        .accessibilityLabel("Valor de compra pequena")
                }
                Stepper("\(atual.minimoPequenas) ou mais no mês", value: $atual.minimoPequenas, in: 2...30)
            }
            Section("Assinaturas") {
                Stepper("\(atual.minimoAssinatura) cobranças seguidas", value: $atual.minimoAssinatura, in: 2...12)
                Stepper("Variação até \(atual.variacaoAssinatura)%", value: $atual.variacaoAssinatura, in: 0...50)
            }
        }
    }
}
