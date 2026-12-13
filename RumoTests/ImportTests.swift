import XCTest
@testable import Rumo

/// Arquivos de exemplo inventados, no formato dos bancos.
final class LeitorFaturaTests: XCTestCase {
    private let ofx = """
    OFXHEADER:100
    DATA:OFXSGML
    CHARSET:1252
    <OFX><CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS>
    <CCACCTFROM><ACCTID>1234567890124821</CCACCTFROM>
    <BANKTRANLIST>
    <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261205120000[-3:BRT]<TRNAMT>-89.90<FITID>a1<MEMO>Farmácia São Bento</STMTTRN>
    <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261212<TRNAMT>-259.90<FITID>a2<MEMO>Calçados Passo Firme - Parcela 2/3</STMTTRN>
    <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261215<TRNAMT>1500.00<FITID>a3<MEMO>Pagamento recebido</STMTTRN>
    <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261218<TRNAMT>20.00<FITID>a4<MEMO>Estorno Padaria</STMTTRN>
    </BANKTRANLIST></CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1></OFX>
    """

    func testOFXDoCartao() throws {
        let f = try LeitorFatura.ler(Data(ofx.utf8), nomeArquivo: "Nubank_2027-01-10.ofx")
        XCTAssertEqual(f.formato, .ofx)
        XCTAssertEqual(f.mesSugerido, "2027-01")
        XCTAssertEqual(f.final4, "4821")
        // Pagamento sai; compras positivas; estorno negativo; parcela separada do nome.
        XCTAssertEqual(f.compras.map(\.valorCentavos), [8990, 25990, -2000])
        XCTAssertEqual(f.compras[0].descricao, "Farmácia São Bento")
        XCTAssertEqual(f.compras[1].descricao, "Calçados Passo Firme")
        XCTAssertEqual(f.compras[1].parcela, 2)
        XCTAssertEqual(f.compras[1].totalParcelas, 3)
        XCTAssertEqual(f.compras[0].idBanco, "a1")
    }

    func testCSVDoNubank() throws {
        let csv = "date,title,amount\n2026-12-05,Farmácia São Bento,89.90\n2026-12-10,\"Loja, Centro\",10.5\n2026-12-15,Pagamento recebido,-1500.00\n"
        let f = try LeitorFatura.ler(Data(csv.utf8), nomeArquivo: "fatura.csv")
        XCTAssertEqual(f.formato, .csv)
        XCTAssertEqual(f.compras.map(\.valorCentavos), [8990, 1050])
        XCTAssertEqual(f.compras[1].descricao, "Loja, Centro")
        // Sem mês no nome: a fatura vence uns 10 dias depois da última compra.
        XCTAssertEqual(f.mesSugerido, "2026-12")
    }

    func testCSVComPontoEVirgulaEValorNegativo() throws {
        let csv = "Data;Descrição;Valor\n05/12/2026;Posto Avenida;-R$ 1.210,00\n06/12/26;Mercado 03/10;-45,9\n"
        let f = try LeitorFatura.ler(Data(csv.utf8), nomeArquivo: "itau.csv")
        XCTAssertEqual(f.compras.map(\.valorCentavos), [121000, 4590])
        XCTAssertEqual(f.compras[1].parcela, 3)
        XCTAssertEqual(f.compras[1].totalParcelas, 10)
    }

    func testArquivoSemComprasERecusado() {
        XCTAssertThrowsError(try LeitorFatura.ler(Data("oi".utf8), nomeArquivo: "nada.csv"))
    }

    func testValores() {
        XCTAssertEqual(LeitorFatura.centavos("1,234.56"), 123456)
        XCTAssertEqual(LeitorFatura.centavos("(89,90)"), -8990)
        XCTAssertEqual(LeitorFatura.centavos("abc"), nil)
    }
}

@MainActor
final class ImportacaoTests: XCTestCase {
    private func arquivo(_ compras: [(Int, String, Int)]) -> FaturaArquivo {
        let cal = BillCycle.calendario
        return FaturaArquivo(formato: .csv, nomeArquivo: "f.csv", compras: compras.map { dia, nome, valor in
            CompraArquivo(data: cal.date(from: DateComponents(year: 2026, month: 12, day: dia, hour: 12))!,
                          descricao: nome, valorCentavos: valor)
        })
    }

    func testImportarDeNovoSubstituiEMantemODono() throws {
        let store = FamilyStore(persistencia: PersistenciaMemoria(), exemplo: false)
        let eu = try XCTUnwrap(store.titular)
        let r1 = try XCTUnwrap(store.importar(arquivo([(5, "Farmácia", 8990), (6, "Posto", 21000)]),
                                              cartaoID: nil, nomeNovoCartao: "Nubank", mes: "2027-01"))
        XCTAssertEqual(store.cartoes.count, 1)
        XCTAssertEqual(store.lancamentos(mes: "2027-01").count, 2)
        let farmacia = try XCTUnwrap(store.lancamentos(mes: "2027-01").first { $0.descricao == "Farmácia" })
        store.atribuir(farmacia, a: eu)

        // Segundo arquivo do mesmo cartão e mês: a farmácia continua, o posto saiu, a padaria entrou.
        let r2 = try XCTUnwrap(store.importar(arquivo([(5, "Farmácia", 8990), (7, "Padaria", 4250)]),
                                              cartaoID: r1.cartaoID, mes: "2027-01"))
        let doMes = store.lancamentos(mes: "2027-01")
        XCTAssertEqual(Set(doMes.map(\.descricao)), ["Farmácia", "Padaria"])
        XCTAssertEqual(store.cartoes.count, 1)
        XCTAssertEqual(r2.mantidas, 1)
        let nova = try XCTUnwrap(doMes.first { $0.descricao == "Farmácia" })
        XCTAssertEqual(store.divisao(de: nova.id)?.partes.first?.familiarID, eu.id)
        XCTAssertEqual(store.importacao(cartaoID: r1.cartaoID, mes: "2027-01")?.quantidade, 2)
    }

    func testVencimentoEscolhidoPelaPessoa() throws {
        let store = FamilyStore(persistencia: PersistenciaMemoria(), exemplo: false)
        let r = try XCTUnwrap(store.importar(arquivo([(5, "Farmácia", 8990)]),
                                             cartaoID: nil, nomeNovoCartao: "Nubank", mes: "2027-02"))
        XCTAssertNil(store.vencimento(cartaoID: r.cartaoID, mes: "2027-02"))
        let cartao = try XCTUnwrap(store.cartao(r.cartaoID))
        var config = store.config(cartao)
        config.diaVencimento = 31
        store.salvarConfig(config, para: cartao)
        // Fevereiro não tem dia 31: vence no último dia do mês.
        let vence = try XCTUnwrap(store.vencimento(cartaoID: r.cartaoID, mes: "2027-02"))
        XCTAssertEqual(BillCycle.calendario.dateComponents([.year, .month, .day], from: vence),
                       DateComponents(year: 2027, month: 2, day: 28))
    }

    func testOutroMesNaoMexe() throws {
        let store = FamilyStore(persistencia: PersistenciaMemoria(), exemplo: false)
        let r = try XCTUnwrap(store.importar(arquivo([(5, "Farmácia", 8990)]), cartaoID: nil, mes: "2027-01"))
        store.importar(arquivo([(6, "Posto", 21000)]), cartaoID: r.cartaoID, mes: "2027-02")
        XCTAssertEqual(store.lancamentos(mes: "2027-01").map(\.descricao), ["Farmácia"])
        XCTAssertEqual(store.lancamentos(mes: "2027-02").map(\.descricao), ["Posto"])
    }
}
