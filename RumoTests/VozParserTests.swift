import XCTest
@testable import Rumo

/// Frases como saem do reconhecimento de voz: nomes com outra grafia e cartão citado.
final class VozParserTests: XCTestCase {
    private let eu = Familiar(nome: "Eu", corHex: "#A78BFA", ehTitular: true)
    private let mateus = Familiar(nome: "Mateus", corHex: "#2F67B8")
    private let rafaela = Familiar(nome: "Rafaela", corHex: "#B5561A")
    private let marina = Familiar(nome: "Marina", corHex: "#7B4BB8")
    private let mariana = Familiar(nome: "Mariana", corHex: "#A23B5E")

    private var cartoes: [CartaoFalado] {
        [CartaoFalado(id: "nu", termos: IntentParser.termosCartao(apelido: "Nubank", nomeBanco: "Nubank")),
         CartaoFalado(id: "inter", termos: IntentParser.termosCartao(apelido: "Cartão Inter", nomeBanco: "Inter"))]
    }

    private func compra(_ id: String, _ desc: String, cartao: String) -> Lancamento {
        Lancamento(id: id, cartaoID: cartao, data: Date(), descricao: desc, valorCentavos: 10_000,
                   parcela: nil, totalParcelas: nil, mesFatura: "2026-12", pendente: false)
    }

    private func parser() -> IntentParser {
        IntentParser(familiares: [eu, mateus, rafaela, marina, mariana],
                     lancamentos: [compra("1", "SUPERMERCADO BOM PRECO", cartao: "nu"),
                                   compra("2", "SUPERMERCADO BOM PRECO", cartao: "inter")],
                     comDono: [], cartoes: cartoes)
    }

    func testNomeComOutraGrafia() {
        XCTAssertEqual(parser().interpretar("quanto o Matheus me deve"), .consulta(mateus.id))
        XCTAssertEqual(parser().interpretar("quanto a Rafaella me deve"), .consulta(rafaela.id))
    }

    func testCartaoCitado() {
        XCTAssertEqual(parser().interpretar("quanto o Matheus me deve no cartão da Nubank"),
                       .consulta(mateus.id, cartaoID: "nu"))
        XCTAssertEqual(parser().interpretar("quanto me devem no new bank"), .consulta(nil, cartaoID: "nu"))
        XCTAssertEqual(parser().interpretar("quanto o Mateus me deve no Inter"), .consulta(mateus.id, cartaoID: "inter"))
    }

    func testNomesParecidosNaoSeConfundem() {
        XCTAssertEqual(parser().interpretar("quanto a Marina me deve"), .consulta(marina.id))
        XCTAssertEqual(parser().interpretar("quanto a Mariana me deve"), .consulta(mariana.id))
    }

    func testNomeQueNaoEstaNaFamilia() {
        guard case .naoEntendi(let msg) = parser().interpretar("quanto o Pedro me deve") else {
            return XCTFail("esperava aviso de nome desconhecido")
        }
        XCTAssertTrue(msg.contains("Pedro"))
        XCTAssertEqual(parser().interpretar("quanto a família me deve"), .consulta(nil))
    }

    func testDividirNoCartaoCitado() {
        guard case .dividir(let pedido, let candidatos) = parser().interpretar("o mercado do nubank é do Matheus") else {
            return XCTFail("esperava divisão")
        }
        XCTAssertEqual(pedido.pessoas, [mateus.id])
        XCTAssertEqual(candidatos.map(\.id), ["1"])
    }

    func testSom() {
        XCTAssertEqual(TextMatch.som("Matheus"), TextMatch.som("Mateus"))
        XCTAssertEqual(TextMatch.som("Luiz"), TextMatch.som("Luís"))
        XCTAssertEqual(TextMatch.som("Thaís"), TextMatch.som("Taís"))
        XCTAssertNotEqual(TextMatch.som("Marina"), TextMatch.som("Mariana"))
    }
}
