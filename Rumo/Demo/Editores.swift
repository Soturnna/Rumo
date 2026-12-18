import SwiftUI

// MARK: - Peças comuns dos formulários

/// Formulário padrão do Rumo: lista nativa sobre o fundo claro, com Cancelar e Salvar.
struct FormularioRumo<Conteudo: View>: View {
    let titulo: String
    var salvarTitulo = "Salvar"
    var podeSalvar = true
    let salvar: () -> Void
    @ViewBuilder var conteudo: () -> Conteudo
    @Environment(\.dismiss) private var fechar
    @EnvironmentObject private var store: RumoStore

    var body: some View {
        NavigationStack {
            Form { conteudo() }
                .scrollContentBackground(.hidden)
                .background(FundoRumo())
                .navigationTitle(titulo)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                    ToolbarItem(placement: .confirmationAction) {
                        // Só fecha se gravou: se o cofre recusar, o que você digitou continua aqui.
                        Button(salvarTitulo) {
                            store.erro = nil
                            salvar()
                            if store.erro == nil { fechar() }
                        }
                            .fontWeight(.semibold)
                            .disabled(!podeSalvar)
                    }
                }
                .environment(\.timeZone, CalendarioRumo.sp.timeZone)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .alert("Não foi possível salvar", isPresented: Binding(get: { store.erro != nil },
                                                                        set: { if !$0 { store.erro = nil } })) {
                    Button("Tentar de novo") { store.erro = nil; salvar(); if store.erro == nil { fechar() } }
                    Button("Voltar ao formulário", role: .cancel) { store.erro = nil }
                } message: {
                    Text(store.erro ?? "")
                }
        }
        .tint(RumoCor.destaque)
    }
}

/// Campo de valor em reais: aceita "1.234,56"; mostra o erro enquanto o texto não é válido.
struct CampoValor: View {
    let rotulo: String
    @Binding var texto: String

    var valor: Int? { Dinheiro.ler(texto) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("R$").font(.title3.weight(.light)).foregroundStyle(RumoCor.apagado)
                TextField("0,00", text: $texto)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 34, weight: .light).monospacedDigit())
                    .foregroundStyle(RumoCor.texto)
                    .accessibilityLabel(rotulo)
                    .accessibilityIdentifier("campo-valor")
            }
            if !texto.isEmpty && (valor == nil || valor == 0) {
                Text("Valor inválido. Use até duas casas depois da vírgula, como 1.234,56.")
                    .font(.footnote)
                    .foregroundStyle(RumoCor.erro)
            }
        }
    }
}

extension Binding where Value == DiaCivil {
    /// Para o DatePicker, que trabalha com Date.
    var comoData: Binding<Date> {
        Binding<Date>(get: { wrappedValue.data }, set: { wrappedValue = DiaCivil($0) })
    }
}

/// Escolha de conta (some se só existir uma).
struct EscolhaConta: View {
    let rotulo: String
    let contas: [Conta]
    @Binding var selecionada: UUID?

    var body: some View {
        Picker(rotulo, selection: $selecionada) {
            if selecionada == nil { Text("Escolha").tag(UUID?.none) }
            ForEach(contas) { c in Text(c.nome).tag(Optional(c.id)) }
        }
    }
}

struct EscolhaCategoria: View {
    let categorias: [Categoria]
    @Binding var selecionada: UUID?

    var body: some View {
        Picker("Categoria", selection: $selecionada) {
            Text("Sem categoria").tag(UUID?.none)
            ForEach(categorias) { c in Label(c.nome, systemImage: c.icone).tag(Optional(c.id)) }
        }
    }
}

// MARK: - Conta

struct EditorConta: View {
    @EnvironmentObject private var store: RumoStore
    @State private var conta: Conta
    @State private var saldoTexto: String
    private let nova: Bool

    init(conta: Conta? = nil) {
        let c = conta ?? Conta(nome: "", tipo: .corrente)
        _conta = State(initialValue: c)
        _saldoTexto = State(initialValue: conta.map { Dinheiro.campo($0.saldoInicial) } ?? "")
        nova = conta == nil
    }

    private var saldo: Int? { saldoTexto.isEmpty ? 0 : Dinheiro.ler(saldoTexto) }

