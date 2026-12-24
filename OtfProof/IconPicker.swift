import SwiftUI
import UIKit
import os

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = UIApplication.shared.alternateIconName
    @State private var problem: String?
    private let primary = IconChoice.primaryName(info: Bundle.main.infoDictionary ?? [:])

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 20) {
                    ForEach(IconChoice.all) { choice in
                        Button { pick(choice) } label: {
                            VStack {
                                Image(choice.preview).resizable().frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                                        .stroke(Color.accentColor, lineWidth: current == choice.alternateName(primary: primary) ? 4 : 0))
                                Text(choice.label).font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }
                        .accessibilityLabel(choice.label)
                    }
                }
                .padding()
                Text("Current: \(IconChoice.label(alternate: current, primary: primary))").font(.footnote).foregroundStyle(.secondary)
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("App icon")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func pick(_ choice: IconChoice) {
        let name = choice.alternateName(primary: primary)
        guard name != UIApplication.shared.alternateIconName else { return }
        IconLog.call(name)
        UIApplication.shared.setAlternateIconName(name) { error in
            IconLog.completed(error)
            Task { @MainActor in
                problem = error.map { "The icon did not change: \($0.localizedDescription)" }
                current = UIApplication.shared.alternateIconName
            }
        }
    }
}

/// What the icon change did, for reading in the system log.
enum IconLog {
    private static let log = Logger(subsystem: "app.otf.proof", category: "icons")

    @MainActor static func call(_ name: String?) {
        let app = UIApplication.shared
        let scenes = app.connectedScenes.map { String($0.activationState.rawValue) }.joined(separator: ",")
        log.info("call \(name ?? "main", privacy: .public): main thread \(Thread.isMainThread), app state \(app.applicationState.rawValue), scene states \(scenes, privacy: .public), supported \(app.supportsAlternateIcons)")
        // Says whether the main thread is still running afterwards.
        Task { @MainActor in
            for second in 1...20 {
                try? await Task.sleep(for: .seconds(1))
                log.info("main thread alive \(second) s after the call, icon now \(app.alternateIconName ?? "main", privacy: .public)")
            }
        }
    }

    static func completed(_ error: Error?) {
        log.info("completion ran, main thread \(Thread.isMainThread), error \(error.map { String(describing: $0) } ?? "none", privacy: .public)")
    }
}
