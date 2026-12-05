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
                    Spacer()
                    if let banner = session.state.banner {
                        Text(banner)
                            .font(.system(.headline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                            .padding(.bottom, 12)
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
        .animation(.easeOut(duration: 0.25), value: session.state.banner)
        .animation(.easeOut(duration: 0.2), value: session.state.phase)
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("CAR-T")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.35, green: 0.95, blue: 0.85), Color(red: 0.2, green: 0.7, blue: 1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                Spacer()
                Text(session.state.phase.title.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            HStack(spacing: 10) {
                metric("mRNA", value: "\(Int(session.state.mRNA))", accent: Color(red: 0.2, green: 0.95, blue: 0.55))
                metric("CAR-T", value: "\(session.state.carTCount)", accent: Color(red: 0.3, green: 0.85, blue: 1))
                metric("B-cells", value: "\(session.state.bCellCount)", accent: Color(red: 0.95, green: 0.25, blue: 0.35))
                metric("TMCC", value: session.tmccBand.label, accent: tmccColor)
                metric("Score", value: "\(Int(session.state.score))", accent: Color(red: 1, green: 0.85, blue: 0.35))
            }

            ProgressView(value: min(1, session.state.mRNA / session.state.maxMRNA))
                .tint(Color(red: 0.2, green: 0.95, blue: 0.55))
                .scaleEffect(x: 1, y: 1.4, anchor: .center)
        }
        .padding(14)
        .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Dose \(Int(session.state.currentDose)) mRNA")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if session.state.combo > 1 {
                    Text("×\(session.state.combo) COMBO")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(red: 1, green: 0.8, blue: 0.3))
                }
            }

            Slider(
                value: Binding(
                    get: { session.state.currentDose },
                    set: { session.setDose($0) }
                ),
                in: 10...700
            )
            .tint(Color(red: 0.25, green: 0.9, blue: 0.75))

            HStack(spacing: 12) {
                Button(action: session.togglePause) {
                    Label(session.state.isPaused ? "Resume" : "Pause", systemImage: session.state.isPaused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(action: session.deploy) {
                    Label("Deploy LNP", systemImage: "bolt.fill")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: session.canDeploy
                                    ? [Color(red: 0.15, green: 0.95, blue: 0.65), Color(red: 0.2, green: 0.75, blue: 1)]
                                    : [Color.gray.opacity(0.4), Color.gray.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .foregroundStyle(.black.opacity(session.canDeploy ? 0.9 : 0.5))
                        .shadow(color: session.canDeploy ? Color.cyan.opacity(0.35) : .clear, radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(!session.canDeploy)
                .accessibilityLabel("Deploy lipid nanoparticles")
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
        "Space deploy · P pause · R restart · +/- dose · Game Controller A/Menu"
#else
        "Deploy LNPs to express CAR-T · High B-cell burden raises TMCC clearance"
#endif
    }

    private var tutorialOverlay: some View {
        VStack(spacing: 14) {
            Text("CAR-T")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text("Dose → Deploy LNP → CAR-T hunts B-cells.\nHigh B-cell burden raises TMCC and clears your CAR-T.\nClear every B-cell to win.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal)
            Button("Begin") {
                session.showTutorial = false
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
        }
        .padding(28)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(24)
    }

    private var endOverlay: some View {
        VStack(spacing: 16) {
            Text(session.state.phase == .won ? "Clearance Achieved" : "Burden Rebound")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Score \(Int(session.state.score)) · Kills \(session.state.totalKills)")
                .font(.title3.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            Text(session.state.phase == .won
                 ? "You sustained pressure until B-cells were eliminated."
                 : "TMCC and repopulation outpaced your dosing.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal)
            Button("Play Again", action: session.restart)
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.2, green: 0.85, blue: 0.75))
        }
        .padding(28)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(24)
    }

    private var pauseOverlay: some View {
        Text("Paused")
            .font(.system(size: 34, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(24)
            .background(.black.opacity(0.55), in: Capsule())
    }

    private var tmccColor: Color {
        switch session.tmccBand {
        case .low: return Color(red: 0.25, green: 0.95, blue: 0.55)
        case .medium: return Color(red: 1, green: 0.75, blue: 0.2)
        case .high: return Color(red: 1, green: 0.25, blue: 0.3)
        }
    }

    private func metric(_ title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(.body, design: .rounded).monospacedDigit().weight(.semibold))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

#Preview {
    ContentView()
}
