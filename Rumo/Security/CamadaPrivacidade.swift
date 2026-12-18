import SwiftUI
import UIKit

/// Janela própria por cima de TUDO (inclusive folhas e alertas abertos): o bloqueio e a capa de
/// privacidade não podem ficar atrás de um editor aberto, nem na miniatura do seletor de apps.
@MainActor
final class CamadaPrivacidade {
    enum Modo: Equatable { case nenhum, capa, bloqueio }

    static let shared = CamadaPrivacidade()
    private var janela: UIWindow?
    private var anterior: UIWindow?
    private(set) var modo: Modo = .nenhum

    func aplicar(_ novo: Modo, lock: AppLock) {
        guard novo != modo else { return }
        modo = novo
        switch novo {
        case .nenhum:
            janela?.isHidden = true
            janela?.rootViewController = nil
            anterior?.makeKey()
            anterior = nil
        case .capa, .bloqueio:
            guard let cena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let w = janela ?? UIWindow(windowScene: cena)
            w.windowLevel = .alert + 1
            w.backgroundColor = .clear
            let conteudo: AnyView = novo == .bloqueio
                ? AnyView(TelaBloqueio().environmentObject(lock).preferredColorScheme(.light))
                : AnyView(CapaPrivacidade().preferredColorScheme(.light))
            let host = UIHostingController(rootView: conteudo)
            host.view.backgroundColor = .clear
            // VoiceOver não lê nem toca o que está atrás.
            host.view.accessibilityViewIsModal = true
            w.rootViewController = host
            if novo == .bloqueio {
                if anterior == nil { anterior = cena.windows.first { $0.isKeyWindow && $0 !== w } }
                w.makeKeyAndVisible()
            } else {
                w.isHidden = false
            }
            janela = w
        }
    }
}
