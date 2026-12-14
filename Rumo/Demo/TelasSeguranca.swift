import SwiftUI

/// Cobre tudo até o Face ID confirmar.
struct TelaBloqueio: View {
    @EnvironmentObject private var lock: AppLock

    var body: some View {
        ZStack {
            FundoRumo()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(RumoCor.destaque)
                    .frame(width: 84, height: 84)
                    .vidroClaro(42)
                    .accessibilityHidden(true)
                Text("Rumo bloqueado")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(RumoCor.texto)
                if let msg = lock.errorMessage {
                    Text(msg)
                        .font(.subheadline)
                        .foregroundStyle(RumoCor.erro)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                BotaoPilula(titulo: "Desbloquear", icone: "faceid", estilo: .verde) {
                    Task { await lock.unlock() }
                }
                .frame(maxWidth: 260)
                .disabled(lock.isAuthenticating)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Fora de foco: só o fundo e o nome, sem nenhum valor.
struct CapaPrivacidade: View {
    var body: some View {
        ZStack {
            FundoRumo()
            Text("Rumo")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(RumoCor.texto)
        }
        .accessibilityHidden(true)
    }
}

/// O cofre existe mas não abriu: nada é apagado, nada é gravado.
struct TelaCofreBloqueado: View {
    let motivo: MotivoBloqueio

    var body: some View {
        ZStack {
            FundoRumo()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "exclamationmark.lock.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(RumoCor.erro)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(RumoCor.erroFundo))
                        .accessibilityHidden(true)
                    Text(motivo.titulo)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(RumoCor.texto)
                        .accessibilityAddTraits(.isHeader)
                    Text(motivo.explicacao)
                        .font(.body)
                        .foregroundStyle(RumoCor.texto)
                    Text("O app não vai gravar nada enquanto o cofre estiver assim, para não arriscar seus dados.")
                        .font(.subheadline)
                        .foregroundStyle(RumoCor.secundario)
                }
                .cartaoRumo()
                .padding(RumoEspaco.margem)
                .padding(.top, 40)
            }
        }
    }
}

/// "Gasto registrado · Desfazer", logo acima da barra de abas, por alguns segundos.
struct AvisoDesfazer: View {
    @EnvironmentObject private var store: RumoStore

    var body: some View {
        Group {
            if let acao = store.ultimaAcao {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                    Text(acao)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RumoCor.texto)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    if store.podeDesfazer {
                        Button("Desfazer") { store.desfazer() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RumoCor.destaque)
                            .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .vidroClaro(26)
                .task(id: acao) {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    if store.ultimaAcao == acao { store.esquecerAviso() }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.ultimaAcao)
    }
}
