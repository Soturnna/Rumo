# Rumo

App pessoal de finanças para iPhone (SwiftUI, iOS 17+): lançamentos manuais, fatura por OFX/CSV/prints,
dívidas ("Devo"), meta da mudança e relatório em Markdown para agentes de IA.

Base: snapshot do Contas da Família. O plano de execução está em 22 etapas; o andamento fica em `PROGRESSO.md`.

**Etapa atual: 01, protótipo visual.** O app abre direto na demonstração (`Rumo/Demo`), só com dados
de exemplo na memória. Não abre cofre, rede, sensores nem pede permissões. O código herdado continua
no projeto, desligado, até a Etapa 02.

## Compilar e instalar (sem Mac)

Cada push na `main` roda no GitHub Actions: Gitleaks → testes no simulador → build Release sem assinatura →
`Rumo.ipa` + `Rumo.ipa.sha256` numa Release privada presa ao SHA do commit.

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