    var body: some View {
        FormularioRumo(titulo: nova ? "Nova conta" : "Editar conta",
                       podeSalvar: !conta.nome.trimmingCharacters(in: .whitespaces).isEmpty && saldo != nil) {
            var c = conta
            c.saldoInicial = saldo ?? 0
            store.salvarConta(c)
        } conteudo: {
            Section {
                TextField("Nome (ex.: Nubank, Carteira)", text: $conta.nome)
                Picker("Tipo", selection: $conta.tipo) {
                    ForEach(Conta.Tipo.allCases, id: \.self) { Text($0.nome).tag($0) }
                }
            }
            Section {
                CampoValor(rotulo: "Saldo inicial", texto: $saldoTexto)
            } header: {
                Text("Saldo de hoje")
            } footer: {
                Text("É o dinheiro que já está na conta. Não conta como entrada do mês.")
            }
            if !nova {
                Section {
                    Toggle("Arquivar conta", isOn: $conta.arquivada)
                } footer: {
                    Text("Conta arquivada some das escolhas, mas o histórico continua.")
                }
            }
        }
    }
}

// MARK: - Lançamento

struct EditorLancamento: View {
    @EnvironmentObject private var store: RumoStore
    @State private var l: Lancamento
    @State private var valorTexto: String
    @State private var contaID: UUID?
    @State private var confirmarExclusao = false
    @Environment(\.dismiss) private var fechar
    private let novo: Bool

    init(lancamento: Lancamento? = nil, direcao: Direcao = .saida, contaPadrao: UUID? = nil) {
        let base = lancamento ?? Lancamento(direcao: direcao, valor: 0, dia: .hoje(), contaID: contaPadrao ?? UUID(),
                                            forma: .pix, categoriaID: nil, descricao: "")
        _l = State(initialValue: base)
        _valorTexto = State(initialValue: lancamento.map { Dinheiro.campo($0.valor) } ?? "")
        _contaID = State(initialValue: lancamento?.contaID ?? contaPadrao)
        novo = lancamento == nil
    }

    private var valor: Int? { Dinheiro.ler(valorTexto) }
    private var editavel: Bool { l.origem == .manual || l.origem == .previsao }

    var body: some View {
        FormularioRumo(titulo: novo ? (l.direcao == .entrada ? "Nova entrada" : "Novo gasto") : "Lançamento",
                       podeSalvar: editavel && (valor ?? 0) > 0 && contaID != nil) {
            var resultado = l
            resultado.valor = valor ?? 0
            resultado.contaID = contaID ?? l.contaID
            resultado.nota = (l.nota ?? "").isEmpty ? nil : l.nota
            store.salvarLancamento(resultado)
        } conteudo: {
            if novo {
                Section {
                    Picker("Tipo", selection: $l.direcao) {
                        ForEach(Direcao.allCases, id: \.self) { Text($0.nome).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: l.direcao) { _, _ in l.categoriaID = nil }
                }
            }
            Section { CampoValor(rotulo: "Valor", texto: $valorTexto) }
            Section {
                TextField("Descrição", text: $l.descricao)
                DatePicker("Data", selection: $l.dia.comoData, displayedComponents: .date)
                EscolhaConta(rotulo: "Conta", contas: store.estado.contasAtivas, selecionada: $contaID)
                Picker("Forma", selection: $l.forma) {
                    ForEach(FormaPagamento.allCases) { Text($0.nome).tag($0) }
                }
                EscolhaCategoria(categorias: store.estado.categoriasAtivas(l.direcao == .entrada ? .entrada : .gasto),
                                 selecionada: $l.categoriaID)
            }
            .disabled(!editavel)
            Section("Nota (opcional)") {
                TextField("Só você vê", text: Binding(get: { l.nota ?? "" }, set: { l.nota = $0 }), axis: .vertical)
            }
            .disabled(!editavel)
            if !editavel {
                Section {
                    Text(l.origem == .transferencia
                         ? "Faz parte de uma transferência. Para mudar, exclua e registre de novo."
                         : (l.origem == .pagamentoDivida
                            ? "Veio do pagamento de uma dívida. Para desfazer, estorne o pagamento na tela da dívida."
                            : "Veio do pagamento de uma fatura. Para mudar, exclua e registre de novo."))
                        .font(.footnote).foregroundStyle(RumoCor.secundario)
                }
            }
            if !novo {
                Section {
                    Button("Excluir lançamento", role: .destructive) { confirmarExclusao = true }
                }
                .confirmationDialog("Excluir este lançamento?", isPresented: $confirmarExclusao, titleVisibility: .visible) {
                    Button("Excluir", role: .destructive) {
                        store.excluirLancamento(l.id)
                        fechar()
                    }
                } message: {
                    Text(l.origem == .transferencia ? "As duas pontas da transferência serão excluídas. Dá para desfazer logo em seguida."
                                                    : "Dá para desfazer logo em seguida.")
                }
            }
        }
    }
}

// MARK: - Transferência

struct EditorTransferencia: View {
    @EnvironmentObject private var store: RumoStore
    @State private var valorTexto = ""
    @State private var de: UUID?
    @State private var para: UUID?
    @State private var dia = DiaCivil.hoje()

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        FormularioRumo(titulo: "Transferência", salvarTitulo: "Transferir",
                       podeSalvar: valor > 0 && de != nil && para != nil && de != para) {
            if let de, let para { store.transferir(de: de, para: para, valor: valor, dia: dia) }
        } conteudo: {
            Section { CampoValor(rotulo: "Valor", texto: $valorTexto) }
            Section {
                EscolhaConta(rotulo: "De", contas: store.estado.contasAtivas, selecionada: $de)
                EscolhaConta(rotulo: "Para", contas: store.estado.contasAtivas, selecionada: $para)
                DatePicker("Data", selection: $dia.comoData, displayedComponents: .date)
            } footer: {
                Text("Mover dinheiro entre suas contas não é entrada nem gasto: o total não muda.")
            }
        }
    }
}

