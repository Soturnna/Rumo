import Foundation

/// Uma sugestão automática: "este gasto costuma ser de Fulano".
struct Sugestao: Identifiable, Hashable {
    var lancamento: Lancamento
    var familiar: Familiar
    /// Em quantos meses anteriores a mesma loja foi dessa pessoa.
    var vezes: Int
    var id: String { lancamento.id }
}

/// O estado do app: cartões, compras, família, divisões e o histórico do Desfazer.
@MainActor
final class FamilyStore: ObservableObject {
    @Published private(set) var financas: DadosFinanceiros
    @Published private(set) var familia: DadosFamilia
    @Published private(set) var modoExemplo: Bool
    /// A última ação, mostrada no aviso com o botão Desfazer. Some só quando a
    /// pessoa fecha o aviso ou faz outra coisa (nunca por tempo).
    @Published var avisoDesfazer: Acao?
    @Published var mesSelecionado: String

    /// Memória no modo de exemplo; cofre cifrado com faturas de verdade.
    private var persistencia: Persistencia

    init(persistencia: Persistencia = PersistenciaCofre(), exemplo: Bool? = nil, agora: Date = Date()) {
        // Quem usava a conexão antiga com o banco já tem dados de verdade no cofre:
        // eles ficam, e as chaves da conexão são apagadas.
        if exemplo == nil, ConexaoAntiga.existe {
            UserDefaults.standard.set(true, forKey: SettingsKey.dadosReais)
            ConexaoAntiga.apagar()
        }
        let usarExemplo = exemplo ?? !UserDefaults.standard.bool(forKey: SettingsKey.dadosReais)
        modoExemplo = usarExemplo
        if usarExemplo {
            self.persistencia = PersistenciaMemoria()
            financas = SampleData.financas(agora: agora)
            var f = SampleData.familia()
            f.divisoes = SampleData.divisoesHistorico()
            familia = f
        } else {
            self.persistencia = persistencia
            financas = persistencia.carregarFinancas() ?? DadosFinanceiros()
            var f = persistencia.carregarFamilia() ?? DadosFamilia()
            if !f.familiares.contains(where: \.ehTitular) {
                f.familiares.insert(Familiar(nome: "Eu", corHex: Familiar.corTitular, ehTitular: true), at: 0)
            }
            familia = f
        }
        mesSelecionado = BillCycle.mesAtual(diaFechamento: nil, hoje: agora)
        mesSelecionado = mesPadrao(agora: agora)
    }

    // MARK: Leitura

    var familiares: [Familiar] { familia.familiares }
    var titular: Familiar? { familia.familiares.first(where: \.ehTitular) }
    /// Quem deve dinheiro a ela (todos menos a titular).
    var parentes: [Familiar] { familia.familiares.filter { !$0.ehTitular } }
    var cartoes: [Cartao] { financas.cartoes }

    func familiar(_ id: UUID) -> Familiar? { familia.familiares.first { $0.id == id } }

    func config(_ cartao: Cartao) -> CartaoConfig {
        if let c = familia.configCartoes[cartao.id] { return c }
        let i = financas.cartoes.firstIndex(of: cartao) ?? 0
        return CartaoConfig(apelido: cartao.nomeBanco,
                            corHex: ["#6B3A9E", "#1E1E1E", "#1F5FA8", "#B23A3A"][i % 4],
                            diaFechamento: nil)
    }

    func cartao(_ id: String) -> Cartao? { financas.cartoes.first { $0.id == id } }

    /// Dia de fechamento: o que ela escolheu ou o do banco.
    func diaFechamento(_ c: Cartao) -> Int? { config(c).diaFechamento ?? c.diaFechamentoBanco }
    /// Dia de vencimento: o que ela escolheu ou o do banco.
    func diaVencimento(_ c: Cartao) -> Int? { config(c).diaVencimento ?? c.diaVencimentoBanco }

