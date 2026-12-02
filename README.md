# VShot (macOS)

Aplicação nativa residente na barra de menus do macOS, escrita em **Swift** puro (AppKit, CoreGraphics, ScreenCaptureKit, Vision e Carbon), sem dependências externas. Fica parada consumindo quase nada de memória e captura a tela sob demanda, salvando um PNG na pasta `capturas/`.

| Atalho de fábrica | O que faz |
|---|---|
| `Cmd+Shift+1` | Captura a tela inteira (todos os monitores) e salva na hora |
| `Cmd+Shift+2` | Congela a tela e deixa arrastar um retângulo; só a área escolhida é salva |
| `Cmd+Shift+3` | Captura o monitor em que o ponteiro está — ou todos, se configurado — e abre no editor |
| `Cmd+Shift+4` | Congela a tela e extrai o conteúdo de um QR code ou texto (OCR nativo com acentos em português) direto para a área de transferência |

Não tem janela principal nem ícone no Dock (`LSUIElement = true`): o ícone na barra de menus é toda a interface. Clique para escolher qualquer um dos quatro modos, abrir as configurações ou sair; clique duplo captura a tela inteira.

## Por que Swift nativo no macOS?

- **Binário nativo ARM64 otimizado (`-O`)** sem runtime de GC, sem Electron e sem dependências de terceiros.
- **Zero permissões de Acessibilidade** para atalhos globais (via Carbon `RegisterEventHotKey`).
- **Captura de tela em resolução Retina nativa** via `ScreenCaptureKit` (`SCScreenshotManager`), preservando todos os pixels físicos e múltiplos monitores (inclusive coordenadas negativas).
- **OCR e leitura de QR code acelerados pelo Neural Engine/GPU** via Apple `Vision` (`VNDetectBarcodesRequest` + `VNRecognizeTextRequest`), com suporte nativo a português (`pt-BR`/`pt-PT`) sem instalar pacotes extras e fallback para QR code espelhado.
- **Desenho vetorial suave e rápido** com `CoreGraphics` + `ImageIO` (codificação PNG nativa) e cache em duas etapas na janela do editor (mover o cursor sobre a imagem redesenha apenas o bloco do conta-gotas).
- **Observação de `vshot.conf` via `kqueue`** (`DispatchSourceFileSystemObject`), recarregando configurações imediatamente sem desperdício de CPU.

## Instalação

Baixe o arquivo **`VShot-1.0.1-macOS.dmg`** na página de **Releases**, abra o `.dmg` e arraste **`VShot.app`** para a pasta **Aplicativos**.

> **Aviso de segurança na primeira abertura ("O Item VShot Não Foi Aberto"):**
> Como o VShot é distribuído sem notarização paga da Apple, na primeira execução o macOS pode exibir o aviso *"A Apple não pôde verificar se o item VShot está livre de algum malware..."*. Para liberar o uso:
> 1. Clique em **OK** no aviso (não clique em *Mover para o Lixo*).
> 2. Abra **Ajustes do Sistema → Privacidade e Segurança**.
> 3. Role até a seção **Segurança**, localize a mensagem sobre o **VShot** e clique em **Abrir Mesmo Assim** (confirme com sua senha ou Touch ID, se solicitado).
>
> *(Alternativa via Terminal: `xattr -dr com.apple.quarantine /Applications/VShot.app`)*

Na primeira captura, o macOS pedirá permissão em **Ajustes do Sistema → Privacidade e Segurança → Gravação de Tela**.

## Configuração (janela gráfica e `vshot.conf`)

Clique em **Configurações…** no menu da barra para abrir a janela nativa de configurações (com abas **Geral**, **Atalhos** com gravador de teclas e aviso de conflitos ao vivo, e **Ferramentas**). A janela só existe na memória enquanto está aberta e salva tudo em:

- **Configuração:** `~/Library/Application Support/VShot/vshot.conf`
- **Capturas (padrão):** `~/Pictures/VShot` (configurável para qualquer pasta)

Para quem prefere editar em texto puro, há o botão **Editar vshot.conf…** dentro da janela; salvar o arquivo recarrega as configurações automaticamente.

| Opção | O que decide | De fábrica |
|---|---|---|
| `captura_tela`, `captura_area`, `captura_editor`, `captura_texto` | Atalhos globais dos quatro modos | `Cmd+Shift+1`, `2`, `3` e `4` |
| `copiar`, `salvar`, `desfazer`, `refazer` | Atalhos das ações no editor | `Cmd+C`, `Cmd+S`, `Cmd+Z`, `Cmd+Shift+Z` |
| `selecionar`, `seta`, `texto`, `regua`, `retangulo`, `moldura`, `traco_livre`, `lupa`, `borrar`, `marca_texto`, `numerador`, `elipse`, `linha` | Tecla de cada ferramenta no editor | `V`, `A`, `T`, `U`, `R`, `K`, `D`, `M`, `B`, `H`, `C`, `O`, `L` |
| `zoom` | Qual roda aproxima: `roda`, `ctrl+roda` ou `shift+roda` | `roda` |
| `pasta` | Pasta das capturas (caminho completo ou nome dentro de Imagens) | `~/Pictures/VShot` |
| `capturar_todos_monitores` | Editor captura todos os monitores (`sim`) ou só o do ponteiro (`nao`) | `nao` |
| `iniciar_com_macos` | Abrir no Início da Sessão (`SMAppService.mainApp`): `sim` ou `nao` | `sim` |
| `alinhar_bordas` | Encaixe e guias de alinhamento (`sim` ou `nao`) | `sim` |

