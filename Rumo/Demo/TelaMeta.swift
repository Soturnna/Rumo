import SwiftUI

/// Etapa 14 · Meta da mudança: quanto precisa, quanto já está reservado, esforço mensal e chegada no ritmo atual.
/// Aporte é reservar parte do saldo (não é gasto e não sai do caixa).
struct TelaMeta: View {
    @EnvironmentObject private var store: RumoStore
    @State private var editar = false
    @State private var movimento: MovimentoMeta.Tipo?
    @State private var simular = false

    private var e: EstadoPessoal { store.estado }

    var body: some View {
        let hoje = DiaCivil.hoje()
        TelaRolavel {
            CabecalhoRumo(titulo: "Meta", subtitulo: "Minha mudança") {
                if e.meta != nil { BotaoRedondo(icone: "pencil", nome: "Editar meta") { editar = true } }
            }
            .padding(.top, RumoEspaco.p)
            if let s = e.situacaoMeta(hoje: hoje), let meta = e.meta {
                conteudo(s, meta, hoje: hoje)
            } else {
                EstadoVazioRumo(icone: "flag.checkered", titulo: "Meta da mudança ainda não definida",
                                texto: "Informe quanto precisa para caução e primeiros aluguéis, frete, móveis e reserva. O app mostra quanto guardar por mês e quando dá para se mudar.")
                BotaoPilula(titulo: "Criar a meta", icone: "plus", estilo: .verde) { editar = true }
            }
        }
        .sheet(isPresented: $editar) { EditorMeta(meta: e.meta) }
        .sheet(item: $movimento) { MovimentarMeta(tipo: $0) }
        .sheet(isPresented: $simular) { SimularMudanca() }
    }

    @ViewBuilder
    private func conteudo(_ s: SituacaoMeta, _ meta: MetaMudanca, hoje: DiaCivil) -> some View {
        let oculto = e.ocultarSaldo
        VStack(alignment: .leading, spacing: 12) {
            Text("Reservado para a mudança").font(.subheadline).foregroundStyle(RumoCor.secundario)
            ValorGrande(centavos: s.reservado, oculto: oculto, tamanho: 46)
            BarraRumo(fracao: s.total > 0 ? min(Double(s.reservado) / Double(s.total), 1) : 0, cor: RumoCor.destaque)
            HStack {
                Text(oculto ? "de R$ ••••" : "de \(Dinheiro.texto(s.total))").font(.footnote).foregroundStyle(RumoCor.secundario)
                Spacer()
                Text(s.atingida ? "meta completa" : (oculto ? "faltam R$ ••••" : "faltam \(Dinheiro.texto(s.restante))"))
                    .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
            }
            Text(oculto ? "Livre nas contas: R$ ••••" : "Livre nas contas (fora da reserva): \(Dinheiro.texto(s.livre))")
                .font(.footnote).foregroundStyle(s.livre < 0 ? RumoCor.erro : RumoCor.secundario)
        }
        .cartaoRumo()

        HStack(spacing: 12) {
            BotaoPilula(titulo: "Reservar", icone: "plus", estilo: .verde) { movimento = .aporte }
            BotaoPilula(titulo: "Tirar", icone: "minus", estilo: .vidro) { movimento = .retirada }
                .disabled(s.reservado <= 0)
        }

        HStack(spacing: 12) {
            bloco("Ritmo", ritmoValor(s.ritmo, oculto), ritmoNota(s.ritmo))
            bloco(prazoTitulo(meta, s), prazoValor(s, oculto), prazoNota(s, oculto))
        }
        if let c = s.chegada, let m = s.mesesAteChegar, !s.atingida {
            Text("No ritmo atual você chega em \(c.nome) (\(m) \(m == 1 ? "mês" : "meses")).")
                .font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.texto)
        } else if !s.atingida {
            Text("Ainda não dá para prever a data: o ritmo de aportes não é positivo ou não há meses completos.")
                .font(.footnote).foregroundStyle(RumoCor.secundario)
        }

        BotaoPilula(titulo: "Simular o que antecipa a mudança", icone: "wand.and.stars", estilo: .escuro) { simular = true }

        TituloSecaoRumo(titulo: "Do que é feita a meta")
        VStack(spacing: 0) {
            parte("Caução e primeiros aluguéis", meta.caucao, "key", oculto)
            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
            parte("Frete", meta.frete, "box.truck", oculto)
            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
            parte("Móveis", meta.moveis, "sofa", oculto)
            Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
            parte("Reserva", meta.reserva, "shield", oculto)
        }
        .padding(.horizontal, 16)
        .vidroClaro(26)

