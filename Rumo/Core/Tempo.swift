import Foundation

/// Calendário do app: gregoriano, fuso de São Paulo.
enum CalendarioRumo {
    static let sp: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .current
        c.locale = Locale(identifier: "pt_BR")
        return c
    }()
}

/// Um mês de referência (competência): "2026-12".
struct Competencia: Codable, Hashable, Comparable, CustomStringConvertible {
    var ano: Int
    var mes: Int

    init(ano: Int, mes: Int) {
        let total = ano * 12 + (mes - 1)
        self.ano = total / 12
        self.mes = total % 12 + 1
    }

    init?(texto: String) {
        let p = texto.split(separator: "-")
        guard p.count == 2, let a = Int(p[0]), let m = Int(p[1]), (1...12).contains(m) else { return nil }
        self.init(ano: a, mes: m)
    }

    static func < (a: Competencia, b: Competencia) -> Bool { a.indice < b.indice }

    var indice: Int { ano * 12 + (mes - 1) }
    var description: String { String(format: "%04d-%02d", ano, mes) }

    func deslocar(_ meses: Int) -> Competencia { Competencia(ano: ano, mes: mes + meses) }

    /// Meses de `self` até `outra` (positivo se `outra` é depois).
    func meses(ate outra: Competencia) -> Int { outra.indice - indice }

    var quantidadeDeDias: Int {
        let comps = DateComponents(year: ano, month: mes, day: 1, hour: 12)
        guard let d = CalendarioRumo.sp.date(from: comps),
              let r = CalendarioRumo.sp.range(of: .day, in: .month, for: d) else { return 30 }
        return r.count
    }

    /// O dia pedido, ajustado ao último dia do mês quando ele não existe (31 em fevereiro → 28/29).
    func dia(_ d: Int) -> DiaCivil { DiaCivil(ano: ano, mes: mes, dia: min(max(d, 1), quantidadeDeDias)) }

    static let nomesMeses = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                             "agosto", "setembro", "outubro", "novembro", "dezembro"]

    /// "dezembro de 2026"
    var nome: String { "\(Self.nomesMeses[mes - 1]) de \(ano)" }
    /// "Dezembro de 2026"
    var nomeTitulo: String { nome.prefix(1).uppercased() + nome.dropFirst() }
    /// "dez/26"
    var curto: String { "\(Self.nomesMeses[mes - 1].prefix(3))/\(String(ano).suffix(2))" }
}

/// Um dia do calendário, sem hora nem fuso (o que a pessoa chama de "dia 26").
struct DiaCivil: Codable, Hashable, Comparable, CustomStringConvertible {
    var ano: Int
    var mes: Int
    var dia: Int

    init(ano: Int, mes: Int, dia: Int) {
        self.ano = ano
        self.mes = mes
        self.dia = dia
    }

    init(_ data: Date) {
        let c = CalendarioRumo.sp.dateComponents([.year, .month, .day], from: data)
        self.init(ano: c.year ?? 2000, mes: c.month ?? 1, dia: c.day ?? 1)
    }

    static func hoje(_ agora: Date = Date()) -> DiaCivil { DiaCivil(agora) }

    static func < (a: DiaCivil, b: DiaCivil) -> Bool {
        (a.ano, a.mes, a.dia) < (b.ano, b.mes, b.dia)
    }

    var competencia: Competencia { Competencia(ano: ano, mes: mes) }

    /// Meio-dia em São Paulo: longe da virada de dia em qualquer fuso razoável.
    var data: Date {
        CalendarioRumo.sp.date(from: DateComponents(year: ano, month: mes, day: dia, hour: 12)) ?? Date()
    }

    /// Dias de `self` até `outro` (positivo se `outro` é depois).
    func dias(ate outro: DiaCivil) -> Int {
        CalendarioRumo.sp.dateComponents([.day], from: data, to: outro.data).day ?? 0
    }

    func somandoDias(_ n: Int) -> DiaCivil {
        DiaCivil(CalendarioRumo.sp.date(byAdding: .day, value: n, to: data) ?? data)
    }

    /// "13/12/2026"
    var description: String { String(format: "%02d/%02d/%04d", dia, mes, ano) }
    /// "13/12"
    var curto: String { String(format: "%02d/%02d", dia, mes) }

    /// "Hoje", "Ontem" ou "13 de dezembro".
    func rotulo(hoje: DiaCivil = .hoje()) -> String {
        if self == hoje { return "Hoje" }
        if self == hoje.somandoDias(-1) { return "Ontem" }
        if self == hoje.somandoDias(1) { return "Amanhã" }
        let base = "\(dia) de \(Competencia.nomesMeses[mes - 1])"
        return ano == hoje.ano ? base : "\(base) de \(ano)"
    }
}
