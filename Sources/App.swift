import SwiftUI

@main
struct DeepSleepApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(DS.blue)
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
        HStack(spacing: 12) {
            Button {
                showSessions = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .glass(radius: 20)
            }

            Spacer(minLength: 0)

            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Image("whale")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 18)
                        .opacity(0.95)
                    Text("deepsleep")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.ink)
                }
                Text(store.selectedSpec.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.inkFaint)
            }

            Spacer(minLength: 0)

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .glass(radius: 20)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }
}
