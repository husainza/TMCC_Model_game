import SwiftUI
import TMCCSim
import TMCCMetal
#if os(iOS)
import UIKit
#endif

struct ContentView: View {
    @StateObject private var session = BattleSession()

    private let redOrb = Color(red: 0.98, green: 0.18, blue: 0.32)
    private let greenOrb = Color(red: 0.2, green: 0.95, blue: 0.55)
    private let orangeOrb = Color(red: 1.0, green: 0.65, blue: 0.15)
    private let cyanOrb = Color(red: 0.3, green: 0.85, blue: 1.0)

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
                        .onTapGesture {
                            guard !session.showBoarding, !session.showSettings else { return }
                            session.deploy()
                        }
                    compactControls
                }
                .padding(.horizontal, 14)
                .padding(.top, max(8, inset.top + 2))
                .padding(.bottom, max(8, inset.bottom + 2))

                if session.showBoarding {
                    boardingOverlay
                }
                if session.showSettings {
                    settingsOverlay
                }
                if session.state.phase == .won || session.state.phase == .lost {
                    endOverlay
                }
                if session.state.isPaused,
                   !session.showBoarding,
                   !session.showSettings,
                   session.state.phase != .won,
                   session.state.phase != .lost {
                    pauseOverlay
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            session.start()
            // Apply persisted mute flags to audio engine
            session.audio.setMusicMuted(session.musicMuted)
            session.audio.setSfxMuted(session.sfxMuted)
        }
        .onDisappear { session.stop() }
#if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceMotionStatusDidChangeNotification)) { _ in
            session.syncAccessibility()
        }
#endif
        .animation(.easeOut(duration: 0.18), value: session.state.pulseActive)
        .animation(.easeOut(duration: 0.2), value: session.state.phase)
        .animation(.easeOut(duration: 0.2), value: session.showBoarding)
        .animation(.easeOut(duration: 0.2), value: session.boardingPage)
        .animation(.easeOut(duration: 0.2), value: session.showSettings)
    }

    // MARK: - Chrome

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
                              ? (i == 3 ? orangeOrb : cyanOrb)
                              : Color.white.opacity(0.2))
                        .frame(width: 5, height: 5)
                }
            }

            Spacer(minLength: 0)

            Text(timeString(session.state.timeRemaining))
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(session.state.timeRemaining < 20 ? orangeOrb : .white.opacity(0.85))

            ProgressView(value: min(1, session.state.mRNA / max(1, session.state.maxMRNA)))
                .tint(greenOrb)
                .frame(width: 56)

            if session.state.pulseActive {
                Circle()
                    .fill(greenOrb)
                    .frame(width: 10, height: 10)
                    .shadow(color: .green.opacity(0.8), radius: 6)
            }

            Button(action: session.openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(Color.black.opacity(0.4), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var compactControls: some View {
        HStack(spacing: 12) {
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
            .tint(session.state.doseType == .targetedLNP ? orangeOrb : greenOrb)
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
        .opacity(session.showBoarding || session.showSettings ? 0.35 : 1)
        .allowsHitTesting(!session.showBoarding && !session.showSettings)
    }

    private var deployColors: [Color] {
        guard session.canDeploy else {
            return [Color.gray.opacity(0.45), Color.gray.opacity(0.35)]
        }
        if session.state.pulseActive {
            return [greenOrb, Color.yellow]
        }
        if session.state.doseType == .targetedLNP {
            return [orangeOrb, Color.yellow]
        }
        return [greenOrb, cyanOrb]
    }

    private func doseOrbColor(_ type: DoseType) -> Color {
        switch type {
        case .standardLNP: return greenOrb
        case .targetedLNP: return orangeOrb
        }
    }

    // MARK: - Boarding (one lesson per page)

    private var boardingOverlay: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(spacing: 18) {
                Text("CAR-T")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)

                boardingPageContent
                    .frame(minHeight: 120)

                HStack(spacing: 6) {
                    ForEach(0..<BattleSession.boardingPageCount, id: \.self) { i in
                        Capsule()
                            .fill(i == session.boardingPage ? cyanOrb : Color.white.opacity(0.25))
                            .frame(width: i == session.boardingPage ? 18 : 8, height: 6)
                    }
                }

                HStack(spacing: 12) {
                    if session.boardingPage > 0 {
                        Button("Back") {
                            session.boardingPage = max(0, session.boardingPage - 1)
                        }
                        .buttonStyle(.bordered)
                    }
                    Button(session.boardingPage + 1 >= BattleSession.boardingPageCount ? "Play" : "Next") {
                        session.advanceBoarding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                }

                Button("Skip") {
                    session.skipBoarding()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
            }
            .padding(28)
            .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(24)
        }
    }

    @ViewBuilder
    private var boardingPageContent: some View {
        switch session.boardingPage {
        case 0:
            VStack(spacing: 12) {
                Text("Goal")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Clear every red orb before time runs out.")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                legendDot(redOrb, "B-cell — clear these")
            }
        case 1:
            VStack(spacing: 12) {
                Text("Deploy")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Tap the field or the bolt to launch green LNPs.")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                HStack(spacing: 18) {
                    legendDot(greenOrb, "LNP")
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.white.opacity(0.5))
                    legendDot(cyanOrb, "CAR-T hunts red")
                }
            }
        case 2:
            VStack(spacing: 12) {
                Text("Pulse")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
                Text("When the bolt glows green — hit it for a bonus deploy.")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(greenOrb)
                    .shadow(color: .green.opacity(0.7), radius: 12)
            }
        default:
            VStack(spacing: 14) {
                Text("Orbs")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 16) {
                    legendDot(redOrb, "B")
                    legendDot(greenOrb, "LNP")
                    legendDot(orangeOrb, "T-LNP")
                    legendDot(cyanOrb, "CAR-T")
                }
                Text("8 worlds · 4 stages each. Stage 4 is a boss.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        VStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 22, height: 22)
                .shadow(color: color.opacity(0.65), radius: 8)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Settings

    private var settingsOverlay: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { session.closeSettings() }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Settings")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: session.closeSettings) {
                        Image(systemName: "xmark")
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Toggle(isOn: $session.musicMuted) {
                    Label("Mute music", systemImage: "speaker.slash.fill")
                        .foregroundStyle(.white)
                }
                .tint(cyanOrb)

                Toggle(isOn: $session.sfxMuted) {
                    Label("Mute sound effects", systemImage: "waveform")
                        .foregroundStyle(.white)
                }
                .tint(cyanOrb)

                Button {
                    session.reshowBoarding()
                } label: {
                    Label("How to play", systemImage: "questionmark.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .foregroundStyle(.white)

                Button(role: .destructive) {
                    session.resetProgress()
                } label: {
                    Label("Reset campaign progress", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
            .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(28)
        }
    }

    // MARK: - End / Pause

    private var endOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(endTitle)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(endGoalLine)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                Text(session.state.stageLabel)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.55))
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
        if session.state.phase != .won { return "Out of time" }
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "Campaign clear" }
        if session.state.isWorldBoss { return "World clear" }
        return "Stage clear"
    }

    private var endGoalLine: String {
        if session.state.phase == .won {
            return "You cleared every red orb. Goal met."
        }
        if session.state.banner?.contains("Burden") == true {
            return "Red orbs flooded back. Clear them all to win."
        }
        return "Red orbs remain. Clear every one before the clock hits zero."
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
