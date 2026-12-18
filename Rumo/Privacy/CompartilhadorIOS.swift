import SwiftUI
import UIKit

/// Etapa 19 · Folha nativa de compartilhar. Só aceita `ConteudoSeguro`.
/// O arquivo temporário fica protegido, fora do backup, e é apagado ao terminar, ao cancelar
/// e na próxima abertura do app (se algo interromper).
enum CompartilhadorIOS {
    static var pasta: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("relatorios", isDirectory: true)
    }

    static func arquivo(_ conteudo: ConteudoSeguro, nome: String) throws -> URL {
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        var url = pasta.appendingPathComponent(nome)
        try conteudo.dados.write(to: url, options: [.atomic, .completeFileProtection])
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        try url.setResourceValues(valores)
        return url
    }

    static func limpar() {
        try? FileManager.default.removeItem(at: pasta)
    }
}

/// UIActivityViewController com aviso de conclusão (entregue ao app escolhido ou cancelado).
struct FolhaCompartilhar: UIViewControllerRepresentable {
    let itens: [Any]
    let terminou: (_ entregue: Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: itens, applicationActivities: nil)
        // Sem salvar em fotos/contatos nem imprimir: o relatório é para um app de IA ou Arquivos.
        vc.excludedActivityTypes = [.assignToContact, .saveToCameraRoll, .addToReadingList, .print, .postToFacebook, .postToTwitter]
        vc.completionWithItemsHandler = { _, concluido, _, _ in terminou(concluido) }
        return vc
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
