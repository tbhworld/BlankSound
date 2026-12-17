import AppKit
import SwiftUI

@MainActor final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()
    static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.2"
    static let preference = "BlankSound.autoUpdate"
    @Published private(set) var busy = false
    private var periodic: Task<Void,Never>?
    private var automatic:Bool { UserDefaults.standard.object(forKey:Self.preference) as? Bool ?? true }

    func schedule() {
        periodic?.cancel()
        periodic = Task { [weak self] in
            try? await Task.sleep(for:.seconds(12))
            while !Task.isCancelled {
                if let self, self.automatic { self.check(manual:false) }
                try? await Task.sleep(for:.seconds(12 * 60 * 60))
            }
        }
    }

    nonisolated static func run(_ arguments:[String]) async -> String {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BlankUpdate")
        return await Task.detached(priority:.utility) {
            let process = Process(), pipe = Pipe()
            process.executableURL = helper
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return "error" }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return "error" }
            return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        }.value
    }

    private func message(_ title:String,_ detail:String, action:String? = nil, fallback:Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        if let action {
            alert.addButton(withTitle:action)
            alert.addButton(withTitle:bsText("Позже","Later"))
        } else {
            alert.addButton(withTitle:"OK")
            if fallback { alert.addButton(withTitle:"GitHub Releases") }
        }
        let answer=alert.runModal()
        if fallback && answer == .alertSecondButtonReturn {
            NSWorkspace.shared.open(URL(string:"https://github.com/tbhworld/BlankSound/releases/latest")!)
        }
        return answer == .alertFirstButtonReturn
    }

    func check(manual:Bool) {
        guard !busy else {return}
        busy=true
        Task {
            defer {busy=false}
            let result=await Self.run(["check"])
            guard manual || automatic else {return}
            if result=="current" {
                if manual { _=message("BlankSound "+Self.version,bsText("Установлена последняя версия.","You have the latest version.")) }
            } else if result.hasPrefix("ready ") {
                let v=String(result.dropFirst(6))
                guard message(bsText("Готово обновление до ","Update ready · ")+v,
                    bsText("Подпись проверена. BlankSound перезапустится. Обработку звука потребуется включить заново.","Signature verified. BlankSound will restart. Turn Studio back on after the update."),
                    action:bsText("Обновить и перезапустить","Update and restart")) else {return}
                let state=await Self.run(["install",v,String(ProcessInfo.processInfo.processIdentifier)])
                if state=="installing" { NSApp.terminate(nil) }
                else { _=message("BlankSound",bsText("Не удалось подготовить установку. Проверьте права на папку приложения или установите обновление вручную.","Could not prepare the update. Check that the app folder is writable or install manually."),fallback:true) }
            } else if manual {
                _=message("BlankSound",bsText("Не удалось получить или проверить обновление. Попробуйте позже.","Could not retrieve or verify the update. Try again later."),fallback:true)
            }
        }
    }
}

struct UpdateRow:View {
    @ObservedObject private var updates = AppUpdates.shared
    @AppStorage(AppUpdates.preference) private var automatic = true
    var body: some View {
        HStack(spacing:12) {
            Text("BlankSound "+AppUpdates.version).font(.system(size:13.5,weight:.semibold))
            Spacer()
            Toggle(bsText("Автообновления","Auto-update"),isOn:$automatic)
                .font(.system(size:13)).toggleStyle(.switch).controlSize(.small)
                .help(bsText("Скачивать обновления с GitHub. Для перезапуска потребуется подтверждение.","Download updates from GitHub. Restart only after confirmation."))
            Button(updates.busy ? bsText("Проверяем…","Checking…") : bsText("Проверить","Check now")){
                updates.check(manual:true)
            }.buttonStyle(KeyStyle(small:true)).disabled(updates.busy)
        }
    }
}
