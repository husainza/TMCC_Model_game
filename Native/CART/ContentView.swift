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
                    objectiveChip
                        .padding(.top, 6)
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onTapGesture {
                            guard !session.showBoarding || session.boardingBeat.requiresDeploy
                                    || session.boardingBeat == .hunt
                                    || session.boardingBeat == .winDemo else { return }
                            guard !session.showSettings, !session.showCampaignMap else { return }
                            session.deploy()
                        }
                    if let juice = session.juiceFlash {
                        Text(juice)
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.45), in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                    }
                    compactControls
                }
                .padding(.horizontal, 14)
                .padding(.top, max(8, inset.top + 2))
                .padding(.bottom, max(8, inset.bottom + 2))

                if session.showBoarding { boardingOverlay }
                if session.showSettings { settingsOverlay }
                if session.showCampaignMap { campaignMapOverlay }
                if session.showTargetedUnlock { targetedUnlockOverlay }
                if session.state.phase == .won || session.state.phase == .lost, !session.showBoarding {
                    endOverlay
                }
                if session.state.isPaused,
                   !session.showBoarding,
                   !session.showSettings,
                   !session.showCampaignMap,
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
        .animation(.spring(response: 0.28), value: session.juiceFlash)
        .animation(.easeOut(duration: 0.2), value: session.showBoarding)
        .animation(.easeOut(duration: 0.2), value: session.boardingBeat)
        .animation(.easeOut(duration: 0.2), value: session.showSettings)
        .animation(.easeOut(duration: 0.2), value: session.showCampaignMap)
    }

    // MARK: - Combat HUD

    private var compactChrome: some View {
        HStack(spacing: 8) {
            Text(session.state.stageLabel)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.45), in: Capsule())

            if session.state.isWorldBoss {
                Text("BOSS")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(orangeOrb, in: Capsule())
            }

            Spacer(minLength: 0)

            Text(timeString(session.state.timeRemaining))
                .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(session.state.timeRemaining < 20 ? orangeOrb : .white)

            // Pulse ring telegraph
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.15), lineWidth: 3)
                    .frame(width: 22, height: 22)
                if session.state.pulseActive {
                    Circle()
                        .trim(from: 0, to: CGFloat(session.state.pulseTimeRemaining / max(0.1, session.state.pulseWindowDuration)))
                        .stroke(greenOrb, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 22, height: 22)
                        .shadow(color: .green.opacity(0.7), radius: 4)
                }
            }

            ProgressView(value: min(1, session.state.mRNA / max(1, session.state.maxMRNA)))
                .tint(greenOrb)
                .frame(width: 48)

            Button(action: session.togglePause) {
                Image(systemName: session.state.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.4), in: Circle())
            }
            .buttonStyle(.plain)

            Button(action: session.openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.4), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }

    private var objectiveChip: some View {
        HStack(spacing: 8) {
            Circle().fill(redOrb).frame(width: 8, height: 8)
            Text("Clear B-cells")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.85))
            Text("\(session.state.bCellCount)")
                .font(.caption.monospacedDigit().weight(.heavy))
                .foregroundStyle(redOrb)
            if session.state.tmccLevel > 0.55 {
                Text("TMCC")
                    .font(.caption2.weight(.black))
                    .foregroundStyle(orangeOrb)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.4), in: Capsule())
        .opacity(session.showBoarding && session.boardingBeat == .brand ? 0 : 1)
    }

    private var compactControls: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(session.state.availableDoses, id: \.self) { type in
                    Button { session.setDoseType(type) } label: {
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
            .frame(maxWidth: 110)

            Button(action: session.deploy) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: deployColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 64, height: 64)
                        .shadow(color: deployColors[0].opacity(session.canDeploy ? 0.55 : 0.15), radius: 12)
                    if session.state.pulseActive {
                        Circle()
                            .stroke(Color.white.opacity(0.9), lineWidth: 3)
                            .frame(width: 70, height: 70)
                    }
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
        .opacity(session.showSettings || session.showCampaignMap ? 0.3 : 1)
        .allowsHitTesting(!session.showSettings && !session.showCampaignMap)
    }

    private var deployColors: [Color] {
        guard session.canDeploy else {
            return [Color.gray.opacity(0.45), Color.gray.opacity(0.35)]
        }
        if session.state.pulseActive { return [greenOrb, Color.yellow] }
        if session.state.doseType == .targetedLNP { return [orangeOrb, Color.yellow] }
        return [greenOrb, cyanOrb]
    }

    private func doseOrbColor(_ type: DoseType) -> Color {
        switch type {
        case .standardLNP: return greenOrb
        case .targetedLNP: return orangeOrb
        }
    }

    // MARK: - Interactive boarding

    private var boardingOverlay: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Text(session.boardingBeat.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(session.boardingBeat.prompt)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)

                if session.boardingBeat == .brand || session.boardingBeat == .mapIntro {
                    HStack(spacing: 14) {
                        legendDot(redOrb, "B")
                        legendDot(greenOrb, "LNP")
                        legendDot(orangeOrb, "T-LNP")
                        legendDot(cyanOrb, "CAR-T")
                    }
                }

                if session.boardingBeat.requiresDeploy {
                    Text("Deploy to continue")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(greenOrb)
                }

                HStack(spacing: 6) {
                    ForEach(BoardingBeat.allCases, id: \.rawValue) { beat in
                        Capsule()
                            .fill(beat == session.boardingBeat ? cyanOrb : Color.white.opacity(0.22))
                            .frame(width: beat == session.boardingBeat ? 16 : 7, height: 6)
                    }
                }

                HStack(spacing: 12) {
                    if !session.boardingBeat.requiresDeploy {
                        Button(session.boardingBeat == .mapIntro ? "Open map" : "Continue") {
                            session.advanceBoarding()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                    } else {
                        // Escape hatch if pulse teaching stalls
                        Button("I deployed — next") {
                            session.advanceBoarding()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    }
                    Button("Skip") { session.skipBoarding() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, 100)
        }
        .background(
            // Dim top only so playfield stays visible for teach-by-doing
            LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0.15), .clear],
                           startPoint: .bottom, endPoint: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        VStack(spacing: 5) {
            Circle().fill(color).frame(width: 18, height: 18).shadow(color: color.opacity(0.6), radius: 6)
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.7))
        }
    }

    // MARK: - Settings

    private var settingsOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { session.closeSettings() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                    groupLabel("Audio")
                    Toggle(isOn: $session.musicMuted) {
                        Label("Mute music", systemImage: "speaker.slash.fill").foregroundStyle(.white)
                    }.tint(cyanOrb)
                    Toggle(isOn: $session.sfxMuted) {
                        Label("Mute sound effects", systemImage: "waveform").foregroundStyle(.white)
                    }.tint(cyanOrb)

                    groupLabel("Feedback")
                    Toggle(isOn: $session.hapticsEnabled) {
                        Label("Haptics", systemImage: "hand.tap.fill").foregroundStyle(.white)
                    }.tint(cyanOrb)
                    Toggle(isOn: $session.reduceMotionOverride) {
                        Label("Reduce motion", systemImage: "figure.walk.motion").foregroundStyle(.white)
                    }.tint(cyanOrb)

                    groupLabel("Graphics")
                    Picker("Quality", selection: $session.qualityTier) {
                        Text("Low").tag(0)
                        Text("Med").tag(1)
                        Text("High").tag(2)
                    }
                    .pickerStyle(.segmented)

                    groupLabel("Help")
                    settingsButton("How to play", icon: "questionmark.circle") { session.reshowBoarding() }
                    settingsButton("How to win", icon: "flag.checkered") { session.showHowToWin = true }
                    settingsButton("Controls", icon: "gamecontroller") { session.showControlsSheet.toggle() }
                    settingsButton("World map", icon: "map") { session.closeSettings(); session.openMap() }

                    if session.showHowToWin {
                        Text("Win by clearing every red B-cell orb before the timer hits zero. Lose if time expires or red orbs rebound past the fail line. Hit green pulses for stronger deploys.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(10)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if session.showControlsSheet {
                        Text(controlsCopy)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(10)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }

                    groupLabel("Campaign")
                    Button(role: .destructive) { session.resetProgress() } label: {
                        Label("Reset progress", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)

                    Text(session.appVersionLabel)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.top, 8)
                }
                .padding(22)
            }
            .frame(maxWidth: 440, maxHeight: 560)
            .background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(24)
        }
    }

    private func groupLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(.white.opacity(0.45))
            .padding(.top, 6)
    }

    private func settingsButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        }
        .buttonStyle(.bordered)
        .foregroundStyle(.white)
    }

    private var controlsCopy: String {
#if os(macOS)
        "Space / click field — Deploy\nT — cycle dose type\nP — pause\nR — restart\nController A — deploy · Menu — pause"
#else
        "Tap field or bolt — Deploy\nGreen/orange orbs — dose type\nSlider — dose size\nGear — settings"
#endif
    }

    // MARK: - Campaign map

    private var campaignMapOverlay: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Campaign")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(session.maxUnlockedLevel > 0
                      ? "Continue \(CampaignLevel.level(at: session.maxUnlockedLevel).stageLabel)"
                      : "World 1 — begin")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.7))

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(0..<8, id: \.self) { world in
                            worldRow(world)
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .frame(maxHeight: 360)

                HStack(spacing: 12) {
                    Button("Close") { session.closeMap() }
                        .buttonStyle(.bordered)
                    Button("Play") {
                        session.jumpToLevel(session.maxUnlockedLevel)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                }
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(20)
        }
    }

    @ViewBuilder
    private func worldRow(_ world: Int) -> some View {
        let unlocked = session.maxUnlockedLevel
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(CampaignWorld.worlds[world].name.components(separatedBy: " — ").first ?? "World \(world + 1)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(world * 4 <= unlocked ? .white : .white.opacity(0.35))
                if world == 2 {
                    Text("T-LNP")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(orangeOrb, in: Capsule())
                }
            }
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { stage in
                    let idx = world * 4 + stage
                    let cleared = idx < unlocked
                    let current = idx == unlocked || (unlocked == 0 && idx == 0)
                    let locked = idx > unlocked
                    Button {
                        if !locked { session.jumpToLevel(idx) }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(locked ? Color.white.opacity(0.08)
                                      : (stage == 3 ? orangeOrb.opacity(0.85) : cyanOrb.opacity(cleared ? 0.7 : 0.35)))
                                .frame(width: 56, height: 36)
                            if stage == 3 {
                                Text("BOSS")
                                    .font(.system(size: 9, weight: .black))
                                    .foregroundStyle(locked ? .white.opacity(0.3) : .black)
                            } else {
                                Text("\(stage + 1)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(locked ? .white.opacity(0.3) : .black.opacity(0.8))
                            }
                            if current {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.white, lineWidth: 2)
                                    .frame(width: 56, height: 36)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                }
            }
        }
    }

    // MARK: - Targeted unlock

    private var targetedUnlockOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                Circle().fill(orangeOrb).frame(width: 36, height: 36)
                    .shadow(color: orangeOrb.opacity(0.7), radius: 12)
                Text("Targeted LNP unlocked")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("Orange orbs home toward the densest red swarm. Costs more mRNA — use on tough clusters.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                Button("Got it") { session.dismissTargetedUnlock() }
                    .buttonStyle(.borderedProminent)
                    .tint(orangeOrb)
                    .foregroundStyle(.black)
            }
            .padding(28)
            .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(28)
        }
    }

    // MARK: - End / Pause

    private var endOverlay: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(session.state.phase == .won ? "CLEARED" : "FAILED")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .foregroundStyle(session.state.phase == .won ? greenOrb : redOrb)
                Text(endReason)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.9))
                Text("\(session.state.stageLabel)  ·  \(Int(session.state.score))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 10) {
                    Button("Retry", action: session.restartLevel)
                        .buttonStyle(.bordered)
                    Button("Map") { session.openMap() }
                        .buttonStyle(.bordered)
                    if session.state.phase == .won {
                        Button(nextTitle, action: session.continueCampaign)
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                    }
                }
            }
            .padding(28)
            .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(24)
        }
    }

    private var endReason: String {
        if session.state.phase == .won {
            return "CAR-T cleared every red orb. Goal met."
        }
        switch session.state.loseReason {
        case "rebound":
            return "B-cell rebound — red orbs flooded back. Clear them all to win."
        case "time":
            return "Time expired with red orbs still on the field."
        default:
            return "Red orbs remain. Clear every one to win."
        }
    }

    private var nextTitle: String {
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "Again" }
        if session.state.isWorldBoss { return "Next World" }
        return "Next"
    }

    private var pauseOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { session.togglePause() }
            VStack(spacing: 14) {
                Image(systemName: "pause.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 12) {
                    Button("Settings") { session.openSettings() }
                        .buttonStyle(.bordered)
                    Button("Map") { session.openMap() }
                        .buttonStyle(.bordered)
                    Button("Resume") { session.togglePause() }
                        .buttonStyle(.borderedProminent)
                        .tint(cyanOrb)
                        .foregroundStyle(.black)
                }
            }
            .padding(28)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func timeString(_ t: Double) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

#Preview {
    ContentView()
}
