import SwiftUI
import UIKit

/// Cores e fontes do visual "Vidro escuro": fundo quase preto com luzes
/// roxa, azul e rosa por trás de controles de Liquid Glass.
enum Theme {
    // Fundo
    static let fundo = Color(hex: "#07070C")
    static let manchas = [Color(hex: "#6D28D9"), Color(hex: "#0EA5E9"), Color(hex: "#F43F5E"), Color(hex: "#7C3AED")]

    // Texto (contraste ≥ 4.5:1 sobre o fundo e sobre o vidro escuro)
    static let texto = Color(hex: "#F4F4F8")
    static let textoSecundario = Color(hex: "#B4B4C6")
    static let segundoTom = Color(hex: "#B4B4C6")

    // Destaques
    static let roxo = Color(hex: "#A78BFA")
    static let roxoClaro = Color(hex: "#C4B5FD")
    static let azul = Color(hex: "#38BDF8")
    static let rosa = Color(hex: "#FB7185")

    // Ações e estados
    static let principalFundo = Color(hex: "#F4F4F8")
    static let principalTexto = Color(hex: "#07070C")
    static let sucesso = Color(hex: "#86EFAC")
    static let sucessoTexto = Color(hex: "#86EFAC")
    static let desfazer = Color(hex: "#FCD34D")
    static let desfazerTexto = Color(hex: "#2A1A00")
    static let alerta = Color(hex: "#FCD34D")
    static let alertaTexto = Color(hex: "#FDE68A")

    /// Fonte do sistema (SF), sempre por estilo para acompanhar o tamanho de texto do iPhone.
    static func fonte(_ estilo: Font.TextStyle, peso: Font.Weight = .regular) -> Font {
        .system(estilo, design: .default, weight: peso)
    }
}

extension Color {
    /// Cor a partir de "#RRGGBB". Texto inválido vira cinza.
    init(hex: String) {
        let limpo = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var valor: UInt64 = 0
        guard limpo.count == 6, Scanner(string: limpo).scanHexInt64(&valor) else {
            self = .gray
            return
        }
        self = Color(red: Double((valor >> 16) & 0xFF) / 255,
                     green: Double((valor >> 8) & 0xFF) / 255,
                     blue: Double(valor & 0xFF) / 255)
    }

    /// Claridade de "#RRGGBB" (0 a 1), para escolher texto escuro ou claro por cima.
    static func claridade(_ hex: String) -> Double {
        let limpo = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        guard limpo.count == 6, Scanner(string: limpo).scanHexInt64(&v) else { return 0.5 }
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

extension Familiar {
    var cor: Color { Color(hex: corHex) }
    /// Texto escuro sobre cores claras, branco sobre escuras.
    var corTexto: Color { Color.claridade(corHex) > 0.55 ? Color(hex: "#0B0B12") : .white }
}