// MARK: - Agenda

struct EditorPrevisao: View {
    @EnvironmentObject private var store: RumoStore
    @State private var p: Previsao
    @State private var valorTexto: String
    @State private var repetir = false
    private let novo: Bool

    init(previsao: Previsao? = nil, direcao: Direcao = .saida) {
        let base = previsao ?? Previsao(direcao: direcao, valor: 0, dia: DiaCivil.hoje().somandoDias(1), descricao: "")
        _p = State(initialValue: base)
        _valorTexto = State(initialValue: previsao.map { Dinheiro.campo($0.valor) } ?? "")
        novo = previsao == nil
    }

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        FormularioRumo(titulo: novo ? "Agendar" : "Compromisso",
                       podeSalvar: valor > 0 && !p.descricao.trimmingCharacters(in: .whitespaces).isEmpty) {
            if novo && repetir {
                store.criarSerie(SerieMensal(diaAncora: p.dia.dia, inicio: p.dia.competencia, fim: nil, direcao: p.direcao,
                                             valor: valor, descricao: p.descricao, contaID: p.contaID, categoriaID: p.categoriaID))
            } else {
                var resultado = p
                resultado.valor = valor
                store.salvarPrevisao(resultado)
            }
        } conteudo: {
            Section {
                Picker("Tipo", selection: $p.direcao) {
                    ForEach(Direcao.allCases, id: \.self) { Text($0.nome).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section { CampoValor(rotulo: "Valor previsto", texto: $valorTexto) }
            Section {
                TextField("Descrição (ex.: presente, aluguel)", text: $p.descricao)
                DatePicker("Data", selection: $p.dia.comoData, displayedComponents: .date)
                EscolhaConta(rotulo: "Conta (opcional)", contas: store.estado.contasAtivas, selecionada: $p.contaID)
                EscolhaCategoria(categorias: store.estado.categoriasAtivas(p.direcao == .entrada ? .entrada : .gasto),
                                 selecionada: $p.categoriaID)
                if novo { Toggle("Repetir todo mês", isOn: $repetir) }
            } footer: {
                Text(repetir && p.dia.dia > 28
                     ? "Nos meses sem o dia \(p.dia.dia), cai no último dia do mês."
                     : "Agendar não mexe no saldo. Só quando você registrar o que aconteceu.")
            }
        }
    }
}

/// Registrar o que aconteceu (com o valor e a data reais), ou cancelar.
struct DetalhePrevisao: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    let previsao: Previsao
    @State private var valorTexto: String
    @State private var dia: DiaCivil
    @State private var contaID: UUID?
    @State private var forma: FormaPagamento = .pix
    @State private var editar = false

    init(previsao: Previsao) {
        self.previsao = previsao
        _valorTexto = State(initialValue: Dinheiro.campo(previsao.valor))
        _dia = State(initialValue: min(previsao.dia, .hoje()))
        _contaID = State(initialValue: previsao.contaID)
    }

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        FormularioRumo(titulo: previsao.descricao, salvarTitulo: "Registrar",
                       podeSalvar: previsao.estado == .pendente && valor > 0 && contaID != nil) {
            if let contaID { store.efetivar(previsao.id, valor: valor, dia: dia, contaID: contaID, forma: forma) }
        } conteudo: {
            Section {
                LabeledContent("Previsto para", value: previsao.dia.description)
                LabeledContent("Valor previsto", value: Dinheiro.texto(previsao.valor))
                if previsao.dia < .hoje() && previsao.estado == .pendente {
                    Label("Vencido: confira se já aconteceu", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(RumoCor.alerta)
                }
            }
            if previsao.estado == .pendente {
                Section {
                    CampoValor(rotulo: "Valor real", texto: $valorTexto)
                    DatePicker("Data real", selection: $dia.comoData, displayedComponents: .date)
                    EscolhaConta(rotulo: "Conta", contas: store.estado.contasAtivas, selecionada: $contaID)
                    Picker("Forma", selection: $forma) {
                        ForEach(FormaPagamento.allCases) { Text($0.nome).tag($0) }
                    }
                } header: {
                    Text("O que aconteceu de fato")
                } footer: {
                    Text("Registrar cria o lançamento e tira o compromisso da agenda.")
                }
                Section {
                    Button("Editar compromisso") { editar = true }
                    Button("Cancelar compromisso", role: .destructive) {
                        store.cancelarPrevisao(previsao.id)
                        fechar()
                    }
                    if let s = previsao.serieID {
                        Button("Parar de repetir", role: .destructive) {
                            store.encerrarSerie(s)
                            fechar()
                        }
                    }
                }
            } else {
                Section { Text(previsao.estado == .efetivada ? "Já registrado." : "Cancelado.") }
            }
        }
        .sheet(isPresented: $editar) { EditorPrevisao(previsao: previsao) }
    }
}

// MARK: - Cartões

struct EditorCartao: View {
    @EnvironmentObject private var store: RumoStore
    @State private var c: Cartao
    private let novo: Bool

