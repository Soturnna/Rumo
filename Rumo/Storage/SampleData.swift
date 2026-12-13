import Foundation

/// Dados de EXEMPLO, usados enquanto o banco não está conectado (e nos testes).
/// Nomes, lojas e valores são inventados.
enum SampleData {
    static let titular = Familiar(nome: "Eu", corHex: Familiar.corTitular, ehTitular: true)
    static let joao = Familiar(nome: "João", corHex: "#2F67B8")
    static let maria = Familiar(nome: "Maria", corHex: "#B5561A")
    static let ana = Familiar(nome: "Ana", corHex: "#7B4BB8")

    static func familia() -> DadosFamilia {
        var f = DadosFamilia()
        f.familiares = [titular, joao, maria, ana]
        f.configCartoes = [
            "demo-roxo": CartaoConfig(apelido: "Cartão Roxo", corHex: "#6B3A9E", diaFechamento: nil),
            "demo-preto": CartaoConfig(apelido: "Cartão Preto", corHex: "#1E1E1E", diaFechamento: nil)
        ]
        return f
    }

    static func financas(agora: Date = Date()) -> DadosFinanceiros {
        let mes = BillCycle.mesAtual(diaFechamento: nil, hoje: agora)
        func dia(_ atras: Int) -> Date { agora.addingTimeInterval(-Double(atras) * 86_400) }
        func l(_ id: String, _ cartao: String, _ atras: Int, _ desc: String, _ v: Int,
               _ p: Int? = nil, _ tp: Int? = nil) -> Lancamento {
            Lancamento(id: id, cartaoID: cartao, data: dia(atras), descricao: desc, valorCentavos: v,
                       parcela: p, totalParcelas: tp, mesFatura: mes, pendente: true)
        }
        var d = DadosFinanceiros()
        d.cartoes = [
            Cartao(id: "demo-roxo", itemId: nil, nomeBanco: "Cartão de exemplo 1", final4: "4821", diaFechamentoBanco: nil),
            Cartao(id: "demo-preto", itemId: nil, nomeBanco: "Cartão de exemplo 2", final4: "1937", diaFechamentoBanco: nil)
        ]
        d.lancamentos = [
            l("e1", "demo-roxo", 1, "Calçados Passo Firme", 25990, 2, 3),
            l("e2", "demo-roxo", 2, "Posto Avenida", 21000),
            l("e3", "demo-roxo", 3, "Farmácia São Bento", 8990),
            l("e4", "demo-roxo", 4, "Supermercado Bom Preço", 48630),
            l("e5", "demo-roxo", 5, "Padaria Pão Quente", 4250),
            l("e6", "demo-preto", 2, "Restaurante Sabor Caseiro", 13480),
            l("e7", "demo-preto", 4, "Livraria Página Nova", 7990)
        ]
        // Histórico: a farmácia foi da Maria nos meses anteriores (gera a sugestão).
        for (i, atras) in [32, 61, 92].enumerated() {
            var h = l("h\(i)", "demo-roxo", atras, "Farmácia São Bento", 7500 + i * 500)
            h.mesFatura = BillCycle.deslocar(mes, por: -(i + 1))
            h.pendente = false
            d.lancamentos.append(h)
        }
        d.dadosDoBancoEm = agora.addingTimeInterval(-3 * 3600)
        return d
    }

    /// Divisões do histórico de exemplo.
    static func divisoesHistorico() -> [String: Divisao] {
        var r: [String: Divisao] = [:]
        for i in 0..<3 {
            let id = "h\(i)"
            r[id] = Divisao(lancamentoID: id, modo: .unico,
                            partes: SplitCalculator.unico(total: 7500 + i * 500, para: maria.id),
                            origem: .manual, criadoEm: Date())
        }
        return r
    }
}
