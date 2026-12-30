import SwiftUI

/// What stands in front of the page until it has drawn something: the launch screen, held.
@MainActor
final class PageLoad: ObservableObject {
    static let shared = PageLoad()
    enum Phase { case loading, shown, failed }
    @Published var phase = Phase.loading
}

struct StartScreen: View {
    let failed: Bool
    let retry: () -> Void

    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Image("LaunchMark")
            if failed {
                VStack(spacing: 12) {
                    Spacer()
                    Text("Can\u{2019}t open OTF").font(.title3.bold())
                    Text("Check your internet connection.").foregroundStyle(.secondary)
                    Button(action: retry) { Text("Try again").bold().frame(maxWidth: .infinity).padding(.vertical, 6) }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 80)
            }
        }
        .ignoresSafeArea()
    }
}
