import SwiftUI
import TMCCSim
import TMCCMetal
#if os(iOS)
import UIKit
#endif

struct ContentView: View {
    @StateObject private var session = BattleSession()

    var body: some View {
        GeometryReader { geo in
            let inset = geo.safeAreaInsets
            ZStack {
                MetalBattleHost(snapshot: session.snapshot)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    compactChrome
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onTapGesture { session.deploy() }
                    compactControls
                }
                .padding(.horizontal, 14)
                .padding(.top, max(8, inset.top + 2))
                .padding(.bottom, max(8, inset.bottom + 2))

                if session.showTutorial {
                    tutorialOverlay
                }
                if session.state.phase == .won || session.state.phase == .lost {
                    endOverlay
                }
                if session.state.isPaused, session.state.phase != .won, session.state.phase != .lost {
                    pauseOverlay
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear { session.start() }
        .onDisappear { session.stop() }
#if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceMotionStatusDidChangeNotification)) { _ in
            session.syncAccessibility()
        }
#endif
        .animation(.easeOut(duration: 0.18), value: session.state.pulseActive)
        .animation(.easeOut(duration: 0.2), value: session.state.phase)
    }

    /// Tiny stage + resource strip — playfield stays dominant.
    private var compactChrome: some View {
        HStack(spacing: 10) {
            Text(session.state.stageLabel)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.45), in: Capsule())

            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i <= session.state.levelInWorld
                              ? (i == 3 ? Color.orange : Color.cyan)
                              : Color.white.opacity(0.2))
                        .frame(width: 5, height: 5)
                }
            }

            Spacer(minLength: 0)

            Text(timeString(session.state.timeRemaining))
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(session.state.timeRemaining < 20 ? Color.orange : .white.opacity(0.85))

            // mRNA as a thin unlabeled bar
            ProgressView(value: min(1, session.state.mRNA / max(1, session.state.maxMRNA)))
                .tint(Color(red: 0.25, green: 0.95, blue: 0.6))
                .frame(width: 64)

            if session.state.pulseActive {
                Circle()
                    .fill(Color(red: 0.35, green: 1, blue: 0.55))
                    .frame(width: 10, height: 10)
                    .shadow(color: .green.opacity(0.8), radius: 6)
            }
            if session.state.surgeActive {
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
                    .shadow(color: .red.opacity(0.7), radius: 6)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var compactControls: some View {
        HStack(spacing: 12) {
            Button(action: session.toggleMusic) {
                Image(systemName: session.musicMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(.white.opacity(0.9))
                    .background(Color.black.opacity(0.4), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.musicMuted ? "Unmute" : "Mute")

            // Dose type as colored orbs
            HStack(spacing: 8) {
                ForEach(session.state.availableDoses, id: \.self) { type in
                    Button {
                        session.setDoseType(type)
                    } label: {
                        Circle()
                            .fill(doseOrbColor(type))
                            .frame(width: session.state.doseType == type ? 28 : 22,
                                   height: session.state.doseType == type ? 28 : 22)
                            .shadow(color: doseOrbColor(type).opacity(session.state.doseType == type ? 0.7 : 0.25),
                                    radius: session.state.doseType == type ? 8 : 3)
                            .overlay {
                                if session.state.doseType == type {
                                    Circle().stroke(Color.white.opacity(0.85), lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(type.title)
                }
            }

            Slider(
                value: Binding(
                    get: { session.state.currentDose },
                    set: { session.setDose($0) }
                ),
                in: 10...min(700, max(10, session.state.maxMRNA))
            )
            .tint(session.state.doseType == .targetedLNP ? Color.orange : Color(red: 0.25, green: 0.95, blue: 0.6))
            .frame(maxWidth: 120)

            Button(action: session.deploy) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: deployColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 64, height: 64)
                        .shadow(color: deployColors[0].opacity(session.canDeploy ? 0.55 : 0.15), radius: 12)
                    Image(systemName: session.state.pulseActive ? "bolt.circle.fill" : "bolt.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.black.opacity(session.canDeploy ? 0.85 : 0.35))
                }
            }
            .buttonStyle(.plain)
            .disabled(!session.canDeploy)
            .accessibilityLabel(session.state.pulseActive ? "Hit deploy pulse" : "Deploy")
            .scaleEffect(session.state.pulseActive ? 1.08 : 1.0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.35), in: Capsule())
    }

    private var deployColors: [Color] {
        guard session.canDeploy else {
            return [Color.gray.opacity(0.45), Color.gray.opacity(0.35)]
        }
        if session.state.pulseActive {
            return [Color(red: 0.35, green: 1, blue: 0.55), Color.yellow]
        }
        if session.state.doseType == .targetedLNP {
            return [Color.orange, Color.yellow]
        }
        return [Color(red: 0.2, green: 0.95, blue: 0.65), Color.cyan]
    }

    private func doseOrbColor(_ type: DoseType) -> Color {
        switch type {
        case .standardLNP: return Color(red: 0.2, green: 0.95, blue: 0.55)
        case .targetedLNP: return Color(red: 1.0, green: 0.65, blue: 0.15)
        }
    }

    private var tutorialOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("CAR-T")
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 14) {
                    legendDot(Color(red: 0.95, green: 0.2, blue: 0.35), "B")
                    legendDot(Color(red: 0.2, green: 0.95, blue: 0.55), "LNP")
                    legendDot(Color(red: 1.0, green: 0.65, blue: 0.15), "T-LNP")
                    legendDot(Color(red: 0.3, green: 0.85, blue: 1.0), "CAR-T")
                }
                Text(session.state.levelIndex > 0
                     ? "Continue \(session.state.stageLabel)"
                     : "Tap field to deploy · hit the green pulse")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
                Button(session.state.levelIndex > 0 ? "Continue" : "Play") {
                    session.showTutorial = false
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
            }
            .padding(28)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(24)
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        VStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .shadow(color: color.opacity(0.6), radius: 6)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var endOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(endTitle)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(session.state.stageLabel)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 12) {
                    Button("Retry", action: session.restartLevel)
                        .buttonStyle(.bordered)
                    if session.state.phase == .won {
                        Button(nextButtonTitle, action: session.continueCampaign)
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                    }
                }
            }
            .padding(28)
            .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(24)
        }
    }

    private var pauseOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { session.togglePause() }
            Image(systemName: "pause.fill")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .padding(28)
                .background(.black.opacity(0.55), in: Circle())
                .allowsHitTesting(false)
        }
    }

    private var endTitle: String {
        if session.state.phase != .won { return "Failed" }
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "Cleared" }
        if session.state.isWorldBoss { return "World Clear" }
        return "Clear"
    }

    private var nextButtonTitle: String {
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "Again" }
        if session.state.isWorldBoss { return "Next World" }
        return "Next"
    }

    private func timeString(_ t: Double) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

#Preview {
    ContentView()
}
