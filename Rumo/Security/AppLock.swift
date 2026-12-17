import SwiftUI
import LocalAuthentication

/// Bloqueio do app por Face ID.
///
/// - Ao sair do app, uma tela opaca cobre tudo; voltar pede Face ID
///   (ou o código do iPhone, se o rosto não for reconhecido).
/// - Afrouxar uma proteção ou salvar credenciais também pede identidade.
/// - O tempo fora do app é medido por relógio monotônico (não muda se a
///   pessoa alterar o horário do aparelho).
@MainActor
final class AppLock: ObservableObject {
    @Published private(set) var isLocked: Bool
    @Published private(set) var errorMessage: String?
    @Published private(set) var isAuthenticating = false

    /// Tempo em segundo plano antes de pedir o Face ID de novo.
    nonisolated static let graceSeconds: UInt64 = 60

    private var backgroundedAt: UInt64?
    private var didAutoPrompt = false
    /// Relógio monotônico em nanossegundos (trocável nos testes).
    private let relogio: () -> UInt64

    init(relogio: @escaping () -> UInt64 = AppLock.monotonicNow) {
        self.relogio = relogio
        SettingsDefaults.register()
        isLocked = UserDefaults.standard.bool(forKey: SettingsKey.requireAuth) && !ModoTesteUI.ativo
    }

    /// Voltou depois de 60 segundos ou mais fora do app: pede o Face ID de novo.
    nonisolated static func precisaBloquear(saiuEm: UInt64, voltouEm: UInt64) -> Bool {
        guard voltouEm >= saiuEm else { return true }
        return (voltouEm - saiuEm) / 1_000_000_000 >= graceSeconds
    }

    private var requireAuth: Bool { UserDefaults.standard.bool(forKey: SettingsKey.requireAuth) }

    /// Pede a identidade da pessoa. O app nunca vê o rosto nem o código:
    /// só recebe "confirmado" ou "não confirmado" do iOS.
    func authenticate(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let context = LAContext()
        context.localizedCancelTitle = "Cancelar"
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            errorMessage = "Defina um código no iPhone (Ajustes › Face ID e Código) para proteger o app."
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            errorMessage = nil
            return ok
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel, .notInteractive].contains(error.code) {
            errorMessage = nil
            return false
        } catch {
            errorMessage = "Não foi possível confirmar. Tente de novo."
            return false
        }
    }

    func unlock() async {
        guard isLocked else { return }
        if await authenticate(reason: "Abrir o Rumo") {
            isLocked = false
        }
    }

    /// Desligar o Face ID é afrouxar a proteção: pede identidade. Ligar, não.
    func setRequireAuth(_ on: Bool) async -> Bool {
        if !on {
            guard await authenticate(reason: "Desligar o Face ID do app") else { return false }
        }
        UserDefaults.standard.set(on, forKey: SettingsKey.requireAuth)
        return true
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            backgroundedAt = relogio()
            didAutoPrompt = false
        case .active:
            if let since = backgroundedAt {
                if requireAuth && Self.precisaBloquear(saiuEm: since, voltouEm: relogio()) { isLocked = true }
                backgroundedAt = nil
            }
            if isLocked && !didAutoPrompt {
                didAutoPrompt = true
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    await self?.unlock()
                }
            }
        default:
            break
        }
    }

    nonisolated static func monotonicNow() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }
}
