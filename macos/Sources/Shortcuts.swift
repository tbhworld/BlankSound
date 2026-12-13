import AppIntents
import AppKit

enum ModeChoice:String,AppEnum {
    case anc, ambient, off
    static var typeDisplayRepresentation:TypeDisplayRepresentation = "Режим наушников"
    static var caseDisplayRepresentations:[ModeChoice:DisplayRepresentation] = [
        .anc:"Шумоподавление",.ambient:"Прозрачность",.off:"Выкл."
    ]
}
struct ChangeModeIntent: AppIntent {
    static var title:LocalizedStringResource = "Переключить режим Sony"
    static var description = IntentDescription("Изменить шумоподавление или прозрачность в BlankSound.")
    static var openAppWhenRun = true
    @Parameter(title:"Режим") var mode:ModeChoice
    static var parameterSummary:some ParameterSummary {
        Summary("Выбрать \(\.$mode) в BlankSound")
    }
    @MainActor func perform() async throws -> some IntentResult {
        guard let app = NSApp.delegate as? BlankSound else { throw IntentFailure.unavailable }
        let wanted:Listening = mode == .anc ? .cancel : (mode == .ambient ? .ambient:.off)
        let m = app.model
        for _ in 0..<90 {
            if m.status == .connected { break }
            if [.demo,.denied,.basic,.radioOff,.unpaired].contains(m.status) { throw IntentFailure.unavailable }
            try await Task.sleep(for:.milliseconds(200))
        }
        guard m.status == .connected, m.supports(wanted) else { throw IntentFailure.unavailable }
        if m.busy || m.state.noise?.mode != wanted {
            m.mode(wanted)
            for _ in 0..<60 {
                if !m.busy { break }
                try await Task.sleep(for:.milliseconds(150))
            }
            guard !m.busy, m.error.isEmpty, m.state.noise?.mode == wanted else { throw IntentFailure.unconfirmed }
        }
        return .result()
    }
    enum IntentFailure:LocalizedError {
        case unavailable, unconfirmed
        var errorDescription:String? {
            self == .unavailable ? "Подключите наушники Sony с поддержкой этого режима." : "Наушники не подтвердили изменение."
        }
    }
}
struct SonyShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:ChangeModeIntent(),phrases:["Переключить режим в \(.applicationName)"],shortTitle:"Режим наушников",systemImageName:"headphones")
    }
}