    init(cartao: Cartao? = nil) {
        _c = State(initialValue: cartao ?? Cartao(apelido: "", diaFechamento: 3, diaVencimento: 10))
        novo = cartao == nil
    }

    var body: some View {
        FormularioRumo(titulo: novo ? "Novo cartão" : "Editar cartão",
                       podeSalvar: !c.apelido.trimmingCharacters(in: .whitespaces).isEmpty) {
            store.salvarCartao(c)
        } conteudo: {
            Section {
                TextField("Apelido (ex.: Roxinho)", text: $c.apelido)
            } footer: {
                Text("O app nunca pede nem guarda o número do cartão.")
            }
            Section {
                Picker("Fecha no dia", selection: $c.diaFechamento) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Vence no dia", selection: $c.diaVencimento) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
            } footer: {
                Text("Compra feita no dia do fechamento entra na fatura que fecha. Se o vencimento for num dia menor que o fechamento, ele é no mês seguinte.")
            }
            if !novo {
                Section { Toggle("Arquivar cartão", isOn: $c.arquivado) }
            }
        }
    }
}

struct EditorCompra: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var compra: CompraCartao
    @State private var valorTexto: String
    @State private var cicloManual: Bool
    @State private var confirmarExclusao = false
    private let nova: Bool

    init(compra: CompraCartao? = nil, cartaoID: UUID, tipo: CompraCartao.Tipo = .compra, ciclo: Competencia) {
        let base = compra ?? CompraCartao(cartaoID: cartaoID, tipo: tipo, dia: .hoje(), descricao: "", valorTotal: 0,
                                          parcelas: 1, cicloInicial: ciclo)
        _compra = State(initialValue: base)
        _valorTexto = State(initialValue: compra.map { Dinheiro.campo($0.valorTotal) } ?? "")
        _cicloManual = State(initialValue: false)
        nova = compra == nil
    }