    /// Quando vence a fatura do cartão naquele mês ("AAAA-MM" é o mês do vencimento).
    /// A data que ela escolheu vale mais; sem ela, a do banco.
    func vencimento(cartaoID: String, mes: String? = nil) -> Date? {
        let m = mes ?? mesSelecionado
        guard let c = cartao(cartaoID) else { return nil }
        if config(c).diaVencimento == nil,
           let doBanco = financas.faturas?.first(where: { $0.cartaoID == cartaoID && $0.mes == m }) {
            return doBanco.vencimento
        }
        guard let dia = diaVencimento(c) else { return nil }
        let partes = m.split(separator: "-").compactMap { Int($0) }
        guard partes.count == 2,
              let inicio = BillCycle.calendario.date(from: DateComponents(year: partes[0], month: partes[1], day: 1)),
              let dias = BillCycle.calendario.range(of: .day, in: .month, for: inicio)?.count
        else { return nil }
        return BillCycle.calendario.date(from: DateComponents(year: partes[0], month: partes[1], day: min(dia, dias)))
    }

    /// O mês da fatura que ainda vai vencer (a aberta), não a que já foi paga.
    /// 1. pelo calendário: a fatura que recebe as compras de hoje, em cada cartão;
    ///    fica a mais próxima, pois é a próxima conta a pagar;
    /// 2. compras ainda em aberto (o banco marca como pendentes) mostram a fatura
    ///    aberta mesmo sem dia de fechamento conhecido; valem se não forem de antes do calendário.
    func mesPadrao(agora: Date = Date()) -> String {
        let hoje = BillCycle.calendario.startOfDay(for: agora)
        let porCartao = financas.cartoes.compactMap { c -> String? in
            // Com as faturas fechadas do banco: a que ainda não venceu ou, se todas
            // já venceram, a seguinte à última (a aberta).
            // Faturas por arquivo: a primeira que vence deste mês em diante, senão a última.
            let importadas = (financas.importacoes ?? []).filter { $0.cartaoID == c.id }.map(\.mes)
            if let ultima = importadas.max() {
                let esteMes = BillCycle.mesAtual(diaFechamento: nil, hoje: agora)
                return importadas.filter { $0 >= esteMes }.min() ?? ultima
            }
            let fechadas = (financas.faturas ?? []).filter { $0.cartaoID == c.id }
            if let ultima = fechadas.map(\.mes).max() {
                return fechadas.filter { $0.vencimento >= hoje }.map(\.mes).min()
                    ?? BillCycle.deslocar(ultima, por: 1)
            }
            guard let fecha = diaFechamento(c) else { return nil }
            return BillCycle.mesAtual(diaFechamento: fecha, diaVencimento: diaVencimento(c), hoje: agora)
        }
        let calendario = porCartao.min() ?? BillCycle.mesAtual(diaFechamento: nil, hoje: agora)
        let abertos = financas.lancamentos.filter(\.pendente).map(\.mesFatura).filter { $0 >= calendario }
        return porCartao.isEmpty ? (abertos.min() ?? calendario) : calendario
    }

    func lancamentos(cartaoID: String? = nil, mes: String? = nil) -> [Lancamento] {
        let m = mes ?? mesSelecionado
        return (financas.lancamentos + parcelasPrevistas())
            .filter { $0.mesFatura == m && (cartaoID == nil || $0.cartaoID == cartaoID) }
            .sorted { $0.data > $1.data }
    }

    /// Parcelas que ainda vão cair nas próximas faturas. Para cada compra parcelada,
    /// parte da última parcela que o banco já lançou e repete o valor nos meses seguintes.
    /// Calculadas na hora, nunca salvas: quando o banco lança a parcela, ela some daqui.
    func parcelasPrevistas() -> [Lancamento] {
        // Faturas já fechadas não recebem previsão: lá vale o que o banco lançou.
        var ultimaFechada: [String: String] = [:]
        for f in financas.faturas ?? [] where f.mes > (ultimaFechada[f.cartaoID] ?? "") {
            ultimaFechada[f.cartaoID] = f.mes
        }
        // Fatura trazida por arquivo: vale o arquivo, sem previsão por cima.
        let importadas = Set((financas.importacoes ?? []).map { "\($0.cartaoID)|\($0.mes)" })
        // Parcelas que o banco já lançou, para não prever de novo.
        let jaLancadas = Set(financas.lancamentos.compactMap { l -> String? in
            guard let p = l.parcela, let n = l.totalParcelas else { return nil }
            return "\(l.cartaoID)|\(TextMatch.chave(l.descricao))|\(n)|\(p)"
        })
        var ultima: [String: Lancamento] = [:]
        for l in financas.lancamentos {
            guard let p = l.parcela, let n = l.totalParcelas, n > 1, p >= 1, p <= n, n <= 72 else { continue }
            let grupo = "\(l.cartaoID)|\(TextMatch.chave(l.descricao))|\(l.valorCentavos)|\(n)"
            if let atual = ultima[grupo], (atual.parcela ?? 0) >= p { continue }
            ultima[grupo] = l
        }
        return ultima.values.flatMap { l -> [Lancamento] in
            guard let p = l.parcela, let n = l.totalParcelas, p < n else { return [] }
            return (p + 1...n).compactMap { j -> Lancamento? in
                let mes = BillCycle.deslocar(l.mesFatura, por: j - p)
                if let fechada = ultimaFechada[l.cartaoID], mes <= fechada { return nil }
                if importadas.contains("\(l.cartaoID)|\(mes)") { return nil }
                if jaLancadas.contains("\(l.cartaoID)|\(TextMatch.chave(l.descricao))|\(n)|\(j)") { return nil }
                var futura = l
                futura.id = "\(l.id)#prevista\(j)"
                futura.parcela = j
                futura.mesFatura = mes
                futura.pendente = true
                futura.origemPrevisao = l.id
                return futura
            }
        }
    }

