import SwiftUI
import UIKit
import os

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current: String?
    @State private var problem: String?
    private let primary = IconChoice.primaryName(info: Bundle.main.infoDictionary ?? [:])

    /// `alternateIconName` must never be read while a change is pending: it waits on the main
    /// thread for the change, which waits for the person to answer the system's alert. Read it
    /// only through `reload()`, never in a property initialiser, which runs on every redraw.
    @MainActor private(set) static var changing = false
    /// Changed from outside to make SwiftUI rebuild the view; a test does.
    var redraw: Int
    #if targetEnvironment(simulator)
    /// How often the body was rebuilt, so a test can prove that it was while the alert was up.
    @MainActor static var builds = 0
    #endif

    init(redraw: Int = 0) {
        self.redraw = redraw
    }

    var body: some View {
        #if targetEnvironment(simulator)
        let _ = Self.builds += 1
        #endif
        return NavigationStack {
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
            .onAppear { reload() }
        }
    }

    private func reload() {
        guard !Self.changing else { return }
        current = UIApplication.shared.alternateIconName
    }

    private func pick(_ choice: IconChoice) {
        let name = choice.alternateName(primary: primary)
        guard !Self.changing, name != current else { return }
        Self.changing = true
        UIApplication.shared.setAlternateIconName(name) { error in
            if let error {
                Logger(subsystem: "app.otf.proof", category: "icons").error("icon change failed: \(String(describing: error), privacy: .public)")
            }
            Task { @MainActor in
                Self.changing = false
                problem = error.map { "The icon did not change: \($0.localizedDescription)" }
                if error == nil { current = name }
            }
        }
    }
}