    private var cartao: Cartao? { store.estado.cartao(compra.cartaoID) }

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        let cicloCalculado = cartao.map { Ciclo.de(compra.dia, cartao: $0) } ?? compra.cicloInicial
        let ciclo = cicloManual || !nova ? compra.cicloInicial : cicloCalculado
        FormularioRumo(titulo: compra.tipo == .estorno ? "Estorno" : (nova ? "Compra no cartão" : "Compra"),
                       podeSalvar: valor > 0 && !compra.descricao.trimmingCharacters(in: .whitespaces).isEmpty) {
            var resultado = compra
            resultado.valorTotal = valor
            resultado.cicloInicial = ciclo
            store.salvarCompra(resultado)
        } conteudo: {
            Section { CampoValor(rotulo: compra.tipo == .estorno ? "Valor devolvido" : "Valor total", texto: $valorTexto) }
            Section {
                TextField("Descrição", text: $compra.descricao)
                DatePicker("Data da compra", selection: $compra.dia.comoData, displayedComponents: .date)
                Picker("Cartão", selection: $compra.cartaoID) {
                    ForEach(store.estado.cartoesAtivos) { Text($0.apelido).tag($0.id) }
                }
                if compra.tipo == .compra {
                    Stepper(value: $compra.parcelas, in: 1...48) {
                        Text(compra.parcelas == 1 ? "À vista" : "\(compra.parcelas) parcelas")
                    }
                    EscolhaCategoria(categorias: store.estado.categoriasAtivas(.gasto), selecionada: $compra.categoriaID)
                }
            }
            if compra.tipo == .compra && compra.parcelas > 1 && valor > 0 {
                Section("Parcelas") {
                    let valores = Dinheiro.dividir(valor, em: compra.parcelas)
                    ForEach(Array(valores.enumerated()), id: \.offset) { i, v in
                        LabeledContent("\(i + 1)ª · \(ciclo.deslocar(i).curto)", value: Dinheiro.texto(v))
                    }
                }
            }
            Section {
                LabeledContent("Primeira fatura", value: ciclo.nome)
                if let cartao {
                    LabeledContent("Vence em", value: Ciclo.vencimento(ciclo, cartao: cartao).description)
                }
                Toggle("Escolher outra fatura", isOn: $cicloManual)
                if cicloManual || !nova {
                    Picker("Fatura", selection: $compra.cicloInicial) {
                        ForEach(-2...3, id: \.self) { d in
                            let c = cicloCalculado.deslocar(d)
                            Text(c.nome).tag(c)
                        }
                    }
                }
            } footer: {
                Text("Use quando o banco lançou a compra numa fatura diferente da calculada.")
            }
            if !nova {
                Section {
                    Button("Excluir", role: .destructive) { confirmarExclusao = true }
                }
                .confirmationDialog("Excluir esta compra e todas as parcelas?", isPresented: $confirmarExclusao,
                                    titleVisibility: .visible) {
                    Button("Excluir", role: .destructive) {
                        store.excluirCompra(compra.id)
                        fechar()
                    }
                }
            }
        }
        .onAppear {
            if nova { compra.cicloInicial = cicloCalculado }
        }
    }
}

struct PagarFatura: View {
    @EnvironmentObject private var store: RumoStore
    let fatura: Fatura
    @State private var valorTexto: String
    @State private var contaID: UUID?
    @State private var dia = DiaCivil.hoje()

    init(fatura: Fatura) {
        self.fatura = fatura
        _valorTexto = State(initialValue: Dinheiro.campo(fatura.aberto))
    }

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        FormularioRumo(titulo: "Pagar fatura", salvarTitulo: "Registrar", podeSalvar: valor > 0 && contaID != nil) {
            if let contaID {
                store.pagarFatura(cartaoID: fatura.cartaoID, ciclo: fatura.ciclo, valor: valor, dia: dia, contaID: contaID)
            }
        } conteudo: {
            Section {
                LabeledContent("Fatura de", value: fatura.ciclo.nome)
                LabeledContent("Em aberto", value: Dinheiro.texto(fatura.aberto))
            }
            Section {
                CampoValor(rotulo: "Valor pago", texto: $valorTexto)
                EscolhaConta(rotulo: "Pago com", contas: store.estado.contasAtivas, selecionada: $contaID)
                DatePicker("Data", selection: $dia.comoData, displayedComponents: .date)
            } footer: {
                Text("O dinheiro sai da conta e a fatura diminui. As compras já contaram como gasto, então o pagamento não conta de novo.")
            }
        }
    }
}

// MARK: - Categoria

struct EditorCategoria: View {
    @EnvironmentObject private var store: RumoStore
    @State private var c: Categoria
    private let nova: Bool

    init(categoria: Categoria? = nil) {
        _c = State(initialValue: categoria ?? Categoria(nome: "", tipo: .gasto, icone: "tag"))
        nova = categoria == nil
    }

    var body: some View {
        FormularioRumo(titulo: nova ? "Nova categoria" : "Categoria",
                       podeSalvar: !c.nome.trimmingCharacters(in: .whitespaces).isEmpty) {
            store.salvarCategoria(c)
        } conteudo: {
            Section {
                TextField("Nome", text: $c.nome)
                if nova {
                    Picker("Tipo", selection: $c.tipo) {
                        Text("Gasto").tag(Categoria.Tipo.gasto)
                        Text("Entrada").tag(Categoria.Tipo.entrada)
                    }
                }
            } footer: {
                Text("Renomear mantém todos os lançamentos ligados a ela.")
            }
            if !nova {
                Section { Toggle("Arquivar categoria", isOn: $c.arquivada) }
            }
        }
    }
}
