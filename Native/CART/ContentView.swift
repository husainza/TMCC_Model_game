import SwiftUI
import TMCCSim
import TMCCMetal
#if os(iOS)
import UIKit
#endif

/// Metal assay viewport (formerly the arcade root) — experiments play out here.
struct BattleView: View {
    @StateObject private var session = BattleSession()

    private let redOrb = Color(red: 0.98, green: 0.18, blue: 0.32)
    private let greenOrb = Color(red: 0.2, green: 0.95, blue: 0.55)
    private let orangeOrb = Color(red: 1.0, green: 0.65, blue: 0.15)
    private let cyanOrb = Color(red: 0.3, green: 0.85, blue: 1.0)
    private let peachOrb = Color(red: 1.0, green: 0.78, blue: 0.62)
    private let roseCRS = Color(red: 0.95, green: 0.35, blue: 0.45)

    var body: some View {
        ZStack {
            // Full-bleed playfield only — HUD/overlays stay inside the safe area (Dynamic Island).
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
                        guard !session.showSettings, !session.showCampaignMap, !session.showLoadout else { return }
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
                if let power = session.state.activePowerUp, session.state.powerUpTimeRemaining > 0.2 {
                    Label(power.title, systemImage: powerIcon(power))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(peachOrb)
                        .padding(.bottom, 4)
                        .allowsHitTesting(false)
                }
                compactControls
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if session.showBoarding { boardingOverlay }
            if session.showSettings { settingsOverlay }
            if session.showCampaignMap { campaignMapOverlay }
            if session.showLoadout { loadoutOverlay }
            if session.showTargetedUnlock { targetedUnlockOverlay }
            if session.showExVivoUnlock { exVivoUnlockOverlay }
            if session.showTierBUnlock { tierBUnlockOverlay }
            if session.state.phase == .won || session.state.phase == .lost, !session.showBoarding, !session.showLoadout {
                endOverlay
            }
            if session.state.isPaused,
               !session.showBoarding,
               !session.showSettings,
               !session.showCampaignMap,
               !session.showLoadout,
               session.state.phase != .won,
               session.state.phase != .lost {
                pauseOverlay
            }
        }
        .background(Color.black.ignoresSafeArea())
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
        .animation(.easeOut(duration: 0.2), value: session.showLoadout)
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
                Label("BOSS", systemImage: "flame.fill")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(orangeOrb, in: Capsule())
            }

            Spacer(minLength: 0)

            Image(systemName: "timer")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(session.state.timeRemaining < 20 ? orangeOrb : .white.opacity(0.7))
            Text(timeString(session.state.timeRemaining))
                .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(session.state.timeRemaining < 20 ? orangeOrb : .white)

