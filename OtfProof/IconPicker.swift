import SwiftUI
import UIKit
import os

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    /// Never read from the system while a change is in flight: `alternateIconName` waits for
    /// the change to finish, which waits for the person to answer the system's alert, and it
    /// does that waiting on the main thread.
    @State private var current: String?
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
            .onAppear { current = UIApplication.shared.alternateIconName }
        }
    }

    private func pick(_ choice: IconChoice) {
        let name = choice.alternateName(primary: primary)
        guard name != current else { return }
        IconLog.call(name)
        UIApplication.shared.setAlternateIconName(name) { error in
            IconLog.completed(error)
            Task { @MainActor in
                problem = error.map { "The icon did not change: \($0.localizedDescription)" }
                if error == nil { current = name }
            }
        }
    }
}

/// What the icon change did, for reading in the system log or the console.
enum IconLog {
    private static let log = Logger(subsystem: "app.otf.proof", category: "icons")

    static func note(_ line: String) {
        log.notice("\(line, privacy: .public)")
        #if targetEnvironment(simulator)
        FileHandle.standardError.write(Data("ICON \(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(line)\n".utf8))
        #endif
    }

    @MainActor static func call(_ name: String?) {
        let app = UIApplication.shared
        let scenes = app.connectedScenes.map { String($0.activationState.rawValue) }.joined(separator: ",")
        note("call \(name ?? "main"): main thread \(Thread.isMainThread), app state \(app.applicationState.rawValue), scene states \(scenes), supported \(app.supportsAlternateIcons)")
        // Says whether the main thread is still running afterwards.
        Task { @MainActor in
            for second in 1...20 {
                try? await Task.sleep(for: .seconds(1))
                note("main thread alive \(second) s after the call, app state \(app.applicationState.rawValue)")
            }
        }
    }

    static func completed(_ error: Error?) {
        note("completion ran, main thread \(Thread.isMainThread), error \(error.map { String(describing: $0) } ?? "none")")
    }
}
