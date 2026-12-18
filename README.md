# Rumo

App pessoal de finanças para iPhone (SwiftUI, iOS 17+): lançamentos manuais, fatura por OFX/CSV/prints,
dívidas ("Devo"), meta da mudança e relatório em Markdown para agentes de IA.

Base: snapshot do Contas da Família. O plano de execução está em 22 etapas; o andamento fica em `PROGRESSO.md`.

**Estágio: etapas 01–12 + correções da auditoria de 17/12/2026.** Os dados reais ficam num cofre cifrado
(AES-GCM, chave no Keychain, só neste aparelho, fora do backup do iCloud). Para não depender do aparelho,
use **Ajustes › Cópia de segurança** (arquivo `.rumo` cifrado com uma senha sua). Meta, Assistente e
Relatório ainda são demonstração. Nenhuma chamada de rede é feita.

Repositório público: prints, testes, fixtures e logs usam **só dados inventados**.

## Compilar e instalar (sem Mac)

Cada push na `main` roda no GitHub Actions: Gitleaks → testes no simulador + passeio pelas telas com o
Maestro (build Debug, dados inventados) → build Release sem assinatura → `Rumo.ipa` + `Rumo.ipa.sha256`
numa Release pública presa ao SHA do commit. Só o commit que ainda é o último da `main` vira Release;
um build superado fica só como artefato do Actions (30 dias).

Instalação: **iOSGods App+** (IPA próprio). Antes, confira o hash no PowerShell, na pasta dos dois arquivos:

```powershell
$esperado = ((Get-Content -Raw .\Rumo.ipa.sha256).Trim() -split '\s+')[0]
$obtido = (Get-FileHash -Algorithm SHA256 .\Rumo.ipa).Hash
if ($esperado -notmatch '^[a-fA-F0-9]{64}$' -or $obtido -ne $esperado) { throw 'Hash divergente. Pare.' }
"SHA-256 conferido $obtido"
```

## Segurança

- Nenhum segredo no código; Gitleaks em todo push; actions fixadas por SHA completo; XcodeGen em versão fixa com hash conferido.
- Só o job final tem permissão de escrita, e só para criar a Release.