> **Conflitos com atalhos do macOS (como localizar e desativar):**
> Ao iniciar ou recarregar `vshot.conf`, o VShot verifica automaticamente os atalhos ativos do macOS (`CopySymbolicHotKeys`) e mostra exatamente quais teclas conflitam e com qual função do sistema. Para liberar os atalhos no macOS:
> 1. Abra **Ajustes do Sistema → Teclado → Atalhos de Teclado…**
> 2. Na barra lateral esquerda, selecione a categoria indicada no aviso do VShot — para os atalhos de fábrica `Cmd+Shift+3` e `Cmd+Shift+4`, abra **Capturas de Tela** (outros conflitos comuns ficam em **Spotlight**, **Mission Control**, **Layouts de Teclado**, **Serviços** ou **Atalhos de Apps**).
> 3. Desmarque os itens em conflito — por exemplo, em **Capturas de Tela**:
>    - **`Shift+Command+3` (`Cmd+Shift+3`)**: *Salvar imagem da tela como arquivo*
>    - **`Shift+Command+4` (`Cmd+Shift+4`)**: *Salvar seleção como arquivo*
> 4. Se preferir manter os atalhos nativos do macOS, troque os atalhos do VShot em **Configurações… → Atalhos** (ou em `vshot.conf`).

## O editor

Abre centrado na área útil do monitor sob o ponteiro, em 100% quando couber, ou ajustado à tela. Janela redimensionável e maximizável, com as 13 ferramentas da versão Windows na mesma ordem:

1. **Selecionar e recortar (`V`)** — clique sobre uma marcação para selecionar/mover/redimensionar; arraste sobre área vazia (> 8 px) para recorte não destrutivo.
2. **Seta (`A`)** — 4 pontas (cheia, afunilada, simples e dupla); `Shift` prende em 0°, 45° e 90°.
3. **Texto (`T`)** — digitação direta no canvas com suporte nativo a acentos/teclas mortas do macOS, balão ou texto solto, `Enter` quebra linha, `Cmd+Enter` confirma, duplo clique com Selecionar reabre.
4. **Régua (`U`)** — medição manual ou automática por teclado segurando `1` (vertical), `2` (horizontal) ou setas (até a borda da faixa de cor com tolerância 12); clique esquerdo adiciona, soltar cancela.
5. **Retângulo (`R`)** — cantos arredondados/retos e preenchimento contorno/translúcido/opaco; `Shift` força quadrado.
6. **Moldura (`K`)** — instância única com cor sólida, largura (`10..120 px`), cantos arredondados/retos e sombra concêntrica.
7. **Traço livre (`D`)** — curva cardinal suavizada (Catmull-Rom) e ponto em clique seco.
8. **Lupa (`M`)** — ampliação 3× sem interpolação (pixels nítidos), redonda ou retangular, origem e lente com alças independentes.
9. **Borrar (`B`)** — mosaico por média exata de blocos ou apagamento pela cor média da área.
10. **Marca-texto (`H`)** — traço largo translúcido (amarelo, espessura 12 por padrão).
11. **Numerador (`C`)** — balões numerados automaticamente (círculo, ponta fina e ponta grossa com alça girável); apagar um do meio renumera os seguintes.
12. **Elipse (`O`)** — inscrita no arrasto, 3 modos de preenchimento; `Shift` força círculo.
13. **Linha (`L`)** — contínua ou pontilhada; `Shift` prende em 0°, 45° e 90°.

E mais:
- **Alinhar às bordas** (botão na barra): guias tracejadas magenta e encaixe ao mover, redimensionar e criar.
- **Conta-gotas**: lê o pixel real da imagem de trabalho; `Tab` copia no formato escolhido (`#HEX`, `HEX`, `CSS`, `RGB`, `Android`, `UIColor`, `C#`, `OKLCH`) e `Shift+Tab` copia a cor mais escura ao redor do ponteiro.
- **Redimensionar**: `25%`, `33%`, `50%`, `1×`, `2×`, `4×` com desfazer/refazer completo.
- **Zoom da vista**: até 800%, mantendo o ponto sob o cursor fixo; botão direito arrasta; `Cmd +`, `Cmd −`, `Cmd 0`, `Cmd 1`, `Cmd 2`.
- **Faixa de texto copiado (`Ctrl+Shift+5`)**: para texto de múltiplas linhas, exibe faixa flutuante no topo central sem roubar foco, com botão **Remover quebras de linha** e permanência enquanto o ponteiro estiver sobre ela.

## Compilar e empacotar (`VShot.app` e `.dmg`)

Requer macOS 14+ e Command Line Tools (`swift`).

```bash
./scripts/build-app.sh   # gera build/VShot.app
./scripts/build-dmg.sh   # gera build/VShot-1.0.1-macOS.dmg
```

Para abrir o aplicativo compilado localmente:

```bash
open build/VShot.app
```

## Testar

```bash
swift test --enable-swift-testing --disable-xctest
```

Caso rode apenas com Command Line Tools (sem Xcode completo), passe o caminho do plugin de macros:

```bash
swift test --enable-swift-testing --disable-xctest \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

## Consumo

Os números medidos estão em [CONSUMO.md](CONSUMO.md) e o script de medição em [scripts/medir-consumo.sh](scripts/medir-consumo.sh).
