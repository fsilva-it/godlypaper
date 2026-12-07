# GodlyPaper

Papéis de parede animados em código aberto para macOS. Roda vídeos e páginas web/HTML atrás dos ícones da área de trabalho, com galeria comunitária e controle de energia.

## Principais recursos

- **Swift nativo:** decodificação HEVC por hardware via AVFoundation (~2% de CPU em reprodução, ~0% pausado), sem Electron.
- **Vídeo e Web/HTML:** inclui camada de compatibilidade para a API JS documentada de papéis de parede web do Wallpaper Engine.
- **Gestão de energia:** pausa automaticamente quando coberto por janelas ou apps em tela cheia, em política de bateria e ao bloquear/suspender o Mac.
- **Múltiplos monitores:** configuração independente por tela, preservada após reconexão e reinício.
- **Galeria aberta:** moderada por pull requests, verificada por SHA-256, sem contas e sem servidor próprio.
- **Distribuição nativa:** DMG notarizado, Homebrew e atualizações automáticas via Sparkle.

## Compilar a partir do código

Requer macOS 14+ e Xcode Command Line Tools:

```sh
git clone https://github.com/fsilva-it/godlypaper
cd godlypaper
Scripts/build_app.sh          # gera build/GodlyPaper.app
open build/GodlyPaper.app
```

O projeto é um pacote SwiftPM padrão: `swift build` compila direto e `Scripts/test.sh` executa a suíte de testes.

## Uso

Pelo ícone na barra de menus, escolha **Choose Video...** ou **Choose Web Wallpaper...** para começar rápido, ou abra **Open Library...** para importar arrastando arquivos (`.mp4`, `.mov`, `.m4v`, pacotes `.godlypaper` e pastas web do Wallpaper Engine), atribuir por monitor, ajustar propriedades ao vivo e navegar pela galeria comunitária.

## Links

- Galeria comunitária: https://github.com/fsilva-it/godlypaper-gallery
- Homebrew tap: https://github.com/fsilva-it/homebrew-godlypaper

## Licença

[GPL-3.0](LICENSE). Os schemas JSON e o formato de pacote são CC0.