    func semDono(cartaoID: String? = nil, mes: String? = nil) -> [Lancamento] {
        lancamentos(cartaoID: cartaoID, mes: mes).filter { divisao(de: $0.id) == nil }
    }

    /// A parcela prevista segue a divisão da compra de origem (mesmo valor por parcela).
    func divisao(de lancamentoID: String) -> Divisao? {
        familia.divisoes[lancamentoID] ?? familia.divisoes[Self.idReal(lancamentoID)]
    }

    /// "abc#prevista3" → "abc". Ids reais voltam iguais.
    static func idReal(_ id: String) -> String {
        guard let r = id.range(of: "#prevista") else { return id }
        return String(id[..<r.lowerBound])
    }

    func totalFatura(cartaoID: String, mes: String? = nil) -> Int {
        lancamentos(cartaoID: cartaoID, mes: mes).reduce(0) { $0 + $1.valorCentavos }
    }

    /// Total que o banco cobrou nessa fatura, se ela já fechou.
    func totalDoBanco(cartaoID: String, mes: String? = nil) -> Int? {
        let m = mes ?? mesSelecionado
        return financas.faturas?.first { $0.cartaoID == cartaoID && $0.mes == m }?.totalCentavos
    }

    func lancamento(_ id: String) -> Lancamento? {
        financas.lancamentos.first { $0.id == id } ?? parcelasPrevistas().first { $0.id == id }
    }

    /// Texto curto de quem paga: "João", "João e Maria", "Você".
    func donos(de lancamentoID: String) -> String? {
        guard let d = divisao(de: lancamentoID) else { return nil }
        let nomes = d.partes.compactMap { familiar($0.familiarID) }.map { $0.ehTitular ? "você" : $0.nome }
        switch nomes.count {
        case 0: return nil
        case 1: return nomes[0]
        default: return nomes.dropLast().joined(separator: ", ") + " e " + nomes.last!
        }
    }

    // MARK: Resumo do mês

    func resumo(mes: String? = nil) -> [ResumoPessoa] {
        let m = mes ?? mesSelecionado
        let doMes = lancamentos(mes: m)
        return parentes.map { p in
            var porCartao: [String: Int] = [:]
            for l in doMes {
                if let v = divisao(de: l.id)?.valor(de: p.id), v != 0 {
                    porCartao[l.cartaoID, default: 0] += v
                }
            }
            let total = porCartao.values.reduce(0, +)
            let pago = familia.acertos.contains { $0.familiarID == p.id && $0.mes == m }
            return ResumoPessoa(familiar: p, totalCentavos: total, porCartao: porCartao, pago: pago)
        }
        .sorted { $0.totalCentavos > $1.totalCentavos }
    }

    func totalTitular(mes: String? = nil) -> Int {
        guard let eu = titular else { return 0 }
        return lancamentos(mes: mes).reduce(0) { $0 + (divisao(de: $1.id)?.valor(de: eu.id) ?? 0) }
    }

    func totalAReceber(mes: String? = nil) -> Int {
        resumo(mes: mes).filter { !$0.pago }.reduce(0) { $0 + $1.totalCentavos }
    }