            windowMeter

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
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(session.state.pulseActive ? greenOrb : .white.opacity(0.35))
            }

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

    /// Therapeutic window: cool ◀︎ safe band ▶︎ warm, with target icon.
    private var windowMeter: some View {
        let w = session.state.therapeuticWindow
        let band = session.state.windowBand
        let needle = Color.white
        return HStack(spacing: 4) {
            Image(systemName: "scope")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(band == .inWindow ? cyanOrb : (band == .over ? roseCRS : Color(red: 0.45, green: 0.65, blue: 1)))
            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.35, green: 0.55, blue: 0.85),
                                Color(red: 0.35, green: 0.85, blue: 0.75),
                                roseCRS
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 52, height: 10)
                    .opacity(0.7)
                // Safe band markers
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 1.5, height: 12)
                    .offset(x: -8)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 1.5, height: 12)
                    .offset(x: 10)
                Capsule()
                    .fill(needle)
                    .frame(width: 4, height: 14)
                    .shadow(color: .white.opacity(0.7), radius: 2)
                    .offset(x: CGFloat((w - 0.5) * 40))
            }
            .frame(width: 56, height: 16)
        }
        .accessibilityLabel("Therapeutic window")
    }

    private var objectiveChip: some View {
        HStack(spacing: 10) {
            Image(systemName: "allergens")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(redOrb)
            Text("\(session.state.bCellCount)")
                .font(.caption.monospacedDigit().weight(.heavy))
                .foregroundStyle(redOrb)

            crsMeter

            Image(systemName: "thermometer.medium")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(orangeOrb.opacity(0.85))
            ProgressView(value: min(1, session.state.tmccLevel / 1.2))
                .tint(orangeOrb)
                .frame(width: 36)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.45), in: Capsule())
        .opacity(session.showBoarding && session.boardingBeat == .brand ? 0 : 1)
    }

    /// CRS meter with calm / warm / hot zones + heartbeat icon.
    private var crsMeter: some View {
        let crs = session.state.crsLevel
        let pending = session.state.crsPending
        let fill = min(1, crs / 100)
        let pendingFill = min(1, (crs + pending) / 100)
        let tint: Color = {
            switch session.state.crsBand {
            case .calm: return Color(red: 0.45, green: 0.85, blue: 0.7)
            case .warm: return Color(red: 1.0, green: 0.7, blue: 0.35)
            case .hot, .collapse: return roseCRS
            }
        }()
        return HStack(spacing: 4) {
            Image(systemName: session.state.crsBand == .hot || session.state.crsBand == .collapse
                  ? "heart.fill" : "heart")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .opacity(session.state.crsBand == .hot || session.state.crsBand == .collapse ? 1 : 0.9)
                .scaleEffect(session.state.crsBand == .hot || session.state.crsBand == .collapse ? 1.12 : 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 64, height: 10)
                // Zone ticks: 30 / 60 / 86
                HStack(spacing: 0) {
                    Color.clear.frame(width: 64 * 0.30)
                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1, height: 10)
                    Color.clear.frame(width: 64 * 0.30)
                    Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 10)
                    Spacer(minLength: 0)
                }
                .frame(width: 64, height: 10)
                Capsule()
                    .fill(tint.opacity(0.35))
                    .frame(width: 64 * pendingFill, height: 10)
                Capsule()
                    .fill(tint)
                    .frame(width: max(2, 64 * fill), height: 10)
                    .animation(.easeOut(duration: 0.2), value: crs)
            }
            .frame(width: 64, height: 10)
        }
        .accessibilityLabel("CRS")
    }

    private func powerIcon(_ id: PowerUpID) -> String {
        switch id {
        case .pulseStretch: return "circle.dashed"
        case .mrnaSiphon: return "drop.fill"
        case .tmccShade: return "cloud.fog.fill"
        case .overexpress: return "bolt.heart.fill"
        case .focusBeacon: return "location.north.fill"
        case .steroidPremed: return "cross.case.fill"
        case .ivFluids: return "humidity.fill"
        case .bridgeVial: return "capsule.fill"
        case .clutchChrono: return "clock.arrow.circlepath"
        }
    }

    private var compactControls: some View {
        VStack(spacing: 6) {
            if session.state.midRunSwapAvailable, !session.state.midRunSwapUsed, session.state.worldIndex >= 3 {
                HStack(spacing: 10) {
                    if session.state.loadout.path == .inVivo {
                        Button("Chassis", action: session.midRunSwapChassis)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Button("Cargo", action: session.midRunSwapCargo)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            HStack(spacing: 12) {
                if session.state.loadout.path == .inVivo {
                    HStack(spacing: 8) {
                        ForEach(session.state.availableDoses, id: \.self) { type in
                            Button { session.setDoseType(type) } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(doseOrbColor(type))
                                        .frame(width: session.state.doseType == type ? 28 : 22,
                                               height: session.state.doseType == type ? 28 : 22)
                                    Image(systemName: chassisIcon(type))
                                        .font(.system(size: session.state.doseType == type ? 12 : 10, weight: .bold))
                                        .foregroundStyle(.black.opacity(0.75))
                                }
                                .overlay {
                                    if session.state.doseType == type {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color.white.opacity(0.9), lineWidth: 2)
                                            .frame(width: 28, height: 28)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(type.title)
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "capsule.portrait.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(cyanOrb)
                        ForEach(0..<min(6, max(1, session.state.vialPips)), id: \.self) { _ in
                            Capsule()
                                .fill(cyanOrb)
                                .frame(width: 7, height: 14)
                                .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 1))
                        }
                    }
                }

                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.15), lineWidth: 3)
                        .frame(width: 28, height: 28)
                    Circle()
                        .trim(from: 0, to: CGFloat(session.state.doseCapFractionRemaining))
                        .stroke(
                            session.state.doseCapFractionRemaining < 0.2 ? roseCRS : greenOrb,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 28, height: 28)
                    Image(systemName: "syringe.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(session.state.doseCapFractionRemaining < 0.2 ? roseCRS : greenOrb)
                }
                .accessibilityLabel("Dose cap")

                Slider(
                    value: Binding(
                        get: { session.state.currentDose },
                        set: { session.setDose($0) }
                    ),
                    in: 10...min(700, max(10, session.state.maxMRNA))
                )
                .tint(session.state.loadout.path == .exVivo ? cyanOrb
                      : (session.state.doseType == .targetedLNP ? orangeOrb : greenOrb))
                .frame(maxWidth: 100)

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
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.35), in: Capsule())
        .opacity(session.showSettings || session.showCampaignMap || session.showLoadout ? 0.3 : 1)
        .allowsHitTesting(!session.showSettings && !session.showCampaignMap && !session.showLoadout)
    }

    private var deployColors: [Color] {
        guard session.canDeploy else {
            return [Color.gray.opacity(0.45), Color.gray.opacity(0.35)]
        }
        if session.state.pulseActive { return [greenOrb, Color.yellow] }
        if session.state.loadout.path == .exVivo { return [cyanOrb, Color.white] }
        if session.state.doseType == .targetedLNP { return [orangeOrb, Color.yellow] }
        return [greenOrb, cyanOrb]
    }

    private func doseOrbColor(_ type: DoseType) -> Color {
        switch type {
        case .standardLNP: return greenOrb
        case .efficientLNP: return Color(red: 0.15, green: 0.9, blue: 0.7)
        case .targetedLNP: return orangeOrb
        case .stealthLNP: return Color(red: 0.4, green: 0.7, blue: 0.55)
        }
    }

    private func chassisIcon(_ type: DoseType) -> String {
        switch type {
        case .standardLNP: return "hexagon.fill"
        case .efficientLNP: return "bolt.horizontal.fill"
        case .targetedLNP: return "scope"
        case .stealthLNP: return "eye.slash.fill"
        }
    }

    private func tissueIcon(_ t: TissueCompartment) -> String {
        switch t {
        case .blood: return "drop.fill"
        case .spleen: return "leaf.fill"
        case .lymphNodes: return "circle.grid.3x3.fill"
        }
    }

    private func cargoIcon(_ c: mRNACargo) -> String {
        switch c {
        case .linear: return "line.diagonal"
        case .modified: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .circular: return "circle.circle"
        }
    }

    private func pathIcon(_ p: TherapyPath) -> String {
        switch p {
        case .inVivo: return "arrow.triangle.branch"
        case .exVivo: return "capsule.portrait.fill"
        }
    }

    // MARK: - Loadout

    private var loadoutOverlay: some View {
        let level = CampaignLevel.level(at: session.pendingLevelIndex)
        return ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Loadout · \(level.stageLabel)")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Cap \(Int(level.doseCap)) · \(level.blurb)")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.65))

                    // Cap preview sparkline
                    GeometryReader { g in
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 8)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(greenOrb)
                                    .frame(width: g.size.width * 0.85, height: 8)
                            }
                    }
                    .frame(height: 8)

                    groupLabel("Path")
                    iconChipRow(
                        level.availablePaths.map { ($0.title, pathIcon($0)) },
                        selected: session.draftLoadout.path.title
                    ) { title in
                        if let p = TherapyPath.allCases.first(where: { $0.title == title }),
                           level.forcedPath == nil {
                            session.draftLoadout.path = p
                        }
                    }

                    groupLabel("Tissue")
                    iconChipRow(
                        level.availableTissues.map { ($0.title, tissueIcon($0)) },
                        selected: session.draftLoadout.tissue.title
                    ) { title in
                        if let t = TissueCompartment.allCases.first(where: { $0.title == title }),
                           level.forcedTissue == nil {
                            session.draftLoadout.tissue = t
                        }
                    }

                    if session.draftLoadout.path == .inVivo {
                        groupLabel("Chassis")
                        iconChipRow(
                            level.availableDoses.map { ($0.shortTitle, chassisIcon($0)) },
                            selected: session.draftLoadout.chassis.shortTitle
                        ) { title in
                            if let d = level.availableDoses.first(where: { $0.shortTitle == title }) {
                                session.draftLoadout.chassis = d
                            }
                        }
                    }

                    groupLabel("Potency")
                    iconChipRow(
                        level.availablePotencies.map { ($0.title, "burst.fill") },
                        selected: session.draftLoadout.potency.title
                    ) { title in
                        if let p = level.availablePotencies.first(where: { $0.title == title }) {
                            session.draftLoadout.potency = p
                        }
                    }

                    groupLabel("Cargo")
                    VStack(alignment: .leading, spacing: 6) {
                        iconChipRow(
                            level.availableCargos.map { ($0.title, cargoIcon($0)) },
                            selected: session.draftLoadout.cargo.title
                        ) { title in
                            if let c = level.availableCargos.first(where: { $0.title == title }) {
                                session.draftLoadout.cargo = c
                            }
                        }
                        Text(session.draftLoadout.cargo.oneLiner)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    Text(session.draftLoadout.path == .inVivo
                         ? session.draftLoadout.chassis.hint
                         : TherapyPath.exVivo.hint)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))

                    Button("Confirm") { session.confirmLoadout() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
                        .frame(maxWidth: .infinity)
                }
                .padding(22)
            }
            .frame(maxWidth: 440, maxHeight: 580)
            .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(20)
        }
    }

    private func chipRow(_ titles: [String], selected: String, onPick: @escaping (String) -> Void) -> some View {
        iconChipRow(titles.map { ($0, "circle.fill") }, selected: selected, onPick: onPick)
    }

    private func iconChipRow(
        _ items: [(String, String)],
        selected: String,
        onPick: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { title, icon in
                Button {
                    onPick(title)
                } label: {
                    Label(title, systemImage: icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(title == selected ? .black : .white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(title == selected ? cyanOrb : Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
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
                        legendIcon(redOrb, "allergens", "B")
                        legendIcon(greenOrb, "hexagon.fill", "LNP")
                        legendIcon(orangeOrb, "scope", "T-LNP")
                        legendIcon(cyanOrb, "shield.lefthalf.filled", "CAR-T")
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
            LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0.15), .clear],
                           startPoint: .bottom, endPoint: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        legendIcon(color, "circle.fill", label)
    }

    private func legendIcon(_ color: Color, _ icon: String, _ label: String) -> some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(color)
                    .frame(width: 22, height: 22)
                    .shadow(color: color.opacity(0.6), radius: 6)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black.opacity(0.75))
            }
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
                    settingsButton("Reset loadout prefs", icon: "slider.horizontal.3") { session.resetLoadoutPrefs() }

                    if session.showHowToWin {
                        Text("Win by clearing every red B-cell orb before the timer, rebound, or CRS collapse. Stay in the bright window band. Hit green pulses. Dose cap is hard — Siphon fills mRNA but never raises the cap.")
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
        "Space / click field — Deploy\nT — cycle chassis\nP — pause\nR — restart\nController A — deploy · Menu — pause"
#else
        "Tap field or bolt — Deploy\nChassis orbs — LNP type\nSlider — dose size\nCap arc — remaining exposure\nGear — settings"
#endif
    }

    // MARK: - Campaign map

    private var campaignMapOverlay: some View {
        let worldCount = session.depthHubEnabled || session.maxUnlockedLevel >= CampaignLevel.tierALevels
            ? CampaignWorld.worlds.count : CampaignWorld.tierACount
        return ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(session.depthHubEnabled ? "Campaign · Depth" : "Campaign")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(session.maxUnlockedLevel > 0
                      ? "Continue \(CampaignLevel.level(at: session.maxUnlockedLevel).stageLabel)"
                      : "World 1 — begin")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.7))

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(0..<worldCount, id: \.self) { world in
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
        let isTierB = world >= CampaignWorld.tierACount
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(CampaignWorld.worlds[world].name.components(separatedBy: " — ").first ?? "World \(world + 1)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(world * 4 <= unlocked ? .white : .white.opacity(0.35))
                if world == 2 {
                    Text("EX / T-LNP")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(orangeOrb, in: Capsule())
                }
                if isTierB {
                    Text("DEPTH")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(peachOrb, in: Capsule())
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
                            Group {
                                if isTierB {
                                    Capsule()
                                        .fill(locked ? Color.white.opacity(0.08)
                                              : (stage == 3 ? orangeOrb.opacity(0.85) : peachOrb.opacity(cleared ? 0.7 : 0.35)))
                                        .frame(width: 56, height: 36)
                                } else {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(locked ? Color.white.opacity(0.08)
                                              : (stage == 3 ? orangeOrb.opacity(0.85) : cyanOrb.opacity(cleared ? 0.7 : 0.35)))
                                        .frame(width: 56, height: 36)
                                }
                            }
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

    // MARK: - Unlock overlays

    private var targetedUnlockOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                Circle().fill(orangeOrb).frame(width: 36, height: 36)
                    .shadow(color: orangeOrb.opacity(0.7), radius: 12)
                Text("Targeted LNP unlocked")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("Orange orbs home toward the densest red swarm. Costs more exposure — use on tough clusters.")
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

    private var exVivoUnlockOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(cyanOrb).frame(width: 36, height: 36)
                    Circle().fill(Color.white).frame(width: 10, height: 10)
                }
                Text("Ex vivo CAR unlocked")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("Two ways to field CAR-T. Ex vivo skips the convert — bigger window shove, same stage dose cap.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                Button("Got it") { session.dismissExVivoUnlock() }
                    .buttonStyle(.borderedProminent)
                    .tint(cyanOrb)
                    .foregroundStyle(.black)
            }
            .padding(28)
            .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(28)
        }
    }

    private var tierBUnlockOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Protocol Depth")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("Tier B worlds 9–12 unlock. Narrower windows, storm wards, dual protocols, final exposure.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                Button("Enter Depth") { session.dismissTierBUnlock() }
                    .buttonStyle(.borderedProminent)
                    .tint(peachOrb)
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
                if session.state.phase == .won {
                    Text(session.state.debriefLine)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.55))
                }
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
            return "B-cell rebound — red orbs flooded back."
        case "time":
            return "Time expired with red orbs still on the field."
        case "crs":
            return "CRS collapse — the field ran too hot."
        case "tmcc":
            return "TMCC burned out the hunters."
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
                VStack(alignment: .leading, spacing: 6) {
                    Text("Window · CRS · Cap")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Bright band = therapeutic window. Rose storm = CRS. Arc = dose cap. Premed cools CRS.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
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
    BattleView()
}
