import SwiftUI
import UIKit

// MARK: - Títulos

/// Título da tela: linha grande e, embaixo, uma linha menor em cinza.
struct TituloDoisTons: View {
    var linha1: String
    var linha2: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(linha2)
                .font(Theme.fonte(.subheadline, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
            Text(linha1)
                .font(Theme.fonte(.largeTitle, peso: .bold))
                .foregroundStyle(Theme.texto)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Título de seção ("Cartões", "Sem dono").
struct TituloSecao: View {
    var texto: String
    var body: some View {
        Text(texto)
            .font(Theme.fonte(.title3, peso: .bold))
            .foregroundStyle(Theme.texto)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Pessoas

/// Círculo com a inicial e a cor da pessoa.
struct Avatar: View {
    var familiar: Familiar
    var tamanho: CGFloat = 32

    var body: some View {
        Text(familiar.iniciais)
            .font(.system(size: tamanho * 0.42, weight: .bold))
            .foregroundStyle(familiar.corTexto)
            .frame(width: tamanho, height: tamanho)
            .background(Circle().fill(familiar.cor))
            .accessibilityHidden(true)
    }
}

// MARK: - Botões

/// Ação principal: pílula clara sólida (uma por tela).
struct BotaoPrincipal: View {
    var titulo: String
    var icone: String?
    var habilitado: Bool = true
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 8) {
                Text(titulo)
                if let icone { Image(systemName: icone) }
            }
            .font(Theme.fonte(.headline, peso: .bold))
            .foregroundStyle(habilitado ? Theme.principalTexto : Theme.textoSecundario)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Capsule().fill(habilitado ? Theme.principalFundo : Color.white.opacity(0.10)))
            .shadow(color: Theme.roxo.opacity(habilitado ? 0.30 : 0), radius: 14, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!habilitado)
    }
}

/// Botão secundário de vidro.
struct BotaoVidro: View {
    var titulo: String
    var icone: String?
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 8) {
                if let icone { Image(systemName: icone) }
                Text(titulo)
            }
            .font(Theme.fonte(.subheadline, peso: .semibold))
            .foregroundStyle(Theme.texto)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 14)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .vidroBotao(22)
    }
}

/// Botão redondo de vidro só com ícone (Ajustes, Fechar, Voltar).
struct BotaoIcone: View {
    var icone: String
    var rotulo: String
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Image(systemName: icone)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.texto)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .vidroBotao(22)
        .accessibilityLabel(rotulo)
    }
}

/// Voltar: botão redondo de vidro com a seta.
struct BotaoVoltar: View {
    var titulo: String
    @Environment(\.dismiss) private var fechar

    var body: some View {
        BotaoIcone(icone: "chevron.left", rotulo: titulo) { fechar() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Desfazer" amarelo (o mesmo em todo o app).
struct BotaoDesfazer: View {
    var titulo = "Desfazer"
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.uturn.backward")
                Text(titulo)
            }
            .font(Theme.fonte(.subheadline, peso: .bold))
            .foregroundStyle(Theme.desfazerTexto)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Capsule().fill(Theme.desfazer))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
    }
}

/// Pílulas de escolha num trilho de vidro ("Nubank | Cartão Preto").
struct Segmentos<ID: Hashable>: View {
    var opcoes: [(id: ID, titulo: String)]
    @Binding var selecao: ID

    var body: some View {
        HStack(spacing: 2) {
            ForEach(opcoes, id: \.id) { opcao in
                let ativo = opcao.id == selecao
                Button { withAnimation(.snappy) { selecao = opcao.id } } label: {
                    Text(opcao.titulo)
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(ativo ? Theme.texto : Theme.textoSecundario)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(Color.white.opacity(ativo ? 0.18 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(ativo ? .isSelected : [])
            }
        }
        .padding(4)
        .vidro(23)
    }
}

// MARK: - Aviso com Desfazer

/// Aviso acima das abas: "Farmácia agora é de Maria. [Desfazer]".
/// Não some sozinho; fecha ao desfazer, ao tocar no X ou com a próxima ação.
struct AvisoDesfazer: View {
    @EnvironmentObject private var store: FamilyStore

    var body: some View {
        if let acao = store.avisoDesfazer {
            HStack(spacing: 8) {
                Text(acao.descricao)
                    .font(Theme.fonte(.subheadline, peso: .medium))
                    .foregroundStyle(Theme.texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                BotaoDesfazer { withAnimation { store.desfazerUltima() } }
                Button { withAnimation { store.fecharAviso() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.textoSecundario)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar aviso")
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .vidro(24)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .onAppear { UIAccessibility.post(notification: .announcement, argument: acao.descricao) }
        }
    }
}

// MARK: - Pequenos elementos

/// Etiqueta de atenção ("3 sem dono").
struct SeloAtencao: View {
    var texto: String

    var body: some View {
        Text(texto)
            .font(Theme.fonte(.caption, peso: .bold))
            .foregroundStyle(Theme.roxoClaro)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.roxo.opacity(0.18)))
    }
}

/// Cartão em miniatura com a cor do cartão físico.
struct MiniCartao: View {
    var cor: Color
    var largura: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: largura * 0.14, style: .continuous)
            .fill(LinearGradient(colors: [cor.opacity(0.75), cor], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: largura, height: largura * 0.64)
            .overlay(RoundedRectangle(cornerRadius: largura * 0.14, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 0.8))
            .accessibilityHidden(true)
    }
}

/// Barra fina de progresso ("12 de 18 separados").
struct BarraProgresso: View {
    var feitos: Int
    var total: Int

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.roxo, Theme.azul], startPoint: .leading, endPoint: .trailing))
                    .frame(width: total == 0 ? 0 : geo.size.width * CGFloat(feitos) / CGFloat(total))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("\(feitos) de \(total) gastos separados")
    }
}

/// De onde vêm os números: exemplo ou a última fatura importada.
struct LinhaAtualizacao: View {
    @EnvironmentObject private var store: FamilyStore

    var body: some View {
        if let texto {
            Label(texto, systemImage: "info.circle")
                .font(Theme.fonte(.footnote))
                .foregroundStyle(Theme.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var texto: String? {
        if store.modoExemplo { return "Dados de exemplo. Importe a fatura do cartão (arquivo ou prints) para começar." }
        guard let ultima = store.financas.importacoes?.max(by: { $0.importadoEm < $1.importadoEm }) else { return nil }
        return "Última fatura importada \(Fmt.quando(ultima.importadoEm))."
    }
}

/// Tamanho do texto do app (fica em Ajustes).
struct SeletorTamanhoLetra: View {
    @AppStorage(SettingsKey.textSize) private var tamanho = TextSize.medium.rawValue

    var body: some View {
        Picker("Tamanho do texto", selection: $tamanho) {
            ForEach(TextSize.allCases) { opcao in
                Text(opcao.label).tag(opcao.rawValue)
            }
        }
    }
}
