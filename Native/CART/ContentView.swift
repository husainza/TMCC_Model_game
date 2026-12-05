import SwiftUI
import TMCCSim
import TMCCMetal

struct ContentView: View {
    @StateObject private var session = BattleSession()

    var body: some View {
        ZStack {
            MetalBattleHost()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                Text("CAR-T")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Native Metal scaffold — battle loop arrives next.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))

                Spacer()

                HStack(spacing: 16) {
                    metric("mRNA", value: Int(session.simulation.state.mRNA).description)
                    metric("B-cells", value: session.simulation.state.bCellCount.description)
                    metric("TMCC", value: TMCCBand.band(for: session.simulation.state.tmccLevel).rawValue.uppercased())
                }

                Button(action: session.deploy) {
                    Text("Deploy LNP")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.cyan.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .disabled(!session.canDeploy)
                .opacity(session.canDeploy ? 1 : 0.45)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color.black)
        .onAppear { session.start() }
        .onDisappear { session.stop() }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.title3.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

#Preview {
    ContentView()
}
