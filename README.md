# Lastro

Orçamento pessoal: um número por dia, até o próximo salário. O mês começa quando o salário cai, os gastos chegam sozinhos
e o app só pergunta o que não entendeu.

```
App/                  app para iPhone (SwiftUI, iOS 26 ou mais novo)
AppTests/             abre cada tela com dados de exemplo e fotografa
Packages/LastroKit/   as contas: meses, avisos do banco, importação, previsão. Sem interface.
project.yml           projeto do Xcode, gerado com XcodeGen
```

## Rodar

```sh
brew install xcodegen
xcodegen generate
open Lastro.xcodeproj
swift test --package-path Packages/LastroKit   # só as contas, em segundos
```

## Como os gastos entram

- **Na hora:** uma automação do Atalhos (iOS 27, gatilho Notificação) manda o aviso do banco para a ação "Anotar aviso do banco".
  Compras por aproximação usam o gatilho Carteira e a ação "Anotar compra da Carteira".
- **Uma vez por dia:** o Meu Pluggy confirma os avisos e completa o que faltou, sem repetir.
- **À mão:** extrato em OFX ou CSV, e gasto em dinheiro.

## TestFlight

Tudo que entra no `main` vira uma versão nova (`.github/workflows/testflight.yml`). Precisa destes segredos no repositório:
`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` e `APPLE_TEAM_ID`.

## Privacidade

Este repositório é público. Dados de verdade, arquivos de início e chaves nunca entram aqui: os exemplos são inventados.
