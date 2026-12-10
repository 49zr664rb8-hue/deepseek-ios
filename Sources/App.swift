import SwiftUI

@main
struct DeepSeekApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(DS.blue)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var showSettings = false
    @State private var showSessions = false

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(spacing: 0) {
                header
                ChatView()
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showSessions) {
            SessionListView().environmentObject(store)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                showSessions = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.ink2)
                    .frame(width: 38, height: 38)
                    .glass(radius: 19)
            }

            Spacer(minLength: 0)

            HStack(spacing: 7) {
                Image("whale")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 20)
                Text("DeepSeek")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(DS.blue)
                    .tracking(-0.3)
            }

            Spacer(minLength: 0)

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.ink2)
                    .frame(width: 38, height: 38)
                    .glass(radius: 19)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}
