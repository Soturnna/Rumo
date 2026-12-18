import XCTest
@testable import Rumo

private func dia(_ a: Int, _ m: Int, _ d: Int) -> DiaCivil { DiaCivil(ano: a, mes: m, dia: d) }

// MARK: - Etapa 18 · Privacidade

final class PrivacidadeTests: XCTestCase {
    private let hoje = dia(2026, 12, 13)

    func testSentinelasNaoAparecemNoRelatorioNemNoNomeDoArquivo() throws {
        let (e, sentinelas) = AmostraPrivacidade.estado(hoje: hoje)
        let c = try RelatorioMD.gerar(e, competencia: hoje.competencia, corte: hoje, mapa: MapaCodigos(semente: 1))
        for s in sentinelas + ["12345-6", "Loja Sentinela", "Sentinela"] {
            XCTAssertFalse(c.texto.localizedCaseInsensitiveContains(s), "vazou: \(s)")
        }
        XCTAssertEqual(RelatorioMD.nomeArquivo(hoje.competencia), "Rumo-2026-12.md")
    }

    func testMesmoCredorMesmoCodigo() {
        let m = MapaCodigos(semente: 3)
        let id = UUID().uuidString
        XCTAssertEqual(m.codigo(.credor, id), m.codigo(.credor, id))
        XCTAssertNotEqual(m.codigo(.credor, id), m.codigo(.credor, UUID().uuidString))
        XCTAssertTrue(m.codigo(.cartao, id).hasPrefix("C"))
    }

    func testFiltroRemoveDadosPessoaisQueEscapem() throws {
        let c = try FiltroSaida.liberar("cpf 123.456.789-09 tel (31) 99876-5432 a@b.com conta 1234567 https://x.y")
        for s in ["123.456.789-09", "99876-5432", "a@b.com", "1234567", "https"] { XCTAssertFalse(c.texto.contains(s)) }
        XCTAssertThrowsError(try FiltroSaida.liberar("<script>x</script>"))
    }

    @MainActor
    func testRegistroQueFalhaBloqueiaASaida() {
        let armazem = ArmazemMemoria()
        let store = RumoStore(armazem: armazem, hoje: { dia(2026, 12, 13) })
        XCTAssertTrue(store.registrarEnvio(.relatorioArquivo, escopo: "2026-12", .tentativa))
        XCTAssertEqual(store.estado.registrosEnvio.last?.resultado, .tentativa)
        armazem.falharAoSalvar = true
        XCTAssertFalse(store.registrarEnvio(.relatorioArquivo, escopo: "2026-12", .tentativa))
        // Registro não entra no Desfazer e não guarda texto livre.
        XCTAssertFalse(store.podeDesfazer)
        armazem.falharAoSalvar = false
        XCTAssertTrue(store.registrarEnvio(.relatorioTexto, escopo: "abc2026-12 nome", .cancelado))
        XCTAssertEqual(store.estado.registrosEnvio.last?.escopo, "2026-12")
    }
}

// MARK: - Etapa 19 · Relatório

final class RelatorioMDTests: XCTestCase {
    private let hoje = dia(2026, 12, 13)

    func testDeterministicoESeteSecoesEmOrdemMesmoVazio() throws {
        let vazio = EstadoPessoal()
        let a = try RelatorioMD.gerar(vazio, competencia: hoje.competencia, corte: hoje, mapa: MapaCodigos(semente: 9))
        let b = try RelatorioMD.gerar(vazio, competencia: hoje.competencia, corte: hoje, mapa: MapaCodigos(semente: 9))
        XCTAssertEqual(a.dados, b.dados)
        let titulos = a.texto.split(separator: "\n").filter { $0.hasPrefix("## ") }.map { String($0.dropFirst(3)) }
        XCTAssertEqual(titulos, RelatorioMD.secoes)
        XCTAssertTrue(a.texto.hasPrefix("# RUMO-MD/1 • 2026-12"))

        let (e, _) = AmostraPrivacidade.estado(hoje: hoje)
        let m = MapaCodigos(semente: 5)
        let c1 = try RelatorioMD.gerar(e, competencia: hoje.competencia, corte: hoje, mapa: m)
        let c2 = try RelatorioMD.gerar(e, competencia: hoje.competencia, corte: hoje, mapa: m)
        XCTAssertEqual(c1.dados, c2.dados, "mesma prévia, mesmos bytes")
    }
}

// MARK: - Etapa 20 · Gemini condicional (transporte falso; não valida o Gemini remoto)

