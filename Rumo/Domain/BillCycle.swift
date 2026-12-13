import Foundation

/// Em que fatura cada compra cai (lições do Fluxo, ver guia do Open Finance):
/// 1. `billForecastDate` ("AAAA-MM") do banco, quando vier: é o mais confiável;
/// 2. senão, pelo dia de fechamento: compra NO dia do fechamento ou depois
///    vai para a fatura do mês seguinte;
/// 3. sem dia de fechamento conhecido, o mês da própria compra.
/// O nome do mês é o do VENCIMENTO, como a pessoa fala ("a fatura de janeiro"):
/// se o vencimento cai antes do dia de fechamento, ele é no mês seguinte ao fechamento.
enum BillCycle {
    static var calendario: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .current
        return c
    }()

    static func mesFatura(data: Date, previsaoBanco: String?, diaFechamento: Int?,
                          diaVencimento: Int? = nil) -> String {
        if let previsaoBanco, valido(previsaoBanco) { return previsaoBanco }
        let c = calendario.dateComponents([.year, .month, .day], from: data)
        guard let ano = c.year, let mes = c.month, let dia = c.day else { return "" }
        guard let fechamento = diaFechamento, (1...31).contains(fechamento) else { return texto(ano, mes) }
        // Mês em que a fatura dessa compra fecha…
        var meses = dia >= fechamento ? 1 : 0
        // …e o vencimento, se cair num dia antes do fechamento, é no mês seguinte.
        if let vence = diaVencimento, (1...31).contains(vence), vence < fechamento { meses += 1 }
        return deslocar(texto(ano, mes), por: meses)
    }

    /// A fatura "de agora": a que recebe as compras feitas hoje.
    static func mesAtual(diaFechamento: Int?, diaVencimento: Int? = nil, hoje: Date = Date()) -> String {
        mesFatura(data: hoje, previsaoBanco: nil, diaFechamento: diaFechamento, diaVencimento: diaVencimento)
    }

    static func deslocar(_ mes: String, por meses: Int) -> String {
        guard let p = partes(mes) else { return mes }
        let (ano, m) = p
        let total = ano * 12 + (m - 1) + meses
        return texto(total / 12, total % 12 + 1)
    }

    /// "dezembro" ou "janeiro de 2027" (o ano só aparece se não for o atual).
    static func nome(_ mes: String, hoje: Date = Date()) -> String {
        guard let p = partes(mes) else { return mes }
        let (ano, m) = p
        let nomes = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                     "agosto", "setembro", "outubro", "novembro", "dezembro"]
        let anoAtual = calendario.component(.year, from: hoje)
        return ano == anoAtual ? nomes[m - 1] : "\(nomes[m - 1]) de \(ano)"
    }

    static func valido(_ mes: String) -> Bool { partes(mes) != nil }

    private static func partes(_ mes: String) -> (Int, Int)? {
        let p = mes.split(separator: "-")
        guard mes.count == 7, p.count == 2, let a = Int(p[0]), let m = Int(p[1]),
              (2000...2100).contains(a), (1...12).contains(m) else { return nil }
        return (a, m)
    }

    private static func texto(_ ano: Int, _ mes: Int) -> String {
        String(format: "%04d-%02d", ano, mes)
    }
}
