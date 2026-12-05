import SwiftUI
import TMCCSim
import TMCCMetal

struct ContentView: View {
    @StateObject private var session = BattleSession()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MetalBattleHost(snapshot: session.snapshot)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                    if session.state.pulseActive {
                        pulseBanner
                            .padding(.top, 8)
                    }
                    Spacer()
                    if let banner = session.state.banner {
                        Text(banner)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 10)
                    }
                    bottomControls
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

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
        .preferredColorScheme(.dark)
        .onAppear { session.start() }
        .onDisappear { session.stop() }
        .animation(.easeOut(duration: 0.2), value: session.state.pulseActive)
        .animation(.easeOut(duration: 0.25), value: session.state.banner)
        .animation(.easeOut(duration: 0.2), value: session.state.phase)
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("CAR-T")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.35, green: 0.95, blue: 0.85), Color(red: 0.2, green: 0.7, blue: 1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                // Compact Mario-style world map strip (8 worlds × current stage dots)
                HStack(spacing: 3) {
                    ForEach(0..<8, id: \.self) { w in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(worldMapFill(w))
                            .frame(width: 10, height: w == session.state.worldIndex ? 10 : 6)
                    }
                }
                Spacer(minLength: 4)
                Text(session.state.stageLabel)
                    .font(.caption2.weight(.black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        LinearGradient(
                            colors: session.state.isWorldBoss
                                ? [Color.orange, Color.yellow]
                                : [Color(red: 0.3, green: 0.95, blue: 0.75), Color.cyan],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle()
                            .fill(i <= session.state.levelInWorld
                                  ? (i == 3 ? Color.orange : Color(red: 0.3, green: 0.95, blue: 0.7))
                                  : Color.white.opacity(0.2))
                            .frame(width: i == 3 ? 8 : 6, height: i == 3 ? 8 : 6)
                    }
                }
            }

            HStack(spacing: 6) {
                metric("Time", value: timeString(session.state.timeRemaining), accent: session.state.timeRemaining < 20 ? .orange : .white)
                metric("mRNA", value: "\(Int(session.state.mRNA))", accent: Color(red: 0.2, green: 0.95, blue: 0.55))
                metric("CAR-T", value: "\(session.state.carTCount)", accent: Color(red: 0.3, green: 0.85, blue: 1))
                metric("B", value: "\(session.state.bCellCount)", accent: Color(red: 0.95, green: 0.25, blue: 0.35))
                metric("TMCC", value: session.tmccBand.label, accent: tmccColor)
            }

            HStack(spacing: 8) {
                labeledBar("Pressure", value: session.state.pressureMeter, tint: Color(red: 1, green: 0.4, blue: 0.25))
                labeledBar("mRNA", value: min(1, session.state.mRNA / session.state.maxMRNA), tint: Color(red: 0.2, green: 0.95, blue: 0.55))
                if session.state.pulseActive {
                    labeledBar(
                        "Pulse",
                        value: session.state.pulseTimeRemaining / max(0.1, session.state.pulseWindowDuration),
                        tint: Color(red: 0.3, green: 1, blue: 0.55)
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func worldMapFill(_ world: Int) -> Color {
        if world < session.state.worldIndex {
            return Color(red: 0.3, green: 0.95, blue: 0.7).opacity(0.9)
        }
        if world == session.state.worldIndex {
            return session.state.isWorldBoss ? Color.orange : Color.cyan
        }
        return Color.white.opacity(0.18)
    }

    private var pulseBanner: some View {
        Text("DEPLOY PULSE")
            .font(.system(.headline, design: .rounded).weight(.black))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.3, green: 1, blue: 0.55), Color(red: 0.95, green: 0.9, blue: 0.2)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .shadow(color: .green.opacity(0.45), radius: 12, y: 2)
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Dose \(Int(session.state.currentDose)) · cost \(Int(session.state.effectiveDoseCost))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if session.state.combo > 1 {
                    Text("×\(session.state.combo)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(red: 1, green: 0.8, blue: 0.3))
                }
                if session.state.surgeActive {
                    Text("SURGE")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.75), in: Capsule())
                }
            }

            // Dose type picker
            HStack(spacing: 8) {
                ForEach(session.state.availableDoses, id: \.self) { type in
                    Button {
                        session.setDoseType(type)
                    } label: {
                        Text(type.shortTitle)
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                session.state.doseType == type
                                    ? AnyShapeStyle(LinearGradient(colors: type == .targetedLNP
                                                                   ? [Color.orange, Color.yellow]
                                                                   : [Color(red: 0.15, green: 0.95, blue: 0.65), Color.cyan],
                                                                   startPoint: .leading, endPoint: .trailing))
                                    : AnyShapeStyle(Color.white.opacity(0.12)),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .foregroundStyle(session.state.doseType == type ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }
            }

            Slider(
                value: Binding(
                    get: { session.state.currentDose },
                    set: { session.setDose($0) }
                ),
                in: 10...700
            )
            .tint(session.state.doseType == .targetedLNP ? Color.orange : Color(red: 0.25, green: 0.9, blue: 0.75))

            HStack(spacing: 10) {
                Button(action: session.togglePause) {
                    Image(systemName: session.state.isPaused ? "play.fill" : "pause.fill")
                        .frame(width: 48, height: 48)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(action: session.toggleMusic) {
                    Image(systemName: session.musicMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 48, height: 48)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(action: session.deploy) {
                    Label(session.state.pulseActive ? "HIT PULSE" : "Deploy \(session.state.doseType.shortTitle)", systemImage: "bolt.fill")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: session.canDeploy
                                    ? (session.state.pulseActive
                                       ? [Color(red: 0.3, green: 1, blue: 0.55), Color.yellow]
                                       : (session.state.doseType == .targetedLNP
                                          ? [Color.orange, Color.yellow]
                                          : [Color(red: 0.15, green: 0.95, blue: 0.65), Color(red: 0.2, green: 0.75, blue: 1)]))
                                    : [Color.gray.opacity(0.4), Color.gray.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .foregroundStyle(.black.opacity(session.canDeploy ? 0.9 : 0.5))
                }
                .buttonStyle(.plain)
                .disabled(!session.canDeploy)
            }

            Text(controlsHint)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.ultraThinMaterial.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var controlsHint: String {
#if os(macOS)
        "Space deploy · T dose type · P pause · timed green pulses · surges raise TMCC"
#else
        "Hit green deploy pulses · switch LNP / Targeted LNP · survive surges"
#endif
    }

    private var tutorialOverlay: some View {
        VStack(spacing: 14) {
            Text("CAR-T Run")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text(tutorialBody)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal)
            Button(tutorialCTA) {
                session.showTutorial = false
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
        }
        .padding(28)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(24)
    }

    private var tutorialBody: String {
        let base = "8 worlds · 4 stages each (32 total).\nHit timed DEPLOY PULSES.\nTargeted LNPs unlock in World 3.\nStage 4 of every world is a boss."
        if session.state.levelIndex > 0 {
            return "Continue \(session.state.stageLabel) — \(session.state.levelName)\n\n\(base)"
        }
        return "World 1 is easy — World 8 is brutal.\n\(base)"
    }

    private var tutorialCTA: String {
        session.state.levelIndex > 0 ? "Continue \(session.state.stageLabel)" : "Start World 1"
    }

    private var endOverlay: some View {
        VStack(spacing: 16) {
            Text(endTitle)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("\(session.state.stageLabel) · Score \(Int(session.state.score))")
                .font(.title3.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            Text("Pulses \(session.state.pulsesHit) hit / \(session.state.pulsesMissed) missed")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
            Text(session.state.banner ?? "")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal)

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
        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(24)
    }

    private var pauseOverlay: some View {
        Text("Paused")
            .font(.system(size: 34, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(24)
            .background(.black.opacity(0.55), in: Capsule())
    }

    private var endTitle: String {
        if session.state.phase != .won { return "Stage Failed" }
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "All Worlds Cleared" }
        if session.state.isWorldBoss { return "World Cleared" }
        return "Stage Cleared"
    }

    private var nextButtonTitle: String {
        if session.state.levelIndex >= CampaignLevel.totalLevels - 1 { return "Play Again" }
        if session.state.isWorldBoss { return "Next World" }
        return "Next Stage"
    }

    private var tmccColor: Color {
        switch session.tmccBand {
        case .low: return Color(red: 0.25, green: 0.95, blue: 0.55)
        case .medium: return Color(red: 1, green: 0.75, blue: 0.2)
        case .high: return Color(red: 1, green: 0.25, blue: 0.3)
        }
    }

    private func timeString(_ t: Double) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func labeledBar(_ title: String, value: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
            ProgressView(value: min(1, max(0, value)))
                .tint(tint)
        }
    }

    private func metric(_ title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(.callout, design: .rounded).monospacedDigit().weight(.semibold))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

#Preview {
    ContentView()
}
