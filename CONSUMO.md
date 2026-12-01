# Consumo (macOS)

Medido em Apple Silicon (`arm64`, macOS), com o executável de produção gerado por `scripts/build-app.sh` (`swift build -c release -Xswiftc -O` + `strip -x`).

| Versão | Binário (Mach-O) | Bundle `VShot.app` | Instalador `.dmg` | RAM parada (Monitor de Atividade / `phys_footprint`) | RAM parada (RSS com frameworks do sistema) |
|---|---|---|---|---|---|
| 1.0.0 — Swift nativo completo | 812 KB | 1,3 MB | 1,0 MB | 11 MB | 67,4 MB |

## O que cada número quer dizer

- **Binário (812 KB)**: executável Mach-O ARM64 único, sem dependências externas (usa apenas frameworks nativos do macOS: AppKit, CoreGraphics, CoreText, ImageIO, ScreenCaptureKit, Vision, ServiceManagement e Carbon).
- **Bundle `VShot.app` (1,3 MB)**: inclui o binário, `Info.plist`, `AppIcon.icns` (todas as 10 resoluções padrão e Retina, de 16×16 a 512×512@2x) e os 25 ícones vetoriais SVG embutidos.
- **Instalador `.dmg` (1,0 MB)**: imagem comprimida UDZO com `VShot.app` e atalho para `Applications`.
- **Physical Footprint (11 MB)**: memória privada real reportada pelo Monitor de Atividade do macOS (`footprint -p <pid>`) enquanto o app aguarda na barra de menus. O restante do RSS são páginas compartilhadas do dyld shared cache (AppKit/CoreGraphics) já residentes no sistema.
- **Liberação imediata após capturas**: cada operação de captura, recorte, codificação PNG e reconhecimento Vision roda dentro de `autoreleasepool`, e as janelas (editor, configurações e guia inicial) são desalocadas ao fechar.
- **Observação eficiente de `vshot.conf`**: usa `DispatchSource.makeFileSystemObjectSource` (`kqueue`) para reagir instantaneamente a edições no arquivo de configuração sem acordar a CPU continuamente.

## Como medir

```bash
./scripts/build-app.sh
./scripts/medir-consumo.sh
```
