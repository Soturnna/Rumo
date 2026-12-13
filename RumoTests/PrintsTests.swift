import XCTest
@testable import Rumo

/// Prints da tela de fatura (como a do Inter), já como texto reconhecido.
final class LeitorPrintsTests: XCTestCase {
    private let hoje = BillCycle.calendario.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 10))!

    /// Uma linha da tela: trechos de texto na mesma altura, com a posição x de cada um.
    private func linha(_ y: Double, _ partes: [(Double, String)]) -> [TrechoTexto] {
        partes.map { x, t in TrechoTexto(texto: t, x: x, y: y, largura: 0.3, altura: 0.022) }
    }

    private var print1: [TrechoTexto] {
        linha(0.04, [(0.05, "Cartão Inter Gold")])
        + linha(0.08, [(0.05, "Fatura aberta"), (0.7, "R$ 532,40")])
        + linha(0.12, [(0.05, "Vencimento 10/01")])
        + linha(0.20, [(0.05, "08 de dez")])
        + linha(0.25, [(0.12, "Supermercado Bom Preço"), (0.72, "R$ 245,90")])
        + linha(0.28, [(0.12, "Compra no crédito")])
        + linha(0.34, [(0.12, "Farmácia São Bento"), (0.72, "R$ 89,90")])
        + linha(0.42, [(0.05, "07 de dez")])
        + linha(0.47, [(0.12, "Posto Shell"), (0.72, "R$ 200,00")])
        + linha(0.55, [(0.12, "Magazine Luiza"), (0.72, "R$ 150,00")])
        + linha(0.58, [(0.12, "Parcela 2 de 10")])
    }

    /// Segundo print: começa repetindo as duas últimas compras do primeiro.
    private var print2: [TrechoTexto] {
        linha(0.10, [(0.12, "Posto Shell"), (0.72, "R$ 200,00")])
        + linha(0.18, [(0.12, "Magazine Luiza"), (0.72, "R$ 150,00")])
        + linha(0.21, [(0.12, "Parcela 2 de 10")])
        + linha(0.30, [(0.05, "05/12")])
        + linha(0.35, [(0.12, "Padaria Pão Quente"), (0.72, "R$ 18,50")])
        + linha(0.43, [(0.12, "Loja Y"), (0.72, "+ R$ 30,00")])
        + linha(0.51, [(0.12, "Pagamento recebido"), (0.72, "R$ 1.000,00")])
    }

    func testDoisPrintsComPedacoRepetido() throws {
        let f = try LeitorPrints.fatura(prints: [print1, print2], hoje: hoje)
        XCTAssertEqual(f.formato, .prints)
        XCTAssertEqual(f.compras.map(\.descricao),
                       ["Supermercado Bom Preço", "Farmácia São Bento", "Posto Shell", "Magazine Luiza",
                        "Padaria Pão Quente", "Loja Y"])
        XCTAssertEqual(f.compras.map(\.valorCentavos), [24590, 8990, 20000, 15000, 1850, -3000])
        let cal = BillCycle.calendario
        XCTAssertEqual(f.compras.map { cal.component(.day, from: $0.data) }, [8, 8, 7, 7, 5, 5])
        XCTAssertEqual(cal.component(.year, from: f.compras[0].data), 2026)
        XCTAssertEqual(f.compras[3].parcela, 2)
        XCTAssertEqual(f.compras[3].totalParcelas, 10)
        XCTAssertEqual(f.mesSugerido, "2027-01")
        XCTAssertEqual(f.bancoSugerido, "Inter")
    }

    func testMesmoPrintDuasVezesNaoDuplica() throws {
        let f = try LeitorPrints.fatura(prints: [print1, print1], hoje: hoje)
        XCTAssertEqual(f.compras.count, 4)
    }

    func testCompraIgualDeVerdadeNoMesmoPrintFica() throws {
        let p = linha(0.1, [(0.05, "Hoje")])
            + linha(0.2, [(0.1, "Café Central"), (0.7, "R$ 8,00")])
            + linha(0.3, [(0.1, "Café Central"), (0.7, "R$ 8,00")])
        let f = try LeitorPrints.fatura(prints: [p], hoje: hoje)
        XCTAssertEqual(f.compras.count, 2)
        XCTAssertEqual(BillCycle.calendario.component(.day, from: f.compras[0].data), 8)
    }

    func testCompraCortadaNaBordaDoPrint() {
        func l(_ d: String, _ v: Int) -> LeitorPrints.Lida {
            .init(dia: 7, mes: 12, ano: nil, descricao: d, centavos: v, sinal: nil, parcela: nil, totalParcelas: nil)
        }
        // O fim do 1º print cortou "Magazine Luiza" no meio; o 2º mostra inteira.
        let junto = LeitorPrints.juntar([
            [l("Mercado", 1000), l("Posto", 2000), l("Padaria", 300), l("Magazine Lu", 15000)],
            [l("Posto", 2000), l("Padaria", 300), l("Magazine Luiza", 15000), l("Cinema", 4000)]
        ])
        XCTAssertEqual(junto.map(\.descricao), ["Mercado", "Posto", "Padaria", "Magazine Luiza", "Cinema"])
    }

    func testNomeNaLinhaDeCimaEValorEmbaixo() throws {
        let p = linha(0.1, [(0.05, "12 DEZ")])
            + linha(0.2, [(0.1, "Uber Trip")])
            + linha(0.23, [(0.1, "Compra no crédito"), (0.7, "R$ 23,45")])
        let f = try LeitorPrints.fatura(prints: [p], hoje: hoje)
        XCTAssertEqual(f.compras.first?.descricao, "Uber Trip")
        // 12 de dezembro ainda não chegou em 8/12/2026: é de 2025.
        XCTAssertEqual(BillCycle.calendario.component(.year, from: f.compras[0].data), 2025)
    }

    func testPrintSemComprasAvisa() {
        let p = linha(0.1, [(0.05, "Limite disponível"), (0.7, "R$ 3.000,00")])
        XCTAssertThrowsError(try LeitorPrints.fatura(prints: [p], hoje: hoje)) { erro in
            XCTAssertEqual(erro as? ErroArquivo, .semComprasNosPrints)
        }
    }
}