    // MARK: Sugestões pelo histórico

    /// Para cada gasto sem dono, procura a mesma loja em meses anteriores.
    /// Sugere a pessoa que ficou com ela em pelo menos 2 vezes e na maioria delas.
    func sugestoes(mes: String? = nil) -> [Sugestao] {
        let m = mes ?? mesSelecionado
        var donosPorLoja: [String: [UUID]] = [:]
        for l in financas.lancamentos where l.mesFatura < m {
            guard let d = familia.divisoes[l.id], d.partes.count == 1 else { continue }
            let chave = TextMatch.chave(l.descricao)
            guard !chave.isEmpty else { continue }
            donosPorLoja[chave, default: []].append(d.partes[0].familiarID)
        }
        return semDono(mes: m).compactMap { l in
            guard let donos = donosPorLoja[TextMatch.chave(l.descricao)], donos.count >= 2 else { return nil }
            let contagem = Dictionary(donos.map { ($0, 1) }, uniquingKeysWith: +)
            guard let top = contagem.max(by: { $0.value < $1.value }),
                  top.value >= 2, Double(top.value) / Double(donos.count) > 0.6,
                  let pessoa = familiar(top.key) else { return nil }
            return Sugestao(lancamento: l, familiar: pessoa, vezes: top.value)
        }
    }

    // MARK: Ações (todas podem ser desfeitas)

    func atribuir(_ l: Lancamento, a pessoa: Familiar, origem: OrigemDivisao = .manual) {
        let nova = Divisao(lancamentoID: l.id, modo: .unico,
                           partes: SplitCalculator.unico(total: l.valorCentavos, para: pessoa.id),
                           origem: origem, criadoEm: Date())
        let quem = pessoa.ehTitular ? "você" : pessoa.nome
        aplicar(nova, em: l, descricao: "\(l.descricao) agora é de \(quem).")
    }

    @discardableResult
    func dividir(_ l: Lancamento, modo: ModoDivisao, partes: [Parte], origem: OrigemDivisao = .manual) -> Bool {
        guard SplitCalculator.valida(partes, total: l.valorCentavos),
              partes.allSatisfy({ familiar($0.familiarID) != nil }) else { return false }
        let nova = Divisao(lancamentoID: l.id, modo: partes.count == 1 ? .unico : modo,
                           partes: partes, origem: origem, criadoEm: Date())
        let nomes = partes.compactMap { familiar($0.familiarID) }.map { $0.ehTitular ? "você" : $0.nome }
        let texto = nomes.count > 1
            ? "\(l.descricao) foi dividido entre \(nomes.dropLast().joined(separator: ", ")) e \(nomes.last!)."
            : "\(l.descricao) agora é de \(nomes.first ?? "")."
        aplicar(nova, em: l, descricao: texto)
        return true
    }

    func removerDivisao(_ l: Lancamento) {
        guard divisao(de: l.id) != nil else { return }
        aplicar(nil, em: l, descricao: "\(l.descricao) ficou sem dono.")
    }

    private func aplicar(_ nova: Divisao?, em l: Lancamento, descricao: String) {
        // Parcela prevista: a escolha vale para a compra parcelada inteira.
        let id = l.origemPrevisao ?? l.id
        var nova = nova
        nova?.lancamentoID = id
        let antes = familia.divisoes[id]
        familia.divisoes[id] = nova
        registrar(Acao(id: UUID(), tipo: .divisao, descricao: descricao, data: Date(),
                       lancamentoID: id, divisaoAntes: antes, divisaoDepois: nova))
    }

    func marcarPago(_ pessoa: Familiar, mes: String? = nil) {
        let m = mes ?? mesSelecionado
        guard !familia.acertos.contains(where: { $0.familiarID == pessoa.id && $0.mes == m }) else { return }
        let acerto = Acerto(familiarID: pessoa.id, mes: m, pagoEm: Date())
        familia.acertos.append(acerto)
        registrar(Acao(id: UUID(), tipo: .acerto, descricao: "\(pessoa.nome) já pagou.", data: Date(),
                       acertoAntes: nil, acertoDepois: acerto, familiarID: pessoa.id, mes: m))
    }