private final class TransporteFalso: TransporteGemini {
    var resposta: Result<Data, Error>
    var recebidos: [String] = []
    init(_ r: Result<Data, Error>) { resposta = r }
    func enviar(_ conteudo: ConteudoSeguro) async throws -> Data {
        recebidos.append(conteudo.texto)
        return try resposta.get()
    }
}

final class GeminiCondicionalTests: XCTestCase {
    private let hoje = dia(2026, 12, 13)
    private let ok = Data(#"{"tipo":"gasto","valor":"V1","data":"D1","descricao":"E1"}"#.utf8)

    func testPoliticaDaVersaoPessoalBloqueiaSemTocarNaRede() async {
        XCTAssertFalse(PoliticaGemini.redeLiberada)
        let t = TransporteFalso(.success(ok))
        let r = await AssistenteGemini(transporte: t).tentar("coisa que o local não entende", consentido: true, hoje: hoje, versao: 0)
        XCTAssertEqual(r, .bloqueadoPorPolitica)
        XCTAssertTrue(t.recebidos.isEmpty)
        do { _ = try await TransporteGeminiReal().enviar(try FiltroSaida.liberar("x")); XCTFail() }
        catch { XCTAssertEqual(error as? ErroSaida, .bloqueadoPorPolitica) }
    }

    func testSoMarcadoresSaemEPropostaERecompostaNoIPhone() async {
        let t = TransporteFalso(.success(ok))
        let r = await AssistenteGemini(transporte: t, politicaLiberada: true)
            .tentar("gastei 42,50 na Joana Sentinela 12/12", consentido: true, hoje: hoje, versao: 0)
        guard case .proposta(let p) = r else { return XCTFail("\(r)") }
        XCTAssertEqual(p.valor, 4_250)
        XCTAssertEqual(p.dia, dia(2026, 12, 12))
        XCTAssertEqual(t.recebidos.count, 1)
        for s in ["42,50", "Joana", "Sentinela", "12/12"] { XCTAssertFalse(t.recebidos[0].contains(s), s) }
    }

    func testSemConsentimentoErrosEInjecaoCaemNoLocal() async {
        let a = { (r: Result<Data, Error>) in AssistenteGemini(transporte: TransporteFalso(r), politicaLiberada: true) }
        let semConsent = await a(.success(ok)).tentar("gastei 10", consentido: false, hoje: hoje, versao: 0)
        XCTAssertEqual(semConsent, .semConsentimento)
        for erro in [GeminiError.invalidKey, .quotaExceeded, .server(503), .missingKey] {
            if case .falhou = await a(.failure(erro)).tentar("gastei 10", consentido: true, hoje: hoje, versao: 0) {} else { XCTFail("\(erro)") }
        }
        let respostasRuins = [
            #"não é json"#,
            #"{"tipo":"gasto","valor":"V1","acao":"apagar tudo"}"#,          // campo inventado / injeção
            #"{"tipo":"transferir_tudo","valor":"V1"}"#,                     // tipo fora da lista
            #"{"tipo":"gasto","valor":"V9"}"#,                               // referência que não existe
        ]
        for ruim in respostasRuins {
            let r = await a(.success(Data(ruim.utf8))).tentar("gastei 10 no mercado", consentido: true, hoje: hoje, versao: 0)
            if case .falhou = r {} else { XCTFail("aceitou: \(ruim)") }
        }
        let longo = String(repeating: "a ", count: 150)
        if case .falhou = await a(.success(ok)).tentar(longo, consentido: true, hoje: hoje, versao: 0) {} else { XCTFail() }
    }

    func testCancelar() async {
        let t = TransporteFalso(.success(ok))
        let tarefa = Task { await AssistenteGemini(transporte: t, politicaLiberada: true).tentar("gastei 10", consentido: true, hoje: hoje, versao: 0) }
        tarefa.cancel()
        let r = await tarefa.value
        XCTAssertEqual(r, .cancelado)
    }

    @MainActor
    func testRespostaNaoGravaSozinha() async {
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { dia(2026, 12, 13) })
        let antes = store.estado
        _ = await AssistenteGemini(transporte: TransporteSintetico(), politicaLiberada: true)
            .tentar(DemonstracaoGemini.frase, consentido: true, hoje: hoje, versao: store.versaoEstado)
        XCTAssertEqual(store.estado, antes)
    }
}

// MARK: - Etapa 22 · Fluxo completo e migração

