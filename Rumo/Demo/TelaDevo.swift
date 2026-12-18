import SwiftUI

/// Devo: total, compromisso do mês (folha × caixa), quitação, dívidas por tipo de credor.
struct TelaDevo: View {
    @EnvironmentObject private var store: RumoStore
    @State private var detalhe: Divida?
    @State private var nova = false
    @State private var porPrint = false

    private var e: EstadoPessoal { store.estado }

    var body: some View {
        TelaRolavel {
            CabecalhoRumo(titulo: "Devo", subtitulo: "Tudo o que falta pagar") {
                BotaoRedondo(icone: "doc.text.viewfinder", nome: "Cadastrar por print") { porPrint = true }
                BotaoRedondo(icone: "plus", nome: "Nova dívida") { nova = true }
            }
            .padding(.top, RumoEspaco.p)

            if e.dividas.isEmpty {
                EstadoVazioRumo(icone: "creditcard",
                                titulo: "Nenhuma dívida cadastrada",
                                texto: "Cadastre o que você deve a pessoas, a apps e financeiras e o consignado da carteira de trabalho. Use o + ou mande um print.")
            } else {
                resumo
                ForEach(Divida.Tipo.allCases) { tipo in
                    let lista = e.dividas.filter { $0.tipo == tipo }
                    if !lista.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: tipo.icone).foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                                Text(tipo.nome).font(.subheadline.weight(.semibold)).foregroundStyle(RumoCor.texto)
                                Text("· \(tipo.explicacao)").font(.footnote).foregroundStyle(RumoCor.secundario).lineLimit(2)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            ForEach(lista) { d in
                                Button { detalhe = d } label: { LinhaDivida(situacao: e.situacao(d), oculto: e.ocultarSaldo) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    TituloSecaoRumo(titulo: "Estratégias de quitação")
                    Text("Comparar avalanche e bola de neve chega na Etapa 13.")
                        .font(.footnote).foregroundStyle(RumoCor.secundario)
                }
            }
        }
        .sheet(item: $detalhe) { d in DetalheDivida(dividaID: d.id) }
        .sheet(isPresented: $nova) { EditorDivida() }
        .sheet(isPresented: $porPrint) { LerDividaPorPrint() }
    }

    private var resumo: some View {
        let (folha, caixa) = e.compromissoMensal
        let quitacao = e.quitacaoGlobal
        return VStack(alignment: .leading, spacing: 12) {
            Text("Total devido").font(.subheadline).foregroundStyle(RumoCor.secundario)
            ValorGrande(centavos: e.totalDevido, oculto: e.ocultarSaldo, tamanho: 46)
            if e.dividasAtivas.contains(where: { e.situacao($0).saldoAConfirmar }) {
                Label("Algum saldo precisa ser confirmado no app do credor", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(RumoCor.alerta)
            }
            HStack(alignment: .top, spacing: 12) {
                indicador("Sai por mês", e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(folha + caixa),
                          e.dividasSemParcela > 0
                            ? "falta o valor da parcela em \(e.dividasSemParcela) dívida\(e.dividasSemParcela > 1 ? "s" : "")"
                            : (folha > 0 ? (e.ocultarSaldo ? "parte já vem descontada do salário"
                                                           : "\(Dinheiro.texto(folha)) já vêm descontados do salário") : "pago por você"))
                indicador("Quitação", quitacao.data.map { $0.competencia.curto } ?? "—",
                          quitacao.completa ? "pelos contratos" : "falta prazo em alguma dívida")
            }
        }
        .cartaoRumo()
    }

    private func indicador(_ titulo: String, _ valor: String, _ nota: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.footnote).foregroundStyle(RumoCor.secundario)
            Text(valor).font(.headline.monospacedDigit()).foregroundStyle(RumoCor.texto)
            Text(nota).font(.caption).foregroundStyle(RumoCor.secundario)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct LinhaDivida: View {
    let situacao: SituacaoDivida
    let oculto: Bool

    var body: some View {
        let d = situacao.divida
        HStack(spacing: 12) {
            IconeLista(icone: situacao.quitada ? "checkmark" : d.tipo.icone)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.credor).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                Text(detalhe).font(.footnote).foregroundStyle(RumoCor.secundario).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(oculto ? "R$ ••••" : Dinheiro.texto(situacao.saldo))
                    .font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                Text(d.textoJuros)
                    .font(.caption).foregroundStyle(RumoCor.secundario)
            }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
        }
        .padding(14)
        .vidroClaro(22)
        .opacity(situacao.quitada ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    private var detalhe: String {
        if situacao.quitada { return "Quitada" }
        var partes: [String] = []
        if let p = situacao.parcelaEfetiva {
            partes.append(oculto ? "R$ ••••/mês" : "\(Dinheiro.texto(p))/mês")
        } else if situacao.parcelasRestantes != nil {
            partes.append("parcela não informada")
        }
        if let r = situacao.parcelasRestantes { partes.append("\(r) restantes") } else { partes.append("sem prazo") }
        if let v = situacao.proximoVencimento { partes.append("vence \(v.curto)") }
        return partes.joined(separator: " · ")
    }
}

// MARK: - Detalhe

struct DetalheDivida: View {
    let dividaID: UUID
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var pagar = false
    @State private var editar = false
    @State private var atualizarSaldo = false
    @State private var estornar: PagamentoDivida?

    var body: some View {
        let e = store.estado
        if let d = e.divida(dividaID) {
            let s = e.situacao(d)
            NavigationStack {
                ZStack {
                    FundoRumo()
                    TelaRolavel {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(d.tipo.nome).font(.subheadline).foregroundStyle(RumoCor.secundario)
                            ValorGrande(centavos: s.saldo, oculto: e.ocultarSaldo, tamanho: 44)
                            if s.saldoAConfirmar {
                                Label("Há pagamento sem juros informados: confirme o saldo no app do credor.",
                                      systemImage: "exclamationmark.circle")
                                    .font(.footnote).foregroundStyle(RumoCor.alerta)
                            }
                        }
                        .cartaoRumo()

                        VStack(spacing: 0) {
                            linha("Parcela", s.parcelaEfetiva.map { (e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto($0)) + (s.parcelaCalculada ? " (saldo ÷ restantes)" : "") }
                                  ?? (s.parcelasRestantes != nil ? "não informada — toque em Editar" : "sem parcela fixa"))
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                            linha("Parcelas restantes", s.parcelasRestantes.map { String($0) } ?? "sem prazo")
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                            linha("Próximo vencimento", s.proximoVencimento?.description ?? "—")
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                            linha("Última parcela", s.ultimoVencimento?.description ?? "não calculável")
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                            linha("Juros", d.textoJuros)
                            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                            linha("Cobrança", d.cobrancaEmFolha ? "Desconto em folha" : "Pagamento por você")
                            if let o = d.valorOriginal {
                                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                                linha("Valor original", e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(o))
                            }
                        }
                        .padding(.horizontal, 16)
                        .vidroClaro(24)

                        if !s.quitada {
                            BotaoPilula(titulo: d.cobrancaEmFolha ? "Registrar desconto em folha" : "Registrar pagamento",
                                        icone: "checkmark", estilo: .verde) { pagar = true }
                        }

                        TituloSecaoRumo(titulo: "Histórico")
                        if s.pagamentos.isEmpty {
                            Text("Nenhum pagamento registrado.").font(.subheadline).foregroundStyle(RumoCor.secundario)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(s.pagamentos) { p in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(p.dia.description) · \(e.ocultarSaldo ? "R$ ••••" : Dinheiro.texto(p.valor))")
                                                .font(.subheadline.weight(.medium).monospacedDigit())
                                                .foregroundStyle(RumoCor.texto)
                                                .strikethrough(p.estornado)
                                            Text(rotulo(p)).font(.caption).foregroundStyle(RumoCor.secundario)
                                        }
                                        Spacer()
                                        if !p.estornado {
                                            Button("Estornar") { estornar = p }
                                                .font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.erro)
                                                .frame(minHeight: 44)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                            .padding(.horizontal, 16)
                            .vidroClaro(24)
                        }

                        HStack(spacing: 16) {
                            Button("Informar saldo atualizado") { atualizarSaldo = true }
                            Spacer()
                            Button(s.quitada ? "Reabrir" : "Marcar quitada") { store.marcarQuitada(d.id, !s.quitada) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RumoCor.destaque)
                        .frame(minHeight: 44)
                    }
                }
                .navigationTitle(d.credor)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
                    ToolbarItem(placement: .primaryAction) { Button("Editar") { editar = true } }
                }
            }
            .tint(RumoCor.destaque)
            .sheet(isPresented: $pagar) { RegistrarPagamentoDivida(divida: d, saldoAtual: s.saldo, parcelaEfetiva: s.parcelaEfetiva) }
            .sheet(isPresented: $editar) { EditorDivida(divida: d) }
            .sheet(isPresented: $atualizarSaldo) { AtualizarSaldoDivida(divida: d) }
            .confirmationDialog("Estornar este pagamento?", isPresented: Binding(get: { estornar != nil },
                                                                                set: { if !$0 { estornar = nil } }),
                                titleVisibility: .visible) {
                Button("Estornar", role: .destructive) {
                    if let p = estornar { store.estornarPagamento(p.id) }
                    estornar = nil
                }
            } message: {
                Text("O pagamento continua no histórico, marcado como estornado, e o saldo volta.")
            }
        } else {
            Text("Dívida não encontrada").onAppear { fechar() }
        }
    }

    private func rotulo(_ p: PagamentoDivida) -> String {
        if p.estornado { return "Estornado" }
        var partes: [String] = []
        if p.emFolha { partes.append(p.modoSalario == .bruto ? "Folha (salário bruto)" : "Folha (já descontado)") }
        if let j = p.juros { partes.append("juros \(Dinheiro.texto(j))") }
        if let a = p.amortizacao { partes.append("abateu \(Dinheiro.texto(a))") } else { partes.append("composição não informada") }
        return partes.joined(separator: " · ")
    }

    private func linha(_ rotulo: String, _ valor: String) -> some View {
        HStack {
            Text(rotulo).foregroundStyle(RumoCor.secundario)
            Spacer()
            Text(valor).fontWeight(.medium).foregroundStyle(RumoCor.texto).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Registrar pagamento (deslizar)

struct RegistrarPagamentoDivida: View {
    let divida: Divida
    let saldoAtual: Int
    /// Parcela que o app usa (digitada ou saldo ÷ restantes, sem juros): decide se o pagamento foi uma parcela inteira.
    let parcelaEfetiva: Int?
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar

    /// Gerado ao abrir: o mesmo gesto repetido não cria outro pagamento.
    @State private var idPagamento = UUID()
    @State private var valorTexto: String
    @State private var jurosTexto = ""
    @State private var encargosTexto = ""
    @State private var dia = DiaCivil.hoje()
    @State private var contaID: UUID?
    @State private var modo: PagamentoDivida.ModoSalario = .liquido

    init(divida: Divida, saldoAtual: Int, parcelaEfetiva: Int? = nil) {
        self.divida = divida
        self.saldoAtual = saldoAtual
        self.parcelaEfetiva = parcelaEfetiva ?? divida.parcela
        _valorTexto = State(initialValue: (parcelaEfetiva ?? divida.parcela).map { Dinheiro.campo($0) } ?? "")
    }

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        let juros = jurosTexto.isEmpty ? nil : Dinheiro.ler(jurosTexto)
        let encargos = encargosTexto.isEmpty ? nil : Dinheiro.ler(encargosTexto)
        let previa = PreviaPagamento.calcular(divida: divida, saldoAtual: saldoAtual, valor: valor, juros: juros, encargos: encargos,
                                              parcelaEfetiva: parcelaEfetiva)
        let emFolha = divida.cobrancaEmFolha
        let saiDoCaixa = !emFolha || modo == .bruto
        let pronto = valor > 0 && (!saiDoCaixa || contaID != nil)
            && (jurosTexto.isEmpty || juros != nil) && (encargosTexto.isEmpty || encargos != nil)
            && (juros ?? 0) + (encargos ?? 0) <= valor

        NavigationStack {
            Form {
                Section { CampoValor(rotulo: "Valor pago", texto: $valorTexto) }
                Section {
                    DatePicker("Data", selection: $dia.comoData, displayedComponents: .date)
                    if emFolha {
                        Picker("Seu salário foi lançado", selection: $modo) {
                            Text("Líquido (já sem o desconto)").tag(PagamentoDivida.ModoSalario.liquido)
                            Text("Bruto (antes do desconto)").tag(PagamentoDivida.ModoSalario.bruto)
                        }
                    }
                    if saiDoCaixa {
                        EscolhaConta(rotulo: emFolha ? "Descontar da conta" : "Pago com", contas: store.estado.contasAtivas,
                                     selecionada: $contaID)
                    }
                } footer: {
                    Text(emFolha
                         ? (modo == .liquido ? "O salário já entrou sem o desconto: nada sai da conta, só a dívida diminui."
                                             : "O salário entrou cheio: o desconto sai da conta agora, para o caixa ficar certo.")
                         : "Registra o pagamento. O app não movimenta seu banco.")
                }
                Section {
                    TextField("Juros (se souber)", text: $jurosTexto).keyboardType(.decimalPad)
                    TextField("Multa e encargos (se souber)", text: $encargosTexto).keyboardType(.decimalPad)
                } header: {
                    Text("Composição")
                } footer: {
                    Text(divida.tipo == .pessoa || divida.taxa == TaxaMensal(centesimos: 0)
                         ? "Sem juros: o valor todo abate a dívida."
                         : "Sem os juros, o app não inventa quanto abateu: o saldo fica \"a confirmar\".")
                }
                Section("Prévia") {
                    LabeledContent("Saldo antes", value: Dinheiro.texto(previa.saldoAntes))
                    LabeledContent("Abate do saldo", value: previa.amortizacao.map { Dinheiro.texto($0) } ?? "a confirmar")
                    LabeledContent("Saldo depois", value: previa.saldoDepois.map { Dinheiro.texto($0) } ?? "a confirmar")
                    if previa.parcelaIntegral, let r = store.estado.situacao(divida).parcelasRestantes {
                        LabeledContent("Parcelas restantes", value: "\(r) → \(max(r - 1, 0))")
                    }
                }
                Section {
                    TrilhoDeslizar(titulo: "Deslize para registrar", textoConcluido: "Registrado",
                                   dicaAcessibilidade: "Registra o pagamento no app. Nada é movimentado no banco.") {
                        guard pronto else { return }
                        if store.registrarPagamento(id: idPagamento, divida: divida.id, previa: previa, dia: dia,
                                                    contaID: saiDoCaixa ? contaID : nil, emFolha: emFolha,
                                                    modo: emFolha ? modo : nil, competencia: dia.competencia) {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { fechar() }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .opacity(pronto ? 1 : 0.45)
                    .allowsHitTesting(pronto)
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle(divida.credor)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } } }
            .environment(\.timeZone, CalendarioRumo.sp.timeZone)
        }
        .tint(RumoCor.destaque)
    }
}

// MARK: - Cadastro e saldo

struct EditorDivida: View {
    @EnvironmentObject private var store: RumoStore
    @State private var d: Divida
    @State private var saldoTexto: String
    @State private var originalTexto: String
    @State private var parcelaTexto: String
    @State private var restantesTexto: String
    @State private var taxaTexto: String
    @State private var temVencimento: Bool
    @State private var temPrimeiro: Bool
    private let nova: Bool

    init(divida: Divida? = nil, rascunho: Divida? = nil) {
        let base = divida ?? rascunho ?? Divida(credor: "", tipo: .financeira, saldoBase: 0, dataBase: .hoje())
        _d = State(initialValue: base)
        _saldoTexto = State(initialValue: base.saldoBase > 0 ? Dinheiro.campo(base.saldoBase) : "")
        _originalTexto = State(initialValue: base.valorOriginal.map { Dinheiro.campo($0) } ?? "")
        _parcelaTexto = State(initialValue: base.parcela.map { Dinheiro.campo($0) } ?? "")
        _restantesTexto = State(initialValue: base.parcelasRestantes.map { String($0) } ?? "")
        _taxaTexto = State(initialValue: base.taxa.map { Dinheiro.campo($0.centesimos) } ?? "")
        _temVencimento = State(initialValue: base.diaVencimento != nil)
        _temPrimeiro = State(initialValue: base.primeiroVencimento != nil)
        nova = divida == nil
    }

    var body: some View {
        let saldo = Dinheiro.ler(saldoTexto)
        let original = originalTexto.isEmpty ? nil : Dinheiro.ler(originalTexto)
        let parcela = parcelaTexto.isEmpty ? nil : Dinheiro.ler(parcelaTexto)
        let restantes = restantesTexto.isEmpty ? nil : Int(restantesTexto)
        let taxa = taxaTexto.isEmpty ? nil : TaxaMensal.ler(taxaTexto)
        let valido = saldo != nil && !d.credor.trimmingCharacters(in: .whitespaces).isEmpty
            && (originalTexto.isEmpty || original != nil) && (parcelaTexto.isEmpty || parcela != nil)
            && (restantesTexto.isEmpty || restantes != nil) && (taxaTexto.isEmpty || taxa != nil)

        FormularioRumo(titulo: nova ? "Nova dívida" : "Editar dívida", podeSalvar: valido) {
            var r = d
            r.saldoBase = saldo ?? 0
            r.valorOriginal = original
            r.parcela = parcela
            r.parcelasRestantes = restantes
            r.taxa = d.tipo == .pessoa && taxaTexto.isEmpty ? TaxaMensal(centesimos: 0) : taxa
            if !temVencimento { r.diaVencimento = nil }
            if !temPrimeiro || !temVencimento { r.primeiroVencimento = nil }
            store.salvarDivida(r)
        } conteudo: {
            Section {
                TextField("Credor (ex.: Mãe, App de crédito)", text: $d.credor)
                Picker("Tipo", selection: $d.tipo) {
                    ForEach(Divida.Tipo.allCases) { Text($0.nome).tag($0) }
                }
            } footer: { Text(d.tipo.explicacao) }
            Section("Saldo devedor hoje") {
                CampoValor(rotulo: "Saldo devedor", texto: $saldoTexto)
                DatePicker("Saldo em", selection: $d.dataBase.comoData, displayedComponents: .date)
            }
            Section {
                TextField("Valor original (opcional)", text: $originalTexto).keyboardType(.decimalPad)
                TextField("Valor da parcela (opcional)", text: $parcelaTexto).keyboardType(.decimalPad)
                TextField("Parcelas restantes (opcional)", text: $restantesTexto).keyboardType(.numberPad)
                if d.tipo != .pessoa {
                    TextField("Juros ao mês, em % (ex.: 3,9)", text: $taxaTexto).keyboardType(.decimalPad)
                }
            } header: {
                Text("Contrato")
            } footer: {
                Text("Deixe em branco o que não souber. Juros em branco ficam \"não informado\", nunca 0%. Saldo devedor é o que falta; a soma das parcelas pode ser maior por causa dos juros.")
            }
            Section("Vencimento") {
                Toggle(d.tipo == .consignado ? "Dia do desconto" : "Tem dia de vencimento", isOn: $temVencimento)
                if temVencimento {
                    Picker("Dia", selection: Binding(get: { d.diaVencimento ?? 10 }, set: { d.diaVencimento = $0 })) {
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Informar o próximo vencimento", isOn: $temPrimeiro)
                    if temPrimeiro {
                        DatePicker("Próximo", selection: Binding(get: { (d.primeiroVencimento ?? .hoje()).data },
                                                                  set: { d.primeiroVencimento = DiaCivil($0) }),
                                   displayedComponents: .date)
                    }
                }
            }
            if d.tipo == .financeira {
                Section {
                    Toggle("Aceita pagar adiantado", isOn: Binding(get: { d.permiteAntecipar ?? false },
                                                                   set: { d.permiteAntecipar = $0 }))
                }
            }
            Section("Nota (opcional)") {
                TextField("Só você vê", text: Binding(get: { d.nota ?? "" }, set: { d.nota = $0.isEmpty ? nil : $0 }),
                          axis: .vertical)
            }
        }
        .onChange(of: temVencimento) { _, ligado in
            if ligado && d.diaVencimento == nil { d.diaVencimento = 10 }
        }
        .onChange(of: temPrimeiro) { _, ligado in
            if ligado && d.primeiroVencimento == nil { d.primeiroVencimento = .hoje() }
        }
    }
}

struct AtualizarSaldoDivida: View {
    let divida: Divida
    @EnvironmentObject private var store: RumoStore
    @State private var texto = ""
    @State private var dia = DiaCivil.hoje()

    var body: some View {
        let saldo = Dinheiro.ler(texto)
        FormularioRumo(titulo: "Saldo atualizado", podeSalvar: saldo != nil) {
            if let saldo { store.atualizarSaldo(divida: divida.id, saldo: saldo, dia: dia) }
        } conteudo: {
            Section {
                CampoValor(rotulo: "Saldo devedor", texto: $texto)
                DatePicker("Consultado em", selection: $dia.comoData, displayedComponents: .date)
            } footer: {
                Text("Use o saldo que aparece no app do credor. Ele passa a ser a nova base; o histórico continua.")
            }
        }
    }
}
