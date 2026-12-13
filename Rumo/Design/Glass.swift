import SwiftUI
import UIKit

/// Liquid Glass do iOS 26+ (vidro de verdade, que reflete o fundo e reage ao toque).
/// Em iOS anterior, o material do sistema com borda de luz. Com "Reduzir
/// transparência" ou "Aumentar contraste", um fundo sólido escuro.
struct Vidro: ViewModifier {
    var raio: CGFloat
    var interativo: Bool = false
    var destaque: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var semTransparencia
    @Environment(\.colorSchemeContrast) private var contraste

    @ViewBuilder
    func body(content: Content) -> some View {
        let forma = RoundedRectangle(cornerRadius: raio, style: .continuous)
        if semTransparencia || contraste == .increased {
            content
                .background(forma.fill(Color(hex: destaque ? "#2A2638" : "#17161F")))
                .overlay(forma.stroke(Color.white.opacity(0.35), lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(vidro, in: forma)
        } else {
            content
                .background(.ultraThinMaterial, in: forma)
                .background(forma.fill(Color.white.opacity(destaque ? 0.10 : 0.04)))
                .overlay(
                    forma.stroke(
                        LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        }
    }

    @available(iOS 26.0, *)
    private var vidro: Glass {
        let base = Glass.regular.tint(destaque ? Color.white.opacity(0.14) : Color.black.opacity(0.18))
        return interativo ? base.interactive() : base
    }
}

extension View {
    /// Superfície de vidro.
    func vidro(_ raio: CGFloat = 26) -> some View {
        modifier(Vidro(raio: raio))
    }

    /// Controle de vidro: reage ao toque no iOS 26+.
    func vidroBotao(_ raio: CGFloat = 22, destaque: Bool = false) -> some View {
        modifier(Vidro(raio: raio, interativo: true, destaque: destaque))
    }

    /// Mantido por compatibilidade: o texto claro sobre vidro escuro já tem contraste.
    func textoSobreVidro() -> some View { self }

    /// Teclado que sempre tem saída: botão OK em cima dele e rolar a tela fecha.
    func tecladoComOK() -> some View {
        self
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { fecharTeclado() }
                        .fontWeight(.semibold)
                }
            }
    }
}

/// Fecha o teclado de qualquer campo.
@MainActor
func fecharTeclado() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
