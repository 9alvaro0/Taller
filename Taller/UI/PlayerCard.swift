import AppKit
import SwiftUI
import TallerCore

/// Mini reproductor de música (Spotify o Apple Music) al pie de la barra lateral (boceto Reproductor-3: tarjeta con el
/// color del disco). Ningún control acepta el foco del teclado: un clic aquí no se lo quita a la
/// terminal.
struct PlayerCard: View {
    let player: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: NowPlayingState { player.state }
    private var palette: CardPalette { state.display == .track ? player.palette : .neutral }

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(palette.background), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(palette.border)))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: palette)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(player.activeService.map { "Reproductor de \($0.displayName)" } ?? "Reproductor de música")
    }

    @ViewBuilder
    private var content: some View {
        switch player.card {
        case .hidden:
            EmptyView()
        case .invite(let services):
            invite(services)
        case .player:
            playerContent
        }
    }

    /// Invitación a conectar: solo sale con la app de música abierta y sin permiso todavía, y la ✕
    /// la quita para siempre (se conecta después desde Ajustes).
    private func invite(_ services: [MusicService]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 6) {
                message(title: "Controla tu música desde Taller", detail: nil)
                Button(action: player.dismissInvite) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .cardButton()
                .help("No volver a mostrar. Puedes conectarla en Ajustes.")
                .accessibilityLabel("No volver a mostrar")
            }
            ForEach(services, id: \.self) { service in
                Button { player.connect(service) } label: {
                    Text("Conectar con \(service.displayName)")
                        .font(Theme.chrome(13, .medium))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(Theme.footerButtonBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.controlBorder))
                        .contentShape(Rectangle())
                }
                .cardButton()
                .help("macOS te pedirá permiso para que Taller controle \(service.displayName)")
            }
        }
    }

    @ViewBuilder
    private var playerContent: some View {
        switch state.display {
        case .notRunning, .notConnected, .denied:
            EmptyView()
        case .nothingPlaying:
            VStack(spacing: 10) {
                message(title: "Nada sonando", detail: nil)
                controls
            }
        case .track:
            if let track = state.track {
                trackView(track)
            }
        }
    }

    private func message(title: String, detail: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.chrome(13, .medium))
                    .foregroundStyle(Theme.text)
                if let detail {
                    Text(detail)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Canción

    private func trackView(_ track: TrackInfo) -> some View {
        VStack(spacing: 8) {
            if player.artworkExpanded {
                artworkButton(size: 168, radius: 10)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            }
            HStack(spacing: 10) {
                if !player.artworkExpanded {
                    artworkButton(size: 44, radius: 5)
                        .transition(.opacity)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Equalizer(color: Color(palette.accent), playing: state.isPlaying,
                                  animated: state.isPlaying && player.isOnScreen && !reduceMotion)
                        Text(state.isPlaying ? "Sonando" : "En pausa")
                            .font(Theme.chrome(11))
                            .foregroundStyle(Color(palette.secondaryText))
                    }
                    Text(track.name)
                        .font(Theme.chrome(13, .semibold))
                        .foregroundStyle(Color(palette.primaryText))
                    if !state.subtitle.isEmpty {
                        Text(state.subtitle)
                            .font(Theme.chrome(12))
                            .foregroundStyle(Color(palette.secondaryText))
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            progress(track)
            controls
        }
    }

    private func artworkButton(size: CGFloat, radius: CGFloat) -> some View {
        let expanded = player.artworkExpanded
        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                player.artworkExpanded.toggle()
            }
        } label: {
            Group {
                if let image = player.artwork {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(palette.border), Color(palette.background)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.3, weight: .medium))
                            .foregroundStyle(Color(palette.secondaryText))
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .contentShape(Rectangle())
        }
        .cardButton()
        .help(expanded ? "Reducir portada" : "Ampliar portada")
        .accessibilityLabel(expanded ? "Reducir portada" : "Ampliar portada")
    }

    // MARK: Progreso

    private func progress(_ track: TrackInfo) -> some View {
        // Se redibuja cada 0,5 s solo si suena y la ventana está a la vista.
        let ticking = state.isPlaying && player.isOnScreen && !state.isSeeking
        return TimelineView(.periodic(from: .now, by: ticking ? 0.5 : 3600)) { context in
            let position = state.position(at: context.date)
            let fraction = PlaybackTime.fraction(position: position, duration: track.duration)
            HStack(spacing: 8) {
                Text(PlaybackTime.format(position))
                SeekBar(fraction: fraction, palette: palette,
                        onChange: player.updateSeek(fraction:), onEnd: player.endSeek(fraction:),
                        onCancel: player.cancelSeek)
                Text(PlaybackTime.format(track.duration))
            }
            .font(Theme.mono(10.5))
            .monospacedDigit()
            .foregroundStyle(Color(palette.secondaryText))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Progreso")
            .accessibilityValue("\(PlaybackTime.format(position)) de \(PlaybackTime.format(track.duration))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(by: 10)
                case .decrement: player.skip(by: -10)
                @unknown default: break
                }
            }
        }
    }

    // MARK: Botones

    private var controls: some View {
        HStack(spacing: 14) {
            iconButton("backward.end.fill", label: "Anterior", action: player.previous)
            Button(action: player.playPause) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(palette.background))
                    .frame(width: 30, height: 30)
                    .background(Color(palette.primaryText), in: Circle())
                    .contentShape(Circle())
            }
            .cardButton()
            .help(state.isPlaying ? "Pausar" : "Reproducir")
            .accessibilityLabel(state.isPlaying ? "Pausar" : "Reproducir")
            iconButton("forward.end.fill", label: "Siguiente", action: player.next)
        }
        .frame(maxWidth: .infinity)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(palette.primaryText))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .cardButton()
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Barra de progreso arrastrable: durante el arrastre solo se mueve la barra; al soltar se
/// envía la posición a la app de música una vez.
private struct SeekBar: View {
    let fraction: Double
    let palette: CardPalette
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void
    let onCancel: () -> Void

