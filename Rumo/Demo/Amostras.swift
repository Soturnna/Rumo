import Foundation

/// Dados de EXEMPLO da Etapa 01. Tudo aqui é inventado, fica só na memória e
/// volta ao original quando o app reinicia. Nenhum modelo financeiro real.
enum Amostras {

    /// Exemplos só aparecem em builds de depuração (simulador e testes).
    /// No app instalado (Release) as telas mostram estados vazios de verdade.
    #if DEBUG
    static let ativas = true
    #else
    static let ativas = false
    #endif

    /// "Dezembro de 2026", no fuso de São Paulo.
    static var mesAtual: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        f.dateFormat = "LLLL 'de' yyyy"
        let texto = f.string(from: Date())
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    // MARK: Início

    static let saldo = 184_050
    static let gastoMes = 72_000
    static let orcamentoMes = 100_000
    /// Gasto por dia da semana (seg a dom), em centavos.
    static let barrasSemana: [(dia: String, nome: String, valor: Int)] = [
        ("S", "segunda", 6_500), ("T", "terça", 11_000), ("Q", "quarta", 4_200),
        ("Q", "quinta", 8_900), ("S", "sexta", 13_400), ("S", "sábado", 5_100), ("D", "domingo", 15_800)
    ]

    struct Compromisso: Identifiable {
        let id = UUID()
        let titulo: String
        let detalhe: String
        let valor: Int
        let icone: String
    }

    static let compromissos: [Compromisso] = [
        .init(titulo: "Fatura do cartão", detalhe: "vence 15/12", valor: -48_230, icone: "creditcard"),
        .init(titulo: "Parcela do app de crédito", detalhe: "vence 20/12", valor: -15_000, icone: "banknote"),
        .init(titulo: "Gasto planejado", detalhe: "26/12", valor: -20_000, icone: "calendar")
    ]

    // MARK: Lançamentos

    struct Lancamento: Identifiable {
        let id = UUID()
        let titulo: String
        let categoria: String
        let hora: String
        let valor: Int
        let icone: String
        let tipo: Tipo
        enum Tipo { case entrada, gasto, assinatura }
    }

    static let hoje: [Lancamento] = [
        .init(titulo: "Assinatura de música", categoria: "Assinaturas", hora: "08:20", valor: -2_190, icone: "music.note", tipo: .assinatura),
        .init(titulo: "Pix recebido", categoria: "Entrada", hora: "12:45", valor: 25_000, icone: "arrow.down.left", tipo: .entrada)
    ]

    static let ontem: [Lancamento] = [
        .init(titulo: "Mercado do bairro", categoria: "Mercado", hora: "18:10", valor: -8_640, icone: "cart", tipo: .gasto),
        .init(titulo: "Padaria", categoria: "Alimentação", hora: "09:02", valor: -675, icone: "cup.and.saucer", tipo: .gasto),
        .init(titulo: "Delivery", categoria: "Delivery", hora: "21:30", valor: -4_290, icone: "takeoutbag.and.cup.and.straw", tipo: .gasto)
    ]

    // MARK: Devo

    struct Divida: Identifiable {
        let id = UUID()
        let credor: String
        let tipo: TipoCredor
        let saldo: Int
        let parcela: Int
        let restantes: String
        let juros: String
        let quitacao: String
    }

    enum TipoCredor: String, CaseIterable {
        case pessoa = "Pessoa"
        case app = "App ou financeira"
        case consignado = "Consignado CLT"

        var icone: String {
            switch self {
            case .pessoa: return "person.fill"
            case .app: return "iphone"
            case .consignado: return "briefcase.fill"
            }
        }

        var explicacao: String {
            switch self {
            case .pessoa: return "Sem juros, acordo flexível"
            case .app: return "Com juros, candidata a quitar primeiro"
            case .consignado: return "Descontado direto do salário"
            }
        }
    }

    static let dividas: [Divida] = [
        .init(credor: "Empréstimo pessoal", tipo: .pessoa, saldo: 30_000, parcela: 5_000, restantes: "sem prazo", juros: "sem juros", quitacao: "a combinar"),
        .init(credor: "App de crédito", tipo: .app, saldo: 60_000, parcela: 15_000, restantes: "4 de 6", juros: "3,9% ao mês", quitacao: "abr/2027"),
        .init(credor: "Consignado", tipo: .consignado, saldo: 120_000, parcela: 20_000, restantes: "6 de 12", juros: "1,8% ao mês", quitacao: "jun/2027")
    ]

    static var totalDevido: Int { dividas.reduce(0) { $0 + $1.saldo } }
    static var parcelasMes: Int { dividas.reduce(0) { $0 + $1.parcela } }

    // MARK: Meta

    struct ParteMeta: Identifiable {
        let id = UUID()
        let nome: String
        let valor: Int
        let icone: String
    }

    static let partesMeta: [ParteMeta] = [
        .init(nome: "Caução e primeiros aluguéis", valor: 200_000, icone: "key.fill"),
        .init(nome: "Frete", valor: 50_000, icone: "shippingbox.fill"),
        .init(nome: "Móveis", valor: 150_000, icone: "sofa.fill"),
        .init(nome: "Reserva", valor: 120_000, icone: "lock.shield.fill")
    ]
    static var totalMeta: Int { partesMeta.reduce(0) { $0 + $1.valor } }
    static let guardado = 40_000

    struct Cenario: Identifiable {
        let id = UUID()
        let titulo: String
        let detalhe: String
        let chegada: String
        let ganho: String?
    }

    static let cenarios: [Cenario] = [
        .init(titulo: "Ritmo atual", detalhe: "R$ 400 por mês", chegada: "dez/2027", ganho: nil),
        .init(titulo: "Cortar delivery pela metade", detalhe: "+R$ 200 por mês", chegada: "ago/2027", ganho: "4 meses antes"),
        .init(titulo: "Quitar o app de crédito", detalhe: "parcela vai para a meta", chegada: "set/2027", ganho: "3 meses antes")
    ]

    // MARK: Assistente

    struct Mensagem: Identifiable {
        let id = UUID()
        let minha: Bool
        let texto: String
    }

    static let conversa: [Mensagem] = [
        .init(minha: true, texto: "Dia 26 vou gastar R$ 200 no presente."),
        .init(minha: false, texto: "Entendi. Preparei uma proposta para você conferir antes de salvar.")
    ]

    // MARK: Relatório

    static let secoesRelatorio = [
        "Resumo do mês",
        "Entradas e saídas por categoria",
        "Cartão",
        "Dívidas",
        "Meta da mudança",
        "Gastos ineficientes",
        "Gastos futuros"
    ]

    // MARK: Importar

    static let previaImportacao: [(String, Int)] = [
        ("Mercado do bairro", 8_640),
        ("Farmácia", 3_290),
        ("Posto", 12_000)
    ]
}
