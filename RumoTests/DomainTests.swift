import XCTest
@testable import Rumo

final class SplitCalculatorTests: XCTestCase {
    let a = UUID(), b = UUID(), c = UUID()

    func testIguaisDaOCentavoQueSobraAosPrimeiros() {
        let p = SplitCalculator.iguais(total: 1000, pessoas: [a, b, c])
        XCTAssertEqual(p.map(\.valorCentavos), [334, 333, 333])
        XCTAssertEqual(p.reduce(0) { $0 + $1.valorCentavos }, 1000)
    }

    func testIguaisComEstornoFicaNegativo() {
        let p = SplitCalculator.iguais(total: -1000, pessoas: [a, b, c])
        XCTAssertEqual(p.map(\.valorCentavos), [-334, -333, -333])
    }

    func testIguaisIgnoraRepetidos() {
        XCTAssertEqual(SplitCalculator.iguais(total: 100, pessoas: [a, a, b]).count, 2)
    }

    func testPercentualFechaOTotal() throws {
        let p = try XCTUnwrap(SplitCalculator.porPercentual(total: 999, percentuais: [(a, 70), (b, 30)]))
        XCTAssertEqual(p.reduce(0) { $0 + $1.valorCentavos }, 999)
        XCTAssertTrue(SplitCalculator.valida(p, total: 999))
    }

    func testPercentualQueNaoSoma100ERecusado() {
        XCTAssertNil(SplitCalculator.porPercentual(total: 1000, percentuais: [(a, 60), (b, 30)]))
        XCTAssertNil(SplitCalculator.porPercentual(total: 1000, percentuais: [(a, 110), (b, -10)]))
    }

    func testValoresPrecisamFechar() {
        XCTAssertNil(SplitCalculator.porValores(total: 1000, valores: [(a, 500), (b, 400)]))
        XCTAssertNotNil(SplitCalculator.porValores(total: 1000, valores: [(a, 600), (b, 400)]))
        XCTAssertEqual(SplitCalculator.conferirValores(total: 1000, valores: [500, 400]), .falta(100))
        XCTAssertEqual(SplitCalculator.conferirValores(total: 1000, valores: [700, 400]), .passou(100))
    }

    func testValidaRecusaPessoaRepetida() {
        let p = [Parte(familiarID: a, valorCentavos: 50), Parte(familiarID: a, valorCentavos: 50)]
        XCTAssertFalse(SplitCalculator.valida(p, total: 100))
    }
}

final class BillCycleTests: XCTestCase {
    private func data(_ ano: Int, _ mes: Int, _ dia: Int) -> Date {
        BillCycle.calendario.date(from: DateComponents(year: ano, month: mes, day: dia, hour: 12))!
    }

    func testPrevisaoDoBancoVemPrimeiro() {
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 12, 3), previsaoBanco: "2027-01", diaFechamento: nil), "2027-01")
    }

    func testCompraNoDiaDoFechamentoVaiParaOMesSeguinte() {
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 11, 10), previsaoBanco: nil, diaFechamento: 10), "2026-12")
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 11, 9), previsaoBanco: nil, diaFechamento: 10), "2026-11")
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 12, 20), previsaoBanco: nil, diaFechamento: 10), "2027-01")
    }

    func testMesDaFaturaEOMesDoVencimento() {
        // Fecha dia 29 e vence dia 5: compra de 8/12 fecha em dezembro e vence em janeiro.
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 12, 8), previsaoBanco: nil, diaFechamento: 29, diaVencimento: 5), "2027-01")
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 12, 29), previsaoBanco: nil, diaFechamento: 29, diaVencimento: 5), "2027-02")
        // Fecha dia 1 e vence dia 8 (mesmo mês): compra de 8/12 fecha e vence em janeiro.
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 12, 8), previsaoBanco: nil, diaFechamento: 1, diaVencimento: 8), "2027-01")
    }

    func testPrevisaoInvalidaEIgnorada() {
        XCTAssertEqual(BillCycle.mesFatura(data: data(2026, 5, 3), previsaoBanco: "2026-13", diaFechamento: nil), "2026-05")
    }

    func testDeslocarAtravessaOAno() {
        XCTAssertEqual(BillCycle.deslocar("2026-01", por: -1), "2025-12")
        XCTAssertEqual(BillCycle.deslocar("2026-12", por: 1), "2027-01")
    }

    func testNomeDoMes() {
        XCTAssertEqual(BillCycle.nome("2026-12", hoje: data(2026, 12, 8)), "dezembro")
        XCTAssertEqual(BillCycle.nome("2027-01", hoje: data(2026, 12, 8)), "janeiro de 2027")
    }
}

final class TextMatchTests: XCTestCase {
    func testChaveIgnoraAcentoENumeros() {
        XCTAssertEqual(TextMatch.chave("FARMÁCIA São Bento 0231"), "farmacia sao")
        XCTAssertEqual(TextMatch.chave("Farmacia Sao Bento*2"), "farmacia sao")
    }

    func testValoresEmReais() {
        XCTAssertEqual(Fmt.reais(48630), "R$ 486,30")
        XCTAssertEqual(Fmt.reaisFalado(48630), "486 reais e 30 centavos")
        XCTAssertEqual(Fmt.centavos(Decimal(string: "12.345")!), 1235)
    }
}