    /// Vuelve a `false` al terminar el gesto, también si se cancela sin `onEnded`.
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let x = width * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(Color(palette.track)).frame(height: 4)
                Capsule().fill(Color(palette.accent)).frame(width: x, height: 4)
                Circle()
                    .fill(Color(palette.primaryText))
                    .frame(width: 10, height: 10)
                    .offset(x: x - 5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { onChange($0.location.x / width) }
                    .onEnded { onEnd($0.location.x / width) }
            )
        }
        .frame(height: 14)
        // Tras `onEnded` no queda arrastre y esto no hace nada; si el gesto se canceló, lo cierra.
        .onChange(of: dragging) { _, isDragging in
            if !isDragging { onCancel() }
        }
    }
}

/// Ecualizador de cuatro barras. Quieto si no suena, si la ventana no se ve o con
/// "Reducir movimiento".
private struct Equalizer: View {
    let color: Color
    let playing: Bool
    let animated: Bool

    private static let phases: [Double] = [0, 0.2, 0.45, 0.1]

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    bars(time: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                bars(time: nil)
            }
        }
        .frame(height: 14, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func bars(time: Double?) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(color)
                    .frame(width: 3, height: height(i, time: time))
            }
        }
    }

    private func height(_ i: Int, time: Double?) -> CGFloat {
        guard let time else { return playing ? 8 : 4 }
        // Ciclo de 1,8 s (ida y vuelta de 0,9 s, como en el boceto), desfasado por barra.
        let wave = 0.5 + 0.5 * sin((time / 1.8 + Self.phases[i]) * 2 * .pi)
        return 4 + 10 * wave
    }
}

private extension View {
    /// Botón de la tarjeta: sin estilo propio y sin aceptar el foco del teclado.
    func cardButton() -> some View {
        buttonStyle(.plain).focusable(false)
    }
}