@MainActor
final class FluxoCompletoTests: XCTestCase {
    func testRoteiroDoPlano() {
        let hoje = dia(2026, 12, 13)
        let store = RumoStore(armazem: ArmazemMemoria(), hoje: { hoje })
        let conta = Conta(nome: "Conta", tipo: .corrente)
        store.salvarConta(conta)
        let salario = store.estado.categorias.first { $0.nome == "Salário" }?.id
        let alimentacao = store.estado.categorias.first { $0.nome == "Alimentação" }?.id
        store.salvarLancamento(Lancamento(direcao: .entrada, valor: 180_000, dia: dia(2026, 12, 5), contaID: conta.id, forma: .transferencia,
                                          categoriaID: salario, descricao: "Salário líquido (já com CLT)"))
        store.salvarLancamento(Lancamento(direcao: .saida, valor: 10_000, dia: dia(2026, 12, 6), contaID: conta.id, forma: .pix,
                                          categoriaID: alimentacao, descricao: "Pix"))
        let cartao = Cartao(apelido: "Cartão", diaFechamento: 3, diaVencimento: 10)
        store.salvarCartao(cartao)
        let c = hoje.competencia
        store.salvarCompra(CompraCartao(cartaoID: cartao.id, dia: dia(2026, 12, 7), descricao: "Casa", valorTotal: 9_000, parcelas: 3, cicloInicial: c))

        XCTAssertEqual(store.estado.saldoTotal, 170_000)
        XCTAssertEqual(store.estado.consumo(em: c), 13_000)

        store.pagarFatura(cartaoID: cartao.id, ciclo: c, valor: 3_000, dia: hoje, contaID: conta.id)
        XCTAssertEqual(store.estado.saldoTotal, 167_000)
        XCTAssertEqual(store.estado.consumo(em: c), 13_000)
        let futuras = (1...2).reduce(0) { $0 + store.estado.fatura(cartao: cartao.id, ciclo: c.deslocar($1)).total }
        XCTAssertEqual(futuras, 6_000)

        store.salvarMeta(MetaMudanca(caucao: 200_000, frete: 50_000, moveis: 150_000, reserva: 120_000,
                                     mesAlvo: Competencia(ano: 2027, mes: 8), criadaEm: hoje))
        store.movimentarMeta(.aporte, valor: 40_000, dia: hoje)
        XCTAssertEqual(store.estado.situacaoMeta(hoje: hoje)?.livre, 127_000)
        XCTAssertEqual(store.estado.situacaoMeta(hoje: hoje)?.esforcoMensal, 60_000)

        store.salvarPrevisao(Previsao(direcao: .saida, valor: 20_000, dia: dia(2026, 12, 26), descricao: "Planejado"))
        XCTAssertEqual(store.estado.saldoTotal, 167_000, "previsão não muda o caixa")

        // Relatório e assistente reproduzem os mesmos totais.
        let md = try! RelatorioMD.gerar(store.estado, competencia: c, corte: hoje, mapa: MapaCodigos(semente: 2)).texto
        XCTAssertTrue(md.contains("Final R$ 1.670,00"))
        XCTAssertTrue(md.contains("Livre R$ 1.270,00"))
        XCTAssertTrue(md.contains("Consumo R$ 130,00"))
        XCTAssertTrue(md.contains("faltam R$ 4.800,00"))
        guard case .texto(let t) = InterpretadorLocal.responder("quanto gastei este mês?", estado: store.estado, hoje: hoje, versao: 0)
        else { return XCTFail() }
        XCTAssertTrue(t.contains("R$ 130,00"))
    }

    func testMigracaoDesdeOPrimeiroCofre() throws {
        // Formato da primeira versão (etapa 4): só contas e lançamentos.
        let v1 = #"{"versao":1,"contas":[{"id":"8E2C1C1A-1B6F-4C59-9A38-5E1E1C7C2B11","nome":"Conta","tipo":"corrente","saldoInicial":1000,"arquivada":false}],"lancamentos":[]}"#
        let e1 = try JSONDecoder().decode(EstadoPessoal.self, from: Data(v1.utf8))
        XCTAssertEqual(e1.saldoTotal, 1_000)
        XCTAssertFalse(e1.categorias.isEmpty, "categorias padrão quando o cofre antigo não tem")
        // Ida e volta preserva tudo (inclusive campos novos).
        var e2 = e1
        e2.meta = MetaMudanca(caucao: 100, criadaEm: dia(2026, 12, 1))
        e2.registrosEnvio = [RegistroEnvio(quando: Date(timeIntervalSince1970: 0), canal: .relatorioArquivo, escopo: "2026-12", resultado: .revisado)]
        let volta = try JSONDecoder().decode(EstadoPessoal.self, from: JSONEncoder().encode(e2))
        XCTAssertEqual(volta, e2)
    }
}