        if !e.movimentosMeta.isEmpty || meta.inicial > 0 {
            TituloSecaoRumo(titulo: "Movimentos")
            VStack(spacing: 0) {
                if meta.inicial > 0 {
                    linhaMov("Já guardado ao criar", meta.criadaEm, meta.inicial, oculto)
                }
                ForEach(e.movimentosMeta.sorted { $0.dia > $1.dia }) { m in
                    linhaMov(m.tipo == .aporte ? "Reservado" : "Tirado da reserva", m.dia, m.assinado, oculto)
                        .contextMenu { Button("Excluir", role: .destructive) { store.excluirMovimentoMeta(m.id) } }
                }
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)
        }
    }

    // MARK: Textos

    private func ritmoValor(_ r: SituacaoMeta.Ritmo, _ oculto: Bool) -> String {
        guard let v = r.valor else { return "—" }
        return oculto ? "R$ ••••/mês" : "\(Dinheiro.texto(v))/mês"
    }
    private func ritmoNota(_ r: SituacaoMeta.Ritmo) -> String {
        switch r {
        case .observado(_, let n, let de, let ate):
            return n == 1 ? "média de \(de.curto)" : "média de \(n) meses (\(de.curto)–\(ate.curto))"
        case .manual: return "hipótese sua (sem meses completos)"
        case .insuficiente: return "informação insuficiente"
        }
    }
    private func prazoTitulo(_ m: MetaMudanca, _ s: SituacaoMeta) -> String {
        guard let a = m.mesAlvo else { return "Mês desejado" }
        return "Para \(a.curto)"
    }
    private func prazoValor(_ s: SituacaoMeta, _ oculto: Bool) -> String {
        switch s.prazo {
        case .semAlvo: return "—"
        case .vencido: return "prazo passou"
        case .mesAtual: return s.restante > 0 ? "é este mês" : "pronto"
        case .futuro:
            guard let m = s.esforcoMensal else { return "pronto" }
            return oculto ? "R$ ••••/mês" : "\(Dinheiro.texto(m))/mês"
        }
    }
    private func prazoNota(_ s: SituacaoMeta, _ oculto: Bool) -> String {
        switch s.prazo {
        case .semAlvo: return "defina em Editar"
        case .vencido: return "escolha outro mês"
        case .mesAtual: return s.restante > 0 ? (oculto ? "faltam R$ ••••" : "faltam \(Dinheiro.texto(s.restante))") : "meta completa"
        case .futuro(let n):
            if let u = s.ultimoMes, let m = s.esforcoMensal, u != m, !oculto { return "\(n) meses · último \(Dinheiro.texto(u))" }
            return "\(n) \(n == 1 ? "mês" : "meses")"
        }
    }

    private func bloco(_ titulo: String, _ valor: String, _ nota: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.footnote).foregroundStyle(RumoCor.secundario)
            Text(valor).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(nota).font(.caption).foregroundStyle(RumoCor.secundario).lineLimit(2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vidroClaro(24)
        .accessibilityElement(children: .combine)
    }

    private func parte(_ nome: String, _ valor: Int, _ icone: String, _ oculto: Bool) -> some View {
        HStack(spacing: 12) {
            IconeLista(icone: icone)
            Text(nome).font(.body).foregroundStyle(RumoCor.texto)
            Spacer()
            Text(oculto ? "R$ ••••" : Dinheiro.texto(valor)).font(.body.weight(.medium).monospacedDigit()).foregroundStyle(RumoCor.texto)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func linhaMov(_ titulo: String, _ dia: DiaCivil, _ valor: Int, _ oculto: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.subheadline).foregroundStyle(RumoCor.texto)
                Text(dia.description).font(.caption).foregroundStyle(RumoCor.secundario)
            }
            Spacer()
            Text(oculto ? "R$ ••••" : Dinheiro.texto(valor, sinal: true)).font(.subheadline.monospacedDigit())
                .foregroundStyle(valor < 0 ? RumoCor.erro : RumoCor.texto)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

extension MovimentoMeta.Tipo: Identifiable { var id: String { rawValue } }

struct EditorMeta: View {
    let meta: MetaMudanca?
    @EnvironmentObject private var store: RumoStore
    @State private var caucao: String
    @State private var frete: String
    @State private var moveis: String
    @State private var reserva: String
    @State private var inicial: String
    @State private var ritmoManual: String
    @State private var temAlvo: Bool
    @State private var alvo: Date

    init(meta: MetaMudanca?) {
        self.meta = meta
        func campo(_ v: Int?) -> String { (v ?? 0) > 0 ? Dinheiro.campo(v!) : "" }
        _caucao = State(initialValue: campo(meta?.caucao))
        _frete = State(initialValue: campo(meta?.frete))
        _moveis = State(initialValue: campo(meta?.moveis))
        _reserva = State(initialValue: campo(meta?.reserva))
        _inicial = State(initialValue: campo(meta?.inicial))
        _ritmoManual = State(initialValue: meta?.ritmoManual.map { Dinheiro.campo($0) } ?? "")
        _temAlvo = State(initialValue: meta?.mesAlvo != nil)
        let alvoPadrao = (meta?.mesAlvo ?? DiaCivil.hoje().competencia.deslocar(6)).dia(1)
        _alvo = State(initialValue: alvoPadrao.data)
    }

    private func v(_ t: String) -> Int? { t.isEmpty ? 0 : Dinheiro.ler(t) }

    var body: some View {
        let valores = [caucao, frete, moveis, reserva, inicial].map(v)
        let validos = valores.allSatisfy { $0 != nil } && (ritmoManual.isEmpty || Dinheiro.ler(ritmoManual) != nil)
        let total = valores.prefix(4).compactMap { $0 }.reduce(0, +)
        FormularioRumo(titulo: meta == nil ? "Nova meta" : "Editar meta", podeSalvar: validos && total > 0) {
            let criada = meta?.criadaEm ?? .hoje()
            store.salvarMeta(MetaMudanca(caucao: valores[0] ?? 0, frete: valores[1] ?? 0, moveis: valores[2] ?? 0,
                                         reserva: valores[3] ?? 0,
                                         mesAlvo: temAlvo ? DiaCivil(alvo).competencia : nil,
                                         inicial: valores[4] ?? 0, criadaEm: criada,
                                         ritmoManual: ritmoManual.isEmpty ? nil : Dinheiro.ler(ritmoManual)))
        } conteudo: {
            Section("Quanto precisa") {
                linha("Caução e primeiros aluguéis", $caucao)
                linha("Frete", $frete)
                linha("Móveis", $moveis)
                linha("Reserva", $reserva)
                HStack { Text("Total"); Spacer(); Text(Dinheiro.texto(total)).monospacedDigit().fontWeight(.semibold) }
            }
            Section {
                Toggle("Tenho um mês em mente", isOn: $temAlvo)
                if temAlvo { DatePicker("Mês desejado", selection: $alvo, displayedComponents: .date) }
            }
            Section {
                linha("Já guardado hoje", $inicial)
            } footer: {
                Text("O que já está separado para a mudança. Fica reservado dentro do saldo das contas, sem sair do caixa.")
            }
            Section {
                linha("Ritmo estimado por mês (opcional)", $ritmoManual)
            } footer: {
                Text("Hipótese sua, usada só até existir um mês completo de aportes registrados.")
            }
        }
    }

    private func linha(_ rotulo: String, _ texto: Binding<String>) -> some View {
        HStack {
            Text(rotulo)
            Spacer()
            TextField("0,00", text: texto)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 130)
                .accessibilityLabel(rotulo)
        }
    }
}

struct MovimentarMeta: View {
    let tipo: MovimentoMeta.Tipo
    @EnvironmentObject private var store: RumoStore
    @State private var valorTexto = ""
    @State private var dia = DiaCivil.hoje()

    var body: some View {
        let valor = Dinheiro.ler(valorTexto) ?? 0
        let reservado = store.estado.reservadoMeta
        FormularioRumo(titulo: tipo == .aporte ? "Reservar para a mudança" : "Tirar da reserva",
                       podeSalvar: valor > 0 && (tipo == .aporte || valor <= reservado)) {
            store.movimentarMeta(tipo, valor: valor, dia: dia)
        } conteudo: {
            Section { CampoValor(rotulo: "Valor", texto: $valorTexto) }
            Section {
                DatePicker("Data", selection: $dia.comoData, displayedComponents: .date)
            } footer: {
                Text(tipo == .aporte
                     ? "Separa parte do saldo que você já tem. O saldo das contas não muda; muda o quanto está livre."
                     : "Volta para o saldo livre. Reservado hoje: \(Dinheiro.texto(reservado)).")
            }
        }
    }
}
