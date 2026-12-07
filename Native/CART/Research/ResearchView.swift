import SwiftUI
import TMCCSim

/// Primary loop root: Celpreso Institute campus → bench → planner → Metal assay → results → dossier → nomination.
struct ContentView: View {
    @StateObject private var lab = ResearchSession()
    @State private var screen: Screen = .campus
    @State private var benchTab = 0
    @State private var showAssay = false
    @State private var showSettings = false
    @State private var showNotebook = false
    @State private var avatar = CGPoint(x: 0.5, y: 0.62)

    enum Screen: String, CaseIterable { case campus, bench, planner, results, dossier, office }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch screen {
                case .campus: campus
                case .bench: bench
                case .planner: planner
                case .results: results
                case .dossier: dossierCompare
                case .office: office
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            navBar
        }
        .background(Color(red: 0.05, green: 0.07, blue: 0.11).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showAssay) {
            ZStack(alignment: .topTrailing) {
                BattleView()
                Button("Finish assay → Results") { showAssay = false; screen = .results }
                    .buttonStyle(.borderedProminent).padding(16)
            }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showNotebook) { notebookSheet }
        .overlay { if lab.onboardingStep != nil { onboardingOverlay } }
    }

    // MARK: Top / nav
    private var topBar: some View {
        HStack(spacing: 10) {
            Label(lab.program.title, systemImage: "building.columns.fill").font(.caption.weight(.heavy)).foregroundStyle(.white)
            Spacer()
            Label("\(lab.sandboxMode ? 999 : lab.career.funding)", systemImage: "diamond.fill").foregroundStyle(Color(red: 0.4, green: 0.9, blue: 0.7))
            Label("\(lab.sandboxMode ? 999 : lab.career.weeksLeft) wk", systemImage: "clock.fill").foregroundStyle(.orange)
            Label("\(lab.career.reputation)", systemImage: "star.fill").foregroundStyle(.yellow)
            Button { showSettings = true } label: { Image(systemName: "gearshape.fill").foregroundStyle(.white) }
                .accessibilityLabel("Settings")
        }
        .font(.caption.weight(.bold)).padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color.black.opacity(0.45))
    }

    private var navBar: some View {
        HStack {
            navButton(.campus, "building.2.fill", "Campus")
            navButton(.bench, "flask.fill", "Bench")
            navButton(.planner, "testtube.2", "Plan")
            navButton(.dossier, "person.3.fill", "Compare")
            navButton(.office, "flag.checkered", "Review")
        }.padding(.vertical, 6).background(Color.black.opacity(0.5))
    }
    private func navButton(_ s: Screen, _ icon: String, _ label: String) -> some View {
        Button { screen = s } label: {
            VStack(spacing: 2) { Image(systemName: icon); Text(label).font(.caption2) }
                .foregroundStyle(screen == s ? Color(red: 0.4, green: 0.9, blue: 0.85) : .white.opacity(0.6))
                .frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }

    // MARK: Campus (open world hub)
    private var campus: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.2), Color(red: 0.05, green: 0.09, blue: 0.13)],
                               startPoint: .top, endPoint: .bottom)
                // Courtyard paths
                RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.06))
                    .frame(width: geo.size.width * 0.86, height: geo.size.height * 0.5)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.55)
                station("Bench Lab", "flask.fill", .bench, x: 0.22, y: 0.24, geo: geo, color: .green)
                station("Assay Wing", "waveform.path.ecg", .planner, x: 0.78, y: 0.24, geo: geo, color: .cyan)
                station("Analysis Core", "chart.xyaxis.line", .dossier, x: 0.22, y: 0.82, geo: geo, color: .purple)
                station("Program Office", "flag.checkered", .office, x: 0.78, y: 0.82, geo: geo, color: .orange)
                station("Supply Dock", "shippingbox.fill", .office, x: 0.5, y: 0.13, geo: geo, color: .yellow)
                // Avatar — distinct scientist silhouette, thumbstick-drag / arrows / WASD
                ZStack {
                    Circle().fill(Color(red: 0.4, green: 0.9, blue: 0.85).opacity(0.25)).frame(width: 54, height: 54)
                    Image(systemName: "person.crop.circle.fill.badge.checkmark")
                        .font(.system(size: 34)).foregroundStyle(.white)
                }
                .position(x: avatar.x * geo.size.width, y: avatar.y * geo.size.height)
                .gesture(DragGesture().onChanged { v in
                    avatar = CGPoint(x: min(max(v.location.x / max(geo.size.width, 1), 0.06), 0.94),
                                     y: min(max(v.location.y / max(geo.size.height, 1), 0.08), 0.94))
                }.onEnded { _ in checkStationProximity(geo: geo) })
                VStack {
                    Spacer()
                    if let event = lab.career.campusEvent {
                        Label(event, systemImage: "sparkles").font(.caption.weight(.semibold))
                            .padding(10).background(.black.opacity(0.65), in: Capsule()).padding(.bottom, 8)
                    } else {
                        Text("Walk into a glowing station — or tap it. 1–5 hotkeys · WASD/arrows · controller stick + A")
                            .font(.caption2).foregroundStyle(.white.opacity(0.55)).padding(.bottom, 8)
                    }
                }
            }
        }
        .focusable()
        .onKeyPress(.leftArrow) { moveAvatar(dx: -0.07, dy: 0); return .handled }
        .onKeyPress(.rightArrow) { moveAvatar(dx: 0.07, dy: 0); return .handled }
        .onKeyPress(.upArrow) { moveAvatar(dx: 0, dy: -0.07); return .handled }
        .onKeyPress(.downArrow) { moveAvatar(dx: 0, dy: 0.07); return .handled }
        .onKeyPress("1") { screen = .campus; return .handled }
        .onKeyPress("2") { screen = .bench; return .handled }
        .onKeyPress("3") { screen = .planner; return .handled }
        .onKeyPress("4") { screen = .dossier; return .handled }
        .onKeyPress("5") { screen = .office; return .handled }
        .onKeyPress("e") { screen = .bench; return .handled }
    }
    private func moveAvatar(dx: Double, dy: Double) {
        avatar = CGPoint(x: min(max(avatar.x + dx, 0.06), 0.94), y: min(max(avatar.y + dy, 0.08), 0.94))
    }
    private func checkStationProximity(geo: GeometryProxy) {
        let spots: [(Screen, Double, Double)] = [(.bench, 0.22, 0.24), (.planner, 0.78, 0.24), (.dossier, 0.22, 0.82), (.office, 0.78, 0.82)]
        for (s, x, y) in spots where abs(avatar.x - x) < 0.16 && abs(avatar.y - y) < 0.16 { screen = s; return }
    }
    private func station(_ title: String, _ icon: String, _ target: Screen, x: Double, y: Double, geo: GeometryProxy, color: Color) -> some View {
        Button { screen = target } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(color.opacity(0.22)).frame(width: 74, height: 64)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.7), lineWidth: 1.5))
                    Image(systemName: icon).font(.system(size: 26)).foregroundStyle(color)
                }
                Text(title).font(.caption2.weight(.bold)).foregroundStyle(.white)
            }
        }.buttonStyle(.plain).position(x: x * geo.size.width, y: y * geo.size.height)
    }

    // MARK: Bench
    private var bench: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Bench · \(lab.draft.name) v\(lab.draft.version)").font(.title3.weight(.bold)).foregroundStyle(.white)
                    Spacer()
                    Button("Clone", systemImage: "doc.on.doc") { lab.cloneCandidate() }
                    Button("New", systemImage: "plus") { lab.newCandidate() }
                }.font(.caption.weight(.bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(lab.career.candidates) { c in
                        Button(c.name) { lab.select(c) }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(c.id == lab.selectedID ? Color(red: 0.4, green: 0.9, blue: 0.85) : Color.white.opacity(0.12), in: Capsule())
                            .foregroundStyle(c.id == lab.selectedID ? .black : .white)
                    } }
                }
                Picker("Bench", selection: $benchTab) { Text("LNP particle").tag(0); Text("CAR cassette").tag(1) }.pickerStyle(.segmented)
                if benchTab == 0 { lnpBench } else { carBench }
                traitBars
                HStack {
                    Button("Save version") { lab.saveDraftAsNewVersion() }.buttonStyle(.borderedProminent)
                    Menu("Template") {
                        Button("Standard") { lab.applyTemplate(.standardLNP) }
                        Button("Efficient") { lab.applyTemplate(.efficientLNP) }
                        Button("Targeted") { lab.applyTemplate(.targetedLNP) }
                        Button("Stealth") { lab.applyTemplate(.stealthLNP) }
                    }.buttonStyle(.bordered)
                    Button("Design experiment →") { lab.applyDraft(); screen = .planner }.buttonStyle(.bordered)
                }.font(.caption.weight(.bold))
            }.padding(16)
        }
    }

    private var particleSilhouette: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                // Ligand Y-spokes / PEG fuzz — never a plain orb.
                Capsule().fill(lab.draft.lnp.ligand == .none ? Color.white.opacity(0.15) : Color.orange)
                    .frame(width: 4, height: lab.draft.lnp.ligand == .none ? 10 : 20)
                    .offset(y: -CGFloat(34 + lab.draft.lnp.sizeNM / 6))
                    .rotationEffect(.degrees(Double(i) * 45))
            }
            Circle().fill(LinearGradient(colors: [.green.opacity(0.85), .teal.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: CGFloat(lab.draft.lnp.sizeNM), height: CGFloat(lab.draft.lnp.sizeNM))
                .overlay(Circle().stroke(lab.draft.lnp.positiveCharge ? Color(red: 0.95, green: 0.35, blue: 0.45) : Color.white.opacity(0.5), lineWidth: lab.draft.lnp.positiveCharge ? 4 : 2))
            Image(systemName: "drop.fill").foregroundStyle(.black.opacity(0.6))
        }.frame(height: 170)
    }

    private var lnpBench: some View {
        VStack(alignment: .leading, spacing: 10) {
            particleSilhouette.frame(maxWidth: .infinity)
            benchRow("Ionizable lipid") { chips(IonizableLipid.allCases.map(\.title), sel: lab.draft.lnp.ionizable.title) { t in if let v = IonizableLipid.allCases.first(where: { $0.title == t }) { lab.draft.lnp.ionizable = v } } }
            benchRow("Helper lipid") { toggleChip("Fusogenic +", on: lab.draft.lnp.fusogenicHelper) { lab.draft.lnp.fusogenicHelper.toggle() } }
            benchRow("Cholesterol") { chips(["Med", "High"], sel: lab.draft.lnp.cholesterolHigh ? "High" : "Med") { lab.draft.lnp.cholesterolHigh = ($0 == "High") } }
            benchRow("PEG %") { chips(["0.5", "1.5", "3.0"], sel: "\(lab.draft.lnp.pegPercent)") { lab.draft.lnp.pegPercent = Double($0) ?? 1.5 } }
            benchRow("Size nm") { chips(["60", "90", "130"], sel: "\(Int(lab.draft.lnp.sizeNM))") { lab.draft.lnp.sizeNM = Double($0) ?? 90 } }
            benchRow("Charge") { chips(["−", "Neutral", "+"], sel: lab.draft.lnp.positiveCharge ? "+" : (lab.draft.lnp.negativeCharge ? "−" : "Neutral")) { t in lab.draft.lnp.positiveCharge = t == "+"; lab.draft.lnp.negativeCharge = t == "−" } }
            benchRow("Ligand") { chips(LigandKind.allCases.map(\.title), sel: lab.draft.lnp.ligand.title) { t in if let v = LigandKind.allCases.first(where: { $0.title == t }) { lab.draft.lnp.ligand = v } } }
            benchRow("Ligand density") { toggleChip("High", on: lab.draft.lnp.ligandHighDensity) { lab.draft.lnp.ligandHighDensity.toggle() } }
        }
    }

    private var carBench: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Cassette diagram: Binder → Hinge → TM → Costim → CD3ζ, distinct silhouettes.
            HStack(spacing: 4) {
                cassetteBlock("scope", lab.draft.car.affinity.title, .red)
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
                cassetteBlock("ruler.fill", lab.draft.car.hinge.title, .orange)
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
                cassetteBlock("rectangle.vertical.fill", lab.draft.car.tm.title, .yellow)
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
                cassetteBlock(lab.draft.car.costim == .cd28 ? "bolt.fill" : "shield.fill", lab.draft.car.costim.title, .cyan)
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
                cassetteBlock("waveform.path", lab.draft.car.cd3.title, .purple)
            }.frame(maxWidth: .infinity)
            benchRow("Binder affinity") { chips(BinderAffinity.allCases.map(\.title), sel: lab.draft.car.affinity.title) { t in if let v = BinderAffinity.allCases.first(where: { $0.title == t }) { lab.draft.car.affinity = v } } }
            benchRow("Hinge") { chips(HingeKind.allCases.map(\.title), sel: lab.draft.car.hinge.title) { t in if let v = HingeKind.allCases.first(where: { $0.title == t }) { lab.draft.car.hinge = v } } }
            benchRow("Transmembrane") { chips(TMKind.allCases.map(\.title), sel: lab.draft.car.tm.title) { t in if let v = TMKind.allCases.first(where: { $0.title == t }) { lab.draft.car.tm = v } } }
            benchRow("Costimulatory") { chips(CostimKind.allCases.map(\.title), sel: lab.draft.car.costim.title) { t in if let v = CostimKind.allCases.first(where: { $0.title == t }) { lab.draft.car.costim = v } } }
            benchRow("CD3ζ") { chips(CD3Kind.allCases.map(\.title), sel: lab.draft.car.cd3.title) { t in if let v = CD3Kind.allCases.first(where: { $0.title == t }) { lab.draft.car.cd3 = v } } }
            benchRow("Cargo") { chips(mRNACargo.allCases.map(\.title), sel: lab.draft.car.cargo.title) { t in if let v = mRNACargo.allCases.first(where: { $0.title == t }) { lab.draft.car.cargo = v } } }
            benchRow("Path") { chips(TherapyPath.allCases.map(\.title), sel: lab.draft.car.path.title) { t in if let v = TherapyPath.allCases.first(where: { $0.title == t }) { lab.draft.car.path = v } } }
            Text(lab.draft.car.cargo.oneLiner).font(.caption).foregroundStyle(.white.opacity(0.55))
        }
    }
    private func cassetteBlock(_ icon: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(color)
            Text(label).font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).multilineTextAlignment(.center)
        }.frame(width: 62, height: 62).background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
    }

    private var traitBars: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Predicted (experiments replace with Measured)").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.5))
            trait("Delivery", lab.draft.predictedDelivery, .green)
            trait("Potency", min(1, lab.draft.predictedPotency), .cyan)
            trait("Persistence", min(1, lab.draft.predictedPersistence), .purple)
            trait("Feasibility", lab.draft.feasibilityScore / 100, .yellow)
        }
    }
    private func trait(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.75)).frame(width: 78, alignment: .leading)
            GeometryReader { g in ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(color).frame(width: g.size.width * CGFloat(min(1, max(0, value))))
            } }.frame(height: 9)
            Text("\(Int(value * 100))").font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).frame(width: 30)
        }
    }
    private func benchRow(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.45))
            content()
        }
    }
    private func chips(_ titles: [String], sel: String, onPick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) {
            ForEach(titles, id: \.self) { t in
                Button(t) { onPick(t) }.font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(t == sel ? Color(red: 0.4, green: 0.9, blue: 0.85) : Color.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(t == sel ? .black : .white)
            } } }.buttonStyle(.plain)
    }
    private func toggleChip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(label) { action() }.font(.caption.weight(.bold))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(on ? Color(red: 0.4, green: 0.9, blue: 0.85) : Color.white.opacity(0.12), in: Capsule())
            .foregroundStyle(on ? .black : .white).buttonStyle(.plain)
    }

    // MARK: Planner
    private var planner: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Study card · \(lab.selectedCandidate.name) v\(lab.selectedCandidate.version)").font(.title3.weight(.bold)).foregroundStyle(.white)
                benchRow("Experiment") { chips(ExperimentType.allCases.map(\.title), sel: lab.plan.type.title) { t in if let v = ExperimentType.allCases.first(where: { $0.title == t }) { lab.plan.type = v } } }
                HStack(spacing: 16) {
                    Image(systemName: lab.plan.type.icon).font(.title2).foregroundStyle(.cyan)
                    Text("◆ \(lab.plan.fundingCost) · ◷ \(lab.plan.weekCost) wk").font(.callout.weight(.bold)).foregroundStyle(.white)
                }
                benchRow("Dose levels (Low/Mid/High)") {
                    Stepper("\(lab.plan.doseLevels) level\(lab.plan.doseLevels > 1 ? "s" : "")", value: $lab.plan.doseLevels, in: 1...3).foregroundStyle(.white)
                }
                benchRow("Regimen") { chips(Regimen.allCases.map(\.title), sel: lab.plan.regimen.title) { t in if let v = Regimen.allCases.first(where: { $0.title == t }) { lab.plan.regimen = v } } }
                benchRow("Variables") {
                    HStack {
                        toggleChip("Steroid premed", on: lab.plan.steroidPremed) { lab.plan.steroidPremed.toggle() }
                        toggleChip("Spleen", on: lab.plan.sampleSpleen) { lab.plan.sampleSpleen.toggle() }
                        toggleChip("Lymph nodes", on: lab.plan.sampleLN) { lab.plan.sampleLN.toggle() }
                        toggleChip("Replicate ×2", on: lab.plan.replicate2) { lab.plan.replicate2.toggle() }
                    }
                }
                Text("Vehicle control auto-included. One dose = window stays Unknown — you cannot nominate on it.")
                    .font(.caption).foregroundStyle(.white.opacity(0.55))
                if lab.programFailed {
                    Label("Review: Not Ready — weeks/funding spent. Retry the program with a fresh budget.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(.orange)
                    Button("Retry program") { lab.retryProgram() }.buttonStyle(.bordered)
                }
                Button {
                    if lab.runExperiment() != nil { showAssay = true }
                } label: {
                    Label(lab.canAfford ? "Run experiment → Metal assay" : "Trim study (over budget)", systemImage: "play.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent).disabled(!lab.canAfford)
            }.padding(16)
        }
    }

    // MARK: Results
    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let r = lab.lastResult {
                    Text("Results · \(r.type.title)").font(.title3.weight(.bold)).foregroundStyle(.white)
                    // Verdict glyph row
                    HStack(spacing: 14) {
                        glyph("scope", (r.efficacyByDose.max() ?? 0) >= lab.program.efficacyBar ? .green : .orange, "Potency")
                        glyph("heart.fill", (r.crsByDose.last ?? 0) <= 2 ? .green : Color(red: 0.95, green: 0.35, blue: 0.45), "CRS G\(String(format: "%.1f", r.crsByDose.last ?? 0))")
                        glyph("clock.arrow.circlepath", r.day28Percent >= lab.program.durabilityBar ? .green : .orange, "Day-28 \(Int(r.day28Percent))%")
                        glyph("circle.grid.3x3.fill", (r.coverage.values.min() ?? 0) >= lab.program.coverageBar ? .green : .orange, "Coverage")
                    }
                    if !r.efficacyByDose.isEmpty {
                        Text("Dose–response + therapeutic window").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        doseChart(r)
                        if let w = r.windowRatio {
                            Label("Therapeutic window ×\(String(format: "%.1f", w)) (bar ×\(String(format: "%.1f", lab.program.windowBar)))", systemImage: w >= lab.program.windowBar ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.caption.weight(.bold)).foregroundStyle(w >= lab.program.windowBar ? .green : .orange)
                        } else {
                            Text("Window Unknown — run ≥2 dose levels.").font(.caption.weight(.bold)).foregroundStyle(.orange)
                        }
                    }
                    if !r.coverage.isEmpty {
                        Text("Biodistribution (% of blood)").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        ForEach(r.coverage.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in trait(k, v / 100, .cyan) }
                    }
                    // PK sparkline as two anchored points: Cmax → day-28
                    Text("PK: Cmax \(String(format: "%.1f", r.peakCAR)) → day-28 \(Int(r.day28Percent))% of peak · rebound \(Int(r.reboundPercent))%")
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                    Label(r.hypothesisHit ? "★ Hypothesis hit: \(lab.hypothesis.title)" : "✖ Hypothesis miss: \(lab.hypothesis.title)",
                          systemImage: r.hypothesisHit ? "star.fill" : "xmark.circle.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(r.hypothesisHit ? .yellow : .orange)
                    Text("Dossier updated for \(r.candidateID) v\(r.candidateVersion) · ◆\(r.fundingSpent) · ◷\(r.weeksSpent) wk")
                        .font(.caption2).foregroundStyle(.white.opacity(0.5))
                    HStack {
                        Button("Iterate on bench") { screen = .bench }.buttonStyle(.bordered)
                        Button("Compare / Nominate") { screen = .dossier }.buttonStyle(.borderedProminent)
                    }.font(.caption.weight(.bold))
                } else {
                    Text("No results yet — plan an experiment and watch the Metal assay.").font(.callout).foregroundStyle(.white.opacity(0.7))
                    Button("Go to planner") { screen = .planner }.buttonStyle(.borderedProminent)
                }
            }.padding(16)
        }
    }
    private func glyph(_ icon: String, _ color: Color, _ label: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 22)).foregroundStyle(color)
            Text(label).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.75))
        }.frame(maxWidth: .infinity).padding(.vertical, 8).background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
    }
    private func doseChart(_ r: ExperimentResult) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                // Shaded therapeutic window band
                RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.13))
                Path { p in // efficacy (rising, cyan)
                    for (i, v) in r.efficacyByDose.enumerated() {
                        let pt = CGPoint(x: g.size.width * (r.efficacyByDose.count == 1 ? 0.5 : Double(i) / Double(r.efficacyByDose.count - 1)),
                                         y: g.size.height * (1 - v / 100))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }.stroke(Color.cyan, lineWidth: 3)
                Path { p in // CRS (rose, grade 0...4 → %)
                    for (i, v) in r.crsByDose.enumerated() {
                        let pt = CGPoint(x: g.size.width * (r.crsByDose.count == 1 ? 0.5 : Double(i) / Double(r.crsByDose.count - 1)),
                                         y: g.size.height * (1 - v / 4))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }.stroke(Color(red: 0.95, green: 0.35, blue: 0.45), lineWidth: 3)
            }
        }.frame(height: 130).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Dossier / compare (up to 3)
    private var dossierCompare: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Candidate comparison (up to 3)").font(.title3.weight(.bold)).foregroundStyle(.white)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(lab.compareCandidates()) { c in candidateCard(c) }
                    }
                }
                if let v = lab.lastVerdict { verdictBanner(v) }
                Button { lab.nominate() } label: {
                    Label("Nominate \(lab.selectedCandidate.name) at Program Review", systemImage: "flag.checkered")
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                }.buttonStyle(.borderedProminent)
                nominationHints
            }.padding(16)
        }
    }
    private func candidateCard(_ c: Candidate) -> some View {
        let d = lab.dossier(for: c.id); let v = lab.verdict(for: c)
        return VStack(alignment: .leading, spacing: 6) {
            Button(c.name) { lab.select(c) }.font(.headline).foregroundStyle(c.id == lab.selectedID ? Color(red: 0.4, green: 0.9, blue: 0.85) : .white)
            trait("Efficacy", d.bestEfficacy / 100, .cyan)
            trait("Window", min(1, d.windowRatio / 4), .green)
            trait("Durability", d.durability / 60, .purple)
            trait("Coverage", d.minCoverage / 80, .orange)
            trait("Feasibility", (d.latestFeasibility?.feasibilityMeasured ?? c.feasibilityScore) / 100, .yellow)
            Text(v.missingAxes.isEmpty ? (v.failingAxes.isEmpty ? "\(v.stars)★ · \(Int(v.score))" : "Fails: \(v.failingAxes.joined(separator: ", "))")
                                       : "Needs: \(v.missingAxes.joined(separator: ", "))")
                .font(.caption2.weight(.bold)).foregroundStyle(v.nominatable ? .green : .orange)
        }.frame(width: 220).padding(12).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }
    private var nominationHints: some View {
        let v = lab.verdict(for: lab.selectedCandidate)
        return VStack(alignment: .leading, spacing: 6) {
            if !v.missingAxes.isEmpty {
                Text("Missing evidence (icons, not paragraphs):").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.5))
                HStack { ForEach(v.missingAxes, id: \.self) { axis in
                    Label(axis, systemImage: axisIcon(axis)).font(.caption.weight(.bold)).foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 5).background(Color.orange.opacity(0.15), in: Capsule())
                } }
            } else if !v.failingAxes.isEmpty {
                Text("Below the bar: \(v.failingAxes.joined(separator: ", ")) — iterate the bench and re-test.").font(.caption.weight(.bold)).foregroundStyle(.orange)
            }
            Text("Bars P\(lab.program.id): efficacy ≥\(Int(lab.program.efficacyBar))% · CRS ≤G\(Int(lab.program.crsCapGrade)) · window ≥×\(String(format: "%.1f", lab.program.windowBar)) · day-28 ≥\(Int(lab.program.durabilityBar))% · coverage ≥\(Int(lab.program.coverageBar))% · feasibility ≥\(Int(lab.program.feasibilityBar))")
                .font(.caption2).foregroundStyle(.white.opacity(0.5))
            Text("Rival: \(lab.program.rivalName) at \(Int(lab.program.rivalScore)) — nomination bars stay absolute.").font(.caption2).foregroundStyle(.white.opacity(0.45))
        }
    }
    private func axisIcon(_ axis: String) -> String {
        ["efficacy": "scope", "crs": "heart.fill", "window": "arrow.left.and.right", "durability": "clock.arrow.circlepath", "coverage": "circle.grid.3x3.fill", "feasibility": "wrench.and.screwdriver.fill"][axis] ?? "circle.dashed"
    }
    private func verdictBanner(_ v: NominationVerdict) -> some View {
        VStack(spacing: 6) {
            Text(v.stars == 3 ? "★★★" : (v.stars == 2 ? "★★" : "—")).font(.title2).foregroundStyle(.yellow)
            Text(v.title).font(.headline).foregroundStyle(v.nominatable ? .green : .orange)
            Text("Score \(Int(v.score))").font(.caption).foregroundStyle(.white.opacity(0.6))
            if v.nominatable && lab.program.id < 4 { Text("Next program unlocked. Funding & weeks refreshed.").font(.caption2).foregroundStyle(.white.opacity(0.55)) }
        }.frame(maxWidth: .infinity).padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Program Office
    private var office: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Program Office").font(.title3.weight(.bold)).foregroundStyle(.white)
                benchRow("Hypothesis — pick the bet this study tests") {
                    chips(HypothesisSlot.allCases.map(\.title), sel: lab.hypothesis.title) { t in if let v = HypothesisSlot.allCases.first(where: { $0.title == t }) { lab.hypothesis = v } }
                }
                Text("Delivery bet: a tropic, efficient LNP. Persistence bet: 4-1BB / circular holds day-28. Safety bet: tuned ζ + steroid keeps CRS ≤G2.")
                    .font(.caption).foregroundStyle(.white.opacity(0.55))
                benchRow("Career programs") {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(DiscoveryProgram.all) { p in
                            HStack {
                                Image(systemName: (lab.career.stars[String(p.id)] ?? 0) > 0 ? "checkmark.seal.fill" : (p.id == lab.program.id ? "play.circle.fill" : "lock.fill"))
                                    .foregroundStyle((lab.career.stars[String(p.id)] ?? 0) > 0 ? .green : .white.opacity(0.6))
                                Text("P\(p.id) \(p.title)").font(.caption.weight(.bold)).foregroundStyle(.white)
                                Spacer()
                                Text(String(repeating: "★", count: lab.career.stars[String(p.id)] ?? 0)).foregroundStyle(.yellow).font(.caption)
                            }
                        }
                    }
                }
                if lab.career.sandboxUnlocked {
                    toggleChip(lab.sandboxMode ? "Sandbox Lab: ON (endless, no nomination)" : "Sandbox Lab: OFF", on: lab.sandboxMode) { lab.sandboxMode.toggle() }
                } else {
                    Text("Sandbox Lab unlocks after Program 1.").font(.caption2).foregroundStyle(.white.opacity(0.45))
                }
                if !lab.career.hall.isEmpty {
                    benchRow("Hall of Candidates") { Text(lab.career.hall.joined(separator: " · ")).font(.caption).foregroundStyle(.yellow) }
                }
                Button("Lab Notebook (glossary)") { showNotebook = true }.buttonStyle(.bordered).font(.caption.weight(.bold))
            }.padding(16)
        }
    }

    // MARK: Sheets / onboarding
    private var settingsSheet: some View {
        NavigationStack {
            List {
                Section("Audio & feedback") {
                    Toggle("Mute music", isOn: appStorageBool("cart.musicMuted"))
                    Toggle("Mute sound effects", isOn: appStorageBool("cart.sfxMuted"))
                    Toggle("Haptics", isOn: appStorageBoolDefaultTrue("cart.hapticsEnabled"))
                    Toggle("Reduce motion", isOn: appStorageBool("cart.reduceMotionOverride"))
                }
                Section("Graphics") {
                    Picker("Quality", selection: appStorageInt("cart.qualityTier", 2)) {
                        Text("Low").tag(0); Text("Med").tag(1); Text("High").tag(2)
                    }.pickerStyle(.segmented)
                }
                Section("Help") {
                    Button("Replay onboarding") { showSettings = false; lab.replayOnboarding() }
                    Button("Lab Notebook") { showSettings = false; showNotebook = true }
                    Text("Controls — Touch: drag scientist, tap stations, thumb Run. Mac: WASD/arrows + E, 1–5 stations, Space in assay. Controller: stick + A in assay, campus tap mirrors it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Career") {
                    Button("Reset career", role: .destructive) { lab.resetCareer() }
                }
                Text("CAR-T 1.0.0 · Celpreso").font(.caption2).foregroundStyle(.secondary)
            }.navigationTitle("Settings")
        }
    }
    private func appStorageBool(_ key: String) -> Binding<Bool> {
        Binding(get: { UserDefaults.standard.bool(forKey: key) }, set: { UserDefaults.standard.set($0, forKey: key); lab.objectWillChange.send() })
    }
    private func appStorageBoolDefaultTrue(_ key: String) -> Binding<Bool> {
        Binding(get: { UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key) },
                set: { UserDefaults.standard.set($0, forKey: key); lab.objectWillChange.send() })
    }
    private func appStorageInt(_ key: String, _ def: Int) -> Binding<Int> {
        Binding(get: { UserDefaults.standard.object(forKey: key) as? Int ?? def }, set: { UserDefaults.standard.set($0, forKey: key); lab.objectWillChange.send() })
    }
    private var notebookSheet: some View {
        NavigationStack {
            List {
                Text("LNP: the delivery particle. Lipid mix, size, charge, ligand and PEG decide where cargo lands and how gently.")
                Text("CAR cassette: binder aims, costim (CD28 fast / 4-1BB persistent) sets stamina, CD3ζ fires.")
                Text("Therapeutic window: gap between the dose that works and the dose whose CRS storm hurts.")
                Text("TMCC kinetics: linear mRNA sparks and burns out; modified sustains; circular ramps slow and plateaus long.")
                Text("Nomination needs measured evidence on efficacy, CRS, window, durability, coverage and feasibility.")
            }.navigationTitle("Lab Notebook")
        }
    }
    private var onboardingOverlay: some View {
        let step = lab.onboardingStep ?? 0
        let copy: [(String, String)] = [
            ("Run your discovery lab", "Pick a hypothesis, design an LNP + CAR, spend funding on experiments, nominate from evidence."),
            ("Bench: two choices", "On the Bench, try Fusogenic helper + Anti-CD5 ligand — watch Delivery rise on the trait bars."),
            ("Plan one funded study", "Planner → In-vitro potency. Your first experiment is free. Run it and watch the Metal assay."),
            ("Read one clean screen", "Dose–response rising, CRS in rose, the shaded gap is your therapeutic window."),
            ("Nominate from evidence", "Five axes must be Measured, not Predicted. Missing axes show as icons — go fill them."),
        ]
        return ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(copy[step].0).font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
                Text(copy[step].1).font(.callout).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                HStack(spacing: 6) { ForEach(0..<copy.count, id: \.self) { i in
                    Capsule().fill(i == step ? Color(red: 0.4, green: 0.9, blue: 0.85) : Color.white.opacity(0.25)).frame(width: i == step ? 16 : 7, height: 6)
                } }
                HStack {
                    Button(step == copy.count - 1 ? "Start discovering" : "Continue") {
                        if step == copy.count - 1 { lab.finishOnboarding(); screen = .bench }
                        else { lab.onboardingStep = step + 1; if step == 0 { screen = .bench }; if step == 1 { screen = .planner } }
                    }.buttonStyle(.borderedProminent)
                    Button("Skip") { lab.finishOnboarding() }.foregroundStyle(.white.opacity(0.6))
                }.font(.caption.weight(.bold))
            }.padding(22).frame(maxWidth: 420).background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 20)).padding(20)
        }
    }
}