    func desmarcarPago(_ pessoa: Familiar, mes: String? = nil) {
        let m = mes ?? mesSelecionado
        guard let antes = familia.acertos.first(where: { $0.familiarID == pessoa.id && $0.mes == m }) else { return }
        familia.acertos.removeAll { $0.familiarID == pessoa.id && $0.mes == m }
        registrar(Acao(id: UUID(), tipo: .acerto, descricao: "\(pessoa.nome) voltou para a lista de quem deve.",
                       data: Date(), acertoAntes: antes, acertoDepois: nil, familiarID: pessoa.id, mes: m))
    }

    private func registrar(_ acao: Acao) {
        familia.historico.append(acao)
        if familia.historico.count > DadosFamilia.limiteHistorico {
            familia.historico.removeFirst(familia.historico.count - DadosFamilia.limiteHistorico)
        }
        avisoDesfazer = acao
        salvarFamilia()
    }

    /// Desfaz a ação mais recente (a do aviso). Desfazer não entra no histórico.
    func desfazerUltima() {
        guard let acao = familia.historico.popLast() else { return }
        switch acao.tipo {
        case .divisao:
            if let id = acao.lancamentoID { familia.divisoes[id] = acao.divisaoAntes }
        case .acerto:
            if let pessoa = acao.familiarID, let m = acao.mes {
                familia.acertos.removeAll { $0.familiarID == pessoa && $0.mes == m }
                if let antes = acao.acertoAntes { familia.acertos.append(antes) }
            }
        }
        avisoDesfazer = nil
        salvarFamilia()
    }

    func fecharAviso() { avisoDesfazer = nil }

    // MARK: Família e cartões

    func salvarFamiliar(_ f: Familiar) {
        var limpo = f
        limpo.nome = Self.limparNome(f.nome)
        guard !limpo.nome.isEmpty else { return }
        if let i = familia.familiares.firstIndex(where: { $0.id == f.id }) {
            familia.familiares[i] = limpo
        } else {
            familia.familiares.append(limpo)
        }
        salvarFamilia()
    }

    /// Só remove quem não tem nenhum gasto. Devolve false se tiver.
    func removerFamiliar(_ f: Familiar) -> Bool {
        guard !f.ehTitular else { return false }
        let temGasto = familia.divisoes.values.contains { $0.partes.contains { $0.familiarID == f.id } }
        guard !temGasto else { return false }
        familia.familiares.removeAll { $0.id == f.id }
        salvarFamilia()
        return true
    }

    func salvarConfig(_ config: CartaoConfig, para cartao: Cartao) {
        var c = config
        c.apelido = Self.limparNome(c.apelido)
        if c.apelido.isEmpty { c.apelido = cartao.nomeBanco }
        if let d = c.diaFechamento, !(1...31).contains(d) { c.diaFechamento = nil }
        if let d = c.diaVencimento, !(1...31).contains(d) { c.diaVencimento = nil }
        familia.configCartoes[cartao.id] = c
        salvarFamilia()
    }

    /// Nomes digitados: sem caracteres de controle, até 30 letras.
    static func limparNome(_ texto: String) -> String {
        let semControle = texto.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        return String(String.UnicodeScalarView(semControle))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(30)
            .description
    }

    private func salvarFamilia() {
        persistencia.salvar(familia)
    }

    // MARK: Fatura importada (OFX, CSV ou prints)

    /// A importação já feita para esse cartão e mês, se houver (será substituída).
    func importacao(cartaoID: String, mes: String) -> FaturaImportada? {
        financas.importacoes?.first { $0.cartaoID == cartaoID && $0.mes == mes }
    }

    struct ResultadoImportacao: Equatable {
        var cartaoID: String
        var novas: Int
        var mantidas: Int
        var removidas: Int
    }

