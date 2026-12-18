import SwiftUI

/// Etapa 16 · Meta › Simular: o que acontece com a data da mudança se você cortar um gasto
/// ou terminar/quitar uma dívida. Só simula; nada é gravado (fechar volta aos números reais).
struct SimularMudanca: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar

    struct Corte: Hashable { var ligado = false; var valor = ""; var aPartirDe = 1 }
    struct FimDivida: Hashable {
        enum Modo: String, CaseIterable, Identifiable { case nada, natural, quitar; var id: String { rawValue } }
        var modo: Modo = .nada
        var aPartirDe = 1
        var valorQuitacao = ""
        var noMes = 1
        var origem: AlteracaoCenario.Origem = .reserva
    }

    @State private var ritmoTexto = ""
    @State private var cortes: [String: Corte] = [:]
    @State private var dividas: [UUID: FimDivida] = [:]
    @State private var memoria = false

    private var e: EstadoPessoal { store.estado }

    var body: some View {
        let hoje = DiaCivil.hoje()
        let s = e.situacaoMeta(hoje: hoje)
        let achados = DetectorGastos.achados(e, hoje: hoje).filter { e.decisoesGastos[$0.id] != .ignorado && !$0.pontual }
        let ativas = e.dividasAtivas.compactMap { d -> DividaComSituacao? in
            let sd = e.situacao(d, hoje: hoje)
            return sd.parcelaEfetiva != nil && sd.saldo > 0 ? DividaComSituacao(d: d, s: sd) : nil
        }
        let ritmo = Dinheiro.ler(ritmoTexto) ?? s?.ritmo.valor ?? 0
        let inicio = hoje.competencia.deslocar(1)
        let alteracoes = montarAlteracoes(achados: achados, ativas: ativas)
        let base = CenariosMudanca.calcular(restante: s?.restante ?? 0, reservado: s?.reservado ?? 0, ritmo: ritmo,
                                            alteracoes: [], inicio: inicio)
        let cen = CenariosMudanca.calcular(restante: s?.restante ?? 0, reservado: s?.reservado ?? 0, ritmo: ritmo,
                                           alteracoes: alteracoes, inicio: inicio, livreHoje: s?.livre ?? 0)
        NavigationStack {
            Form {
                if s == nil {
                    Section { Text("Crie a meta da mudança primeiro (aba Meta).") }
                } else {
                    Section {
                        HStack(alignment: .top) {
                            resultado("Hoje", base)
                            Divider()
                            resultado("Com as mudanças", cen)
                        }
                        if let a = base.meses, let b = cen.meses, a != b {
                            Text(b < a ? "Antecipa \(a - b) \(a - b == 1 ? "mês" : "meses")." : "Atrasa \(b - a) \(b - a == 1 ? "mês" : "meses").")
                                .font(.headline).foregroundStyle(b < a ? RumoCor.destaque : RumoCor.erro)
                        }
                        ForEach(cen.alertas, id: \.self) { Text($0).font(.footnote).foregroundStyle(RumoCor.alerta) }
                    }
                    Section {
                        HStack {
                            Text("Ritmo por mês")
                            Spacer()
                            TextField(s?.ritmo.valor.map { Dinheiro.campo($0) } ?? "0,00", text: $ritmoTexto)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                                .accessibilityLabel("Ritmo por mês")
                        }
                    } footer: {
                        Text(s?.ritmo.valor == nil
                             ? "Sem meses completos de aportes: informe uma hipótese."
                             : "Média observada. Pode trocar por uma hipótese só aqui, sem gravar.")
                    }

                    if !achados.isEmpty {
                        Section {
                            ForEach(achados) { a in corteView(a, sobreposto: sobreposicao(a, achados)) }
                        } header: {
                            Text("Cortar um gasto")
                        } footer: {
                            Text("Achados com os mesmos gastos (ex.: delivery e compras pequenas) não podem ser cortados duas vezes.")
                        }
                    }
                    if !ativas.isEmpty {
                        Section("Terminar ou quitar uma dívida") {
                            ForEach(ativas) { x in dividaView(x.d, x.s, hoje: hoje) }
                        }
                    }
                    Section {
                        DisclosureGroup("Memória de cálculo", isExpanded: $memoria) {
                            ForEach(cen.memoria + alteracoes.map(descricao), id: \.self) { Text($0).font(.footnote) }
                            Text("Cada mês: falta − (ritmo + cortes ativos + parcelas liberadas); quitação usa primeiro a reserva. Nada é gravado.")
                                .font(.footnote)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Simular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(RumoCor.destaque)
    }

    // MARK: Montagem

    private func montarAlteracoes(achados: [AchadoGasto], ativas: [DividaComSituacao]) -> [AlteracaoCenario] {
        var r: [AlteracaoCenario] = []
        for a in achados {
            guard let c = cortes[a.id], c.ligado, let v = Dinheiro.ler(c.valor), v > 0 else { continue }
            r.append(AlteracaoCenario(id: "g-\(a.id)", titulo: a.titulo, tipo: .corte(valor: v, aPartirDe: c.aPartirDe)))
        }
        for x in ativas {
            let d = x.d, sd = x.s
            guard let f = dividas[d.id], let parcela = sd.parcelaEfetiva else { continue }
            switch f.modo {
            case .nada: break
            case .natural:
                r.append(AlteracaoCenario(id: "d-\(d.id)", titulo: d.credor, tipo: .parcelaLiberada(valor: parcela, aPartirDe: f.aPartirDe)))
            case .quitar:
                guard let q = Dinheiro.ler(f.valorQuitacao), q > 0 else { continue }
                r.append(AlteracaoCenario(id: "d-\(d.id)", titulo: d.credor,
                                          tipo: .quitarAntes(valorQuitacao: q, parcela: parcela, noMes: f.noMes, origem: f.origem)))
            }
        }
        return r
    }

    private func descricao(_ a: AlteracaoCenario) -> String {
        switch a.tipo {
        case .corte(let v, let k): return "Corte em \(a.titulo): +\(Dinheiro.texto(v))/mês a partir do mês \(k)."
        case .parcelaLiberada(let v, let k): return "\(a.titulo) termina: +\(Dinheiro.texto(v))/mês a partir do mês \(k)."
        case .quitarAntes(let q, let p, let k, let o):
            return "Quitar \(a.titulo) no mês \(k) com \(Dinheiro.texto(q)) (\(o == .reserva ? "da reserva" : "do caixa")); depois +\(Dinheiro.texto(p))/mês."
        }
    }

    // MARK: Peças

    private func resultado(_ titulo: String, _ r: ResultadoCenario) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.footnote).foregroundStyle(RumoCor.secundario)
            if let c = r.chegada, let m = r.meses {
                Text(c.curto).font(.title3.weight(.semibold))
                Text("\(m) \(m == 1 ? "mês" : "meses")").font(.footnote.monospacedDigit())
            } else {
                Text("sem data").font(.title3.weight(.semibold)).foregroundStyle(RumoCor.erro)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Outro achado já ligado que tem algum dos mesmos gastos (impede contar o mesmo corte duas vezes).
    private func sobreposicao(_ a: AchadoGasto, _ todos: [AchadoGasto]) -> String? {
        let meus = Set(a.itens.map(\.id))
        return todos.first { o in o.id != a.id && cortes[o.id]?.ligado == true && !meus.isDisjoint(with: o.itens.map(\.id)) }?.titulo
    }

    private func corteView(_ a: AchadoGasto, sobreposto: String?) -> some View {
        let b = Binding<Corte>(get: { cortes[a.id] ?? Corte(valor: (a.mediaMensal ?? a.valorMes) > 0 ? Dinheiro.campo(a.mediaMensal ?? a.valorMes) : "") },
                               set: { cortes[a.id] = $0 })
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(a.titulo, isOn: b.ligado)
                .disabled(sobreposto != nil && !b.wrappedValue.ligado)
            if let s = sobreposto, !b.wrappedValue.ligado {
                Text("Mesmos gastos de \(s).").font(.caption).foregroundStyle(RumoCor.secundario)
            }
            if b.wrappedValue.ligado {
                HStack {
                    Text("Corte por mês").font(.footnote)
                    Spacer()
                    TextField("0,00", text: b.valor).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                        .accessibilityLabel("Corte por mês em \(a.titulo)")
                }
                Stepper("A partir do mês \(b.wrappedValue.aPartirDe)", value: b.aPartirDe, in: 1...36).font(.footnote)
            }
        }
    }

    private func dividaView(_ d: Divida, _ sd: SituacaoDivida, hoje: DiaCivil) -> some View {
        let natural = sd.ultimoVencimento.map { EstadoPessoal.mesesEntre(hoje.competencia, $0.competencia) + 1 } ?? 1
        let b = Binding<FimDivida>(get: { dividas[d.id] ?? FimDivida(aPartirDe: max(natural, 1), valorQuitacao: Dinheiro.campo(sd.saldo)) },
                                   set: { dividas[d.id] = $0 })
        return VStack(alignment: .leading, spacing: 6) {
            Text(d.credor + (d.cobrancaEmFolha ? " · folha" : "")).font(.body.weight(.medium))
            Picker("O que simular", selection: b.modo) {
                Text("Nada").tag(FimDivida.Modo.nada)
                Text("Quando terminar").tag(FimDivida.Modo.natural)
                Text("Quitar antes").tag(FimDivida.Modo.quitar)
            }
            .pickerStyle(.segmented)
            switch b.wrappedValue.modo {
            case .nada: EmptyView()
            case .natural:
                Stepper("Parcela livre a partir do mês \(b.wrappedValue.aPartirDe)", value: b.aPartirDe, in: 1...120).font(.footnote)
            case .quitar:
                HStack {
                    Text("Valor para quitar").font(.footnote)
                    Spacer()
                    TextField("0,00", text: b.valorQuitacao).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                        .accessibilityLabel("Valor para quitar \(d.credor)")
                }
                Stepper("No mês \(b.wrappedValue.noMes)", value: b.noMes, in: 1...36).font(.footnote)
                Picker("Dinheiro de onde", selection: b.origem) {
                    Text("Da reserva da meta").tag(AlteracaoCenario.Origem.reserva)
                    Text("Do caixa do mês").tag(AlteracaoCenario.Origem.caixa)
                }
                .font(.footnote)
            }
        }
    }
}

struct DividaComSituacao: Identifiable {
    let d: Divida
    let s: SituacaoDivida
    var id: UUID { d.id }
}
