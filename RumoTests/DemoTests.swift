import XCTest
@testable import Rumo

final class DemoTests: XCTestCase {
    func testDinheiroEmCentavosSemDouble() {
        XCTAssertEqual(DinheiroDemo.partes(184_050).inteiro, "1.840")
        XCTAssertEqual(DinheiroDemo.partes(184_050).centavos, "50")
        XCTAssertEqual(DinheiroDemo.partes(5).centavos, "05")
        XCTAssertEqual(DinheiroDemo.texto(-2_190), "−R$ 21,90")
        XCTAssertEqual(DinheiroDemo.texto(25_000, sinal: true), "+R$ 250,00")
        XCTAssertEqual(DinheiroDemo.partes(123_456_789).inteiro, "1.234.567")
    }

    func testMesAtualEmPortugues() {
        let mes = Amostras.mesAtual
        XCTAssertTrue(mes.contains(" de 20"))
        XCTAssertEqual(mes.first.map { String($0) }, mes.first.map { String($0).uppercased() })
    }
}