    /// Põe as compras do arquivo na fatura `mes` do cartão, SUBSTITUINDO o que havia
    /// nessa fatura. Quem paga cada compra é mantido quando a mesma compra (data,
    /// valor, loja, parcela) continua no arquivo. `cartaoID` nil cria um cartão novo.
    @discardableResult
    func importar(_ arquivo: FaturaArquivo, cartaoID: String?, nomeNovoCartao: String = "",
                  mes: String, agora: Date = Date()) -> ResultadoImportacao? {
        guard BillCycle.valido(mes), !arquivo.compras.isEmpty else { return nil }
        if modoExemplo { sairDoExemplo() }

        let idCartao: String
        if let cartaoID, financas.cartoes.contains(where: { $0.id == cartaoID }) {
            idCartao = cartaoID
        } else {
            idCartao = "arq-" + UUID().uuidString
            let nome = Self.limparNome(nomeNovoCartao)
            financas.cartoes.append(Cartao(id: idCartao, itemId: nil,
                                           nomeBanco: nome.isEmpty ? "Cartão \(financas.cartoes.count + 1)" : nome,
                                           final4: arquivo.final4, diaFechamentoBanco: nil))
        }

        // Ids estáveis: o mesmo arquivo importado de novo gera os mesmos ids.
        var vistos: [String: Int] = [:]
        let novos: [Lancamento] = arquivo.compras.map { c in
            var l = Lancamento(id: "", cartaoID: idCartao, data: c.data, descricao: c.descricao,
                               valorCentavos: c.valorCentavos, parcela: c.parcela, totalParcelas: c.totalParcelas,
                               mesFatura: mes, pendente: false)
            let base = c.idBanco.map { "ofx|\($0)" } ?? l.impressaoDigital
            let n = vistos[base, default: 0]
            vistos[base] = n + 1
            l.id = "imp|\(idCartao)|\(mes)|\(base)|\(n)"
            return l
        }

        let antigos = financas.lancamentos.filter { $0.cartaoID == idCartao && $0.mesFatura == mes }
        let idsNovos = Set(novos.map(\.id))
        var livres: [String: [String]] = [:]
        for n in novos { livres[n.impressaoDigital, default: []].append(n.id) }
        var mantidas = 0, removidas = 0
        for antigo in antigos {
            if idsNovos.contains(antigo.id) { if familia.divisoes[antigo.id] != nil { mantidas += 1 }; continue }
            guard let d = familia.divisoes.removeValue(forKey: antigo.id) else { continue }
            if var fila = livres[antigo.impressaoDigital], !fila.isEmpty {
                let destino = fila.removeFirst()
                livres[antigo.impressaoDigital] = fila
                var nova = d
                nova.lancamentoID = destino
                familia.divisoes[destino] = nova
                mantidas += 1
            } else {
                removidas += 1
            }
        }

        financas.lancamentos.removeAll { $0.cartaoID == idCartao && $0.mesFatura == mes }
        financas.lancamentos = (financas.lancamentos + novos).sorted { $0.data > $1.data }
        var registros = (financas.importacoes ?? []).filter { !($0.cartaoID == idCartao && $0.mes == mes) }
        registros.append(FaturaImportada(cartaoID: idCartao, mes: mes, importadoEm: agora, quantidade: novos.count,
                                         totalCentavos: arquivo.totalCentavos, formato: arquivo.formato.rawValue))
        financas.importacoes = registros
        persistencia.salvar(financas)
        salvarFamilia()
        mesSelecionado = mes
        return ResultadoImportacao(cartaoID: idCartao, novas: novos.count, mantidas: mantidas, removidas: removidas)
    }

    /// Primeiro arquivo importado: troca os dados de exemplo pelo cofre (vazio ou o que já havia).
    private func sairDoExemplo() {
        UserDefaults.standard.set(true, forKey: SettingsKey.dadosReais)
        modoExemplo = false
        avisoDesfazer = nil
        let p = PersistenciaCofre()
        financas = p.carregarFinancas() ?? DadosFinanceiros()
        var f = p.carregarFamilia() ?? DadosFamilia()
        if !f.familiares.contains(where: \.ehTitular) {
            f.familiares.insert(Familiar(nome: "Eu", corHex: Familiar.corTitular, ehTitular: true), at: 0)
        }
        familia = f
        persistencia = p
    }

    /// Apaga o cofre e volta ao modo de exemplo.
    func apagarTudo() async {
        ConexaoAntiga.apagar()
        UserDefaults.standard.set(false, forKey: SettingsKey.dadosReais)
        PersistenciaCofre().apagarTudo()
        persistencia = PersistenciaMemoria()
        modoExemplo = true
        financas = SampleData.financas()
        var f = SampleData.familia()
        f.divisoes = SampleData.divisoesHistorico()
        familia = f
        avisoDesfazer = nil
        mesSelecionado = mesPadrao()
    }
}
