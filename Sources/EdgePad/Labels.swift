import Foundation
import EdgePadCore

/// User-facing names and SF Symbols.
extension Zone {
    var title: String {
        switch self {
        case .left: "Borde izquierdo"
        case .right: "Borde derecho"
        case .top: "Borde superior"
        case .bottom: "Borde inferior"
        case .topLeft: "Esquina superior izquierda"
        case .topRight: "Esquina superior derecha"
        case .bottomLeft: "Esquina inferior izquierda"
        case .bottomRight: "Esquina inferior derecha"
        }
    }
}

extension EdgePadCore.Gesture {
    var title: String {
        switch self {
        case .slide: "Deslizar"
        case .tap: "Un toque"
        case .doubleTap: "Doble toque"
        case .longPress: "Mantener"
        }
    }

    var symbol: String {
        switch self {
        case .slide: "hand.draw.fill"
        case .tap: "hand.tap.fill"
        case .doubleTap: "2.circle.fill"
        case .longPress: "timer"
        }
    }
}

extension SlideAction {
    var title: String {
        switch self {
        case .none: "Nada"
        case .volume: "Volumen"
        case .displayBrightness: "Brillo de pantalla"
        case .keyboardBrightness: "Brillo de teclado"
        case .micVolume: "Nivel del micrófono"
        case .seek: "Adelantar video"
        case .skipTrack: "Cambiar de pista"
        case .switchApp: "Cambiar de app"
        case .zoom: "Zoom"
        case .switchTab: "Cambiar de pestaña"
        case .switchSpace: "Cambiar de escritorio"
        case .undoRedo: "Deshacer o rehacer"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.slash"
        case .volume: "speaker.wave.2.fill"
        case .displayBrightness: "sun.max.fill"
        case .keyboardBrightness: "light.max"
        case .micVolume: "mic.fill"
        case .seek: "forward.fill"
        case .skipTrack: "forward.end.fill"
        case .switchApp: "dock.rectangle"
        case .zoom: "plus.magnifyingglass"
        case .switchTab: "square.on.square"
        case .switchSpace: "rectangle.split.3x1"
        case .undoRedo: "arrow.uturn.backward"
        }
    }

    func stepTitle(_ direction: Int) -> String {
        let forward = direction > 0
        return switch self {
        case .seek: forward ? "Adelantar" : "Retroceder"
        case .skipTrack: forward ? "Pista siguiente" : "Pista anterior"
        case .zoom: forward ? "Acercar" : "Alejar"
        case .switchTab: forward ? "Pestaña siguiente" : "Pestaña anterior"
        case .switchSpace: forward ? "Escritorio siguiente" : "Escritorio anterior"
        case .undoRedo: forward ? "Rehacer" : "Deshacer"
        default: title
        }
    }

    func stepSymbol(_ direction: Int) -> String {
        let forward = direction > 0
        return switch self {
        case .seek: forward ? "forward.fill" : "backward.fill"
        case .skipTrack: forward ? "forward.end.fill" : "backward.end.fill"
        case .zoom: forward ? "plus.magnifyingglass" : "minus.magnifyingglass"
        case .undoRedo: forward ? "arrow.uturn.forward" : "arrow.uturn.backward"
        default: symbol
        }
    }
}

extension LevelKind {
    var action: SlideAction { SlideAction.allCases.first { $0.level == self } ?? .none }
}

extension TapAction {
    var title: String {
        switch self {
        case .none: "Nada"
        case .playPause: "Reproducir o pausar"
        case .nextTrack: "Pista siguiente"
        case .previousTrack: "Pista anterior"
        case .mute: "Silenciar sonido"
        case .micMute: "Silenciar micrófono"
        case .missionControl: "Mission Control"
        case .showDesktop: "Mostrar escritorio"
        case .appWindows: "Ventanas de la app"
        case .screenshotArea: "Capturar un área"
        case .screenshotTools: "Opciones de captura"
        case .lockScreen: "Bloquear pantalla"
        case .displaySleep: "Apagar pantalla"
        case .keepAwake(let minutes): "Mac activa: " + KeepAwake.label(minutes)
        case .openApp(let path): "Abrir " + ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        case .runShortcut(let name): "Atajo: " + name
        case .openURL(let url): "Abrir " + url
        case .keystroke(let combo): "Teclas " + combo.label
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.slash"
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.end.fill"
        case .previousTrack: "backward.end.fill"
        case .mute: "speaker.slash.fill"
        case .micMute: "mic.slash.fill"
        case .missionControl: "rectangle.3.group"
        case .showDesktop: "menubar.dock.rectangle"
        case .appWindows: "macwindow.on.rectangle"
        case .screenshotArea: "rectangle.dashed"
        case .screenshotTools: "camera.viewfinder"
        case .lockScreen: "lock.fill"
        case .displaySleep: "moon.fill"
        case .keepAwake: "cup.and.saucer.fill"
        case .openApp: "app.fill"
        case .runShortcut: "square.stack.3d.up.fill"
        case .openURL: "globe"
        case .keystroke: "command"
        }
    }
}

extension PalmRejection {
    var title: String {
        switch self {
        case .low: "Poco"
        case .normal: "Normal"
        case .high: "Mucho"
        }
    }
}

extension LevelKind {
    /// Drawn with a variable value, so its waves or rays also show the level.
    func symbol(at value: Double) -> String {
        switch self {
        case .volume: value == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill"
        case .displayBrightness: "sun.max.fill"
        case .keyboardBrightness: "light.max"
        case .micVolume: value == 0 ? "mic.slash.fill" : "mic.fill"
        }
    }

    /// Like macOS, audio levels are titled with the device they change.
    var deviceName: String? {
        switch self {
        case .volume: Audio.output.name
        case .micVolume: Audio.input.name
        case .displayBrightness, .keyboardBrightness: nil
        }
    }
}
