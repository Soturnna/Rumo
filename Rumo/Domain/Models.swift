import Foundation

// MARK: - Pessoas e cartões

/// Uma pessoa da família. A titular (a mãe) é a dona dos cartões.
struct Familiar: Codable, Identifiable, Hashable {
    var id: UUID
    var nome: String
    /// Cor do círculo com a inicial (hex, ex.: "#2F67B8").
    var corHex: String
    var ehTitular: Bool

    init(id: UUID = UUID(), nome: String, corHex: String, ehTitular: Bool = false) {
        self.id = id
        self.nome = nome
        self.corHex = corHex
        self.ehTitular = ehTitular
    }

    /// "Eu" para a titular; o nome para os outros.
    var rotulo: String { ehTitular ? "Eu" : nome }

    var iniciais: String {
        if ehTitular { return "Eu" }
        return String(nome.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }

    /// Cores fixas oferecidas no app (todas com texto branco legível, exceto a menta).
    static let paleta = ["#2F67B8", "#B5561A", "#7B4BB8", "#A23B5E", "#1F7A72", "#8A6D12"]
    static let corTitular = "#A78BFA"
}

/// Ajustes de um cartão que a pessoa escolhe (o banco não informa).
struct CartaoConfig: Codable, Hashable {
    /// Como ela chama o cartão ("Cartão Roxo").
    var apelido: String
    /// Cor do cartão físico (hex), para reconhecer de olho.
    var corHex: String
    /// Dia em que a fatura fecha. Nil = usar o que o banco mandar ou o mês da compra.
    var diaFechamento: Int?
    /// Dia em que a fatura vence. Nil = usar o que o banco mandar.
    var diaVencimento: Int? = nil
}

/// Um cartão de crédito conectado (ou de exemplo).
struct Cartao: Codable, Identifiable, Hashable {
    /// Id da conta no Pluggy ("demo-..." no modo de exemplo).
    var id: String
    var itemId: String?
    /// Nome que o banco dá ao cartão (ex.: "Nubank Ultravioleta").
    var nomeBanco: String
    /// Últimos 4 dígitos, quando o banco informa no nome. Pode ser nil.
    var final4: String?
    /// Dia de fechamento informado pelo banco (pode estar desatualizado).
    var diaFechamentoBanco: Int?
    /// Dia de vencimento informado pelo banco. Nil em dados salvos por versões antigas.
    var diaVencimentoBanco: Int? = nil
}

// MARK: - Lançamentos

/// Uma compra (ou estorno) na fatura de um cartão. Valores em centavos:
/// positivo = compra, negativo = estorno/crédito.
struct Lancamento: Codable, Identifiable, Hashable {
    var id: String
    var cartaoID: String
    var data: Date
    var descricao: String
    var valorCentavos: Int
    var parcela: Int?
    var totalParcelas: Int?
    /// Mês da fatura em que a compra é cobrada, "AAAA-MM".
    var mesFatura: String
    /// Ainda na fatura aberta (o banco marca como PENDING).
    var pendente: Bool
    /// Parcela futura que o app prevê a partir de uma compra parcelada (o banco
    /// ainda não lançou). Guarda o id da compra de origem; nunca é salva.
    var origemPrevisao: String? = nil

    var previsto: Bool { origemPrevisao != nil }

    /// Identidade "de conteúdo": o banco às vezes recria o lançamento com outro id.
    /// Usada para não perder a divisão já feita quando isso acontece.
    var impressaoDigital: String {
        let dia = Int(data.timeIntervalSince1970 / 86_400)
        return "\(cartaoID)|\(dia)|\(valorCentavos)|\(TextMatch.chave(descricao))|\(parcela ?? 0)"
    }

    var textoParcela: String? {
        guard let parcela, let totalParcelas, totalParcelas > 1 else { return nil }
        return "parcela \(parcela) de \(totalParcelas)" + (previsto ? " (prevista)" : "")
    }
}

// MARK: - Divisão

enum ModoDivisao: String, Codable, CaseIterable {
    case unico        // um gasto inteiro para uma pessoa
    case iguais       // partes iguais
    case valores      // valores em reais escolhidos
    case porcentagem  // porcentagens escolhidas
}

/// Quanto uma pessoa paga de um lançamento.
struct Parte: Codable, Hashable {
    var familiarID: UUID
    var valorCentavos: Int
    var percentual: Int?
}

enum OrigemDivisao: String, Codable {
    case manual, assistente, sugestao
}

/// Como um lançamento foi dividido. Regra: a soma das partes é o valor do lançamento.
struct Divisao: Codable, Hashable {
    var lancamentoID: String
    var modo: ModoDivisao
    var partes: [Parte]
    var origem: OrigemDivisao
    var criadoEm: Date

    func valor(de familiarID: UUID) -> Int {
        partes.filter { $0.familiarID == familiarID }.reduce(0) { $0 + $1.valorCentavos }
    }
}

/// "Fulano já me pagou" no mês.
struct Acerto: Codable, Hashable {
    var familiarID: UUID
    var mes: String
    var pagoEm: Date
}

/// Uma ação que pode ser desfeita. Guarda o "antes" e o "depois".
struct Acao: Codable, Identifiable, Hashable {
    enum Tipo: String, Codable { case divisao, acerto }

    var id: UUID
    var tipo: Tipo
    var descricao: String
    var data: Date
    // Divisão
    var lancamentoID: String?
    var divisaoAntes: Divisao?
    var divisaoDepois: Divisao?
    // Acerto
    var acertoAntes: Acerto?
    var acertoDepois: Acerto?
    var familiarID: UUID?
    var mes: String?
}

// MARK: - O que fica no cofre

/// Gaveta "faturas": recriável a partir do banco.
struct DadosFinanceiros: Codable {
    var cartoes: [Cartao] = []
    var lancamentos: [Lancamento] = []
    /// Horário em que o banco foi consultado pela última vez pelo Pluggy.
    var dadosDoBancoEm: Date?
    var ultimaSincronizacao: Date?
    /// Faturas fechadas, como o banco informa (para conferir o total). Opcional
    /// para os dados salvos por versões antigas continuarem abrindo.
    var faturas: [FaturaBanco]? = nil
    /// Faturas trazidas por arquivo (OFX/CSV), uma por cartão e mês.
    var importacoes: [FaturaImportada]? = nil
}

/// Registro de um arquivo importado: substitui o anterior do mesmo cartão e mês.
struct FaturaImportada: Codable, Hashable {
    var cartaoID: String
    var mes: String
    var importadoEm: Date
    var quantidade: Int
    var totalCentavos: Int
    var formato: String
}

/// Uma fatura fechada de um cartão, com o total que o banco cobrou.
struct FaturaBanco: Codable, Hashable {
    var id: String
    var cartaoID: String
    /// Mês do vencimento, "AAAA-MM".
    var mes: String
    var vencimento: Date
    var totalCentavos: Int
}

/// Gaveta "família": só existe neste iPhone.
struct DadosFamilia: Codable {
    var familiares: [Familiar] = []
    var configCartoes: [String: CartaoConfig] = [:]
    var divisoes: [String: Divisao] = [:]
    var acertos: [Acerto] = []
    var historico: [Acao] = []

    static let limiteHistorico = 50
}

// MARK: - Resumo do mês

struct ResumoPessoa: Identifiable, Hashable {
    var familiar: Familiar
    var totalCentavos: Int
    var porCartao: [String: Int]
    var pago: Bool
    var id: UUID { familiar.id }
}
