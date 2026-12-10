import SwiftUI
import SwiftData

/// 추출하면서 보는 한 화면: 레시피 조건 · 지금/다음 단계 · 타이머. 읽기 전용.
/// 마지막 단계보다 늦은 총 추출 시간(brew.time)이 있으면 "드리퍼 제거" 행이 붙는다.
/// 추출 카드 + 위쪽 드리퍼 선택(같은 원두·서빙·변형의 ★가 둘 이상일 때). 고른 드리퍼의 카드로 바꿔 보여 준다
struct DripperBrewCard: View {
    let brew: Brew
    @State private var picked: Brew?

    var body: some View {
        let siblings = brew.bean?.dripperSiblings(of: brew) ?? [brew]
        let current = picked.flatMap { siblings.contains($0) ? $0 : nil } ?? brew
        BrewCardView(brew: current).id(current)
            .safeAreaInset(edge: .top, spacing: 0) {
                if siblings.count > 1 {
                    Picker("드리퍼", selection: Binding(get: { current }, set: { picked = $0 })) {
                        ForEach(siblings, id: \.uuid) { Text($0.method).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .accessibilityIdentifier("dripperPicker")
                    .padding(.horizontal).padding(.vertical, Theme.s8)
                    .background(Color.canvas)
                }
            }
    }
}

/// 원두 문서의 레시피 카드 — 웹 BeanViews RecipeCard와 같은 구성(2026-12-03 맞춤):
/// 드리퍼 선택 → 서빙·★/최근 기록·평점 → 조건(시간 포함) → 그라인더 → 단계 → 노트 두 줄 + 더 보기 → 타이머로 추출
struct BeanRecipeCard: View {
    let first: Brew
    @State private var picked: Brew?
    @State private var notesExpanded = false
    @State private var calibrating: Brew?   // AI 맛 보정 시트 (지금 고른 드리퍼의 레시피)
    @Environment(\.readOnly) private var readOnly   // 팀원 원두: 보정 없음

    var body: some View {
        let siblings = first.bean?.dripperSiblings(of: first) ?? [first]
        let brew = picked.flatMap { siblings.contains($0) ? $0 : nil } ?? first
        VStack(alignment: .leading, spacing: Theme.s12) {
            if siblings.count > 1 {
                Picker("드리퍼", selection: Binding(get: { brew }, set: { picked = $0 })) {
                    ForEach(siblings, id: \.uuid) { Text($0.method).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityIdentifier("recipeDripperPicker")
            }
            // 한 줄에 안 들어가면(큰 글자·좁은 화면) 두 줄로 — 2026-12-03 아이폰 17e + 아주 큰 글자에서 한 자씩 세로로 깨짐
            let serving = HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                ServingChip(brew: brew)
                Text(brew.methodVariantLabel).font(.headline)
            }
            let star = HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                Text(brew.isFavorite ? "★ 기준 레시피" : "최근 기록").font(.caption.weight(.semibold))
                    .foregroundStyle(brew.isFavorite ? Color.cherry : Color.muted)
                if brew.rating > 0 { Stars(rating: brew.rating) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.s8) { serving; star }
                VStack(alignment: .leading, spacing: Theme.s4) { serving; star }
            }
            ConditionStrip(items: brew.conditionItems)
            if !brew.grindParts.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(brew.grindParts, id: \.self) { Pill(text: $0, font: .subheadline.weight(.semibold)) }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(brew.steps.indices, id: \.self) { i in
                    Divider().overlay(Color.hairline)
                    StepRow(time: brew.steps[i].timeText, grams: brew.steps[i].grams.gramsText, note: brew.steps[i].note, state: .upcoming)
                }
                if let end = brew.endSeconds {
                    Divider().overlay(Color.hairline)
                    StepRow(time: PourStep.timeString(end), grams: "", note: "드리퍼 제거 / 추출 종료", state: .upcoming)
                }
            }
            if !brew.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(brew.notes.memoAttributed).font(.subheadline).foregroundStyle(Color.muted).lineLimit(notesExpanded ? nil : 2)
                    Button(notesExpanded ? "접기" : "더 보기") { notesExpanded.toggle() }.font(.subheadline).buttonStyle(.borderless).tint(.brand)
                }
            }
            NavigationLink { DripperBrewCard(brew: brew) } label: {
                Label("타이머로 추출", systemImage: "timer").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.cta).controlSize(.large)
            .accessibilityIdentifier(brew.isIced ? "openBrewCardIced" : "openBrewCard")
            if !readOnly {
                Button { calibrating = brew } label: {
                    Label("AI 맛 보정", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .accessibilityIdentifier("calibrate")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .sheet(item: $calibrating) { CalibrateSheet(brew: $0) }
    }
}

/// 단계 한 줄: 시각 · 누적 g · 유속 칩 + 설명. 추출 카드에선 지난 단계 ✓ · 지금 단계 초록 막대
struct StepRow: View {
    enum Status { case done, current, upcoming }
    let time: String, grams: String, note: String
    var state = Status.upcoming
    // 시각·g 칸 너비는 글자 크기를 따라 (고정 44·64면 큰 글자에서 잘림)
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 44
    @ScaledMetric(relativeTo: .title3) private var gramsWidth: CGFloat = 64

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(time).frame(width: timeWidth, alignment: .leading)
            Text(grams).font(.system(.title3, design: .rounded, weight: .bold)).frame(width: gramsWidth, alignment: .trailing)
            let s = PourStep(atSeconds: 0, grams: 0, note: note).flowSplit
            VStack(alignment: .leading, spacing: 4) {
                if let flow = s.flow { Pill(text: flow) }
                if !s.rest.isEmpty { Text(s.rest) }
            }
            Spacer(minLength: 0)
            if state == .done { Image(systemName: "checkmark") }
        }
        .font(.system(.body, design: .rounded)).monospacedDigit()
        .foregroundStyle(state == .done ? Color.muted : state == .current ? Color.brand : Color.ink)
        .padding(.vertical, 10).padding(.leading, 12)
        .overlay(alignment: .leading) {
            if state == .current { RoundedRectangle(cornerRadius: 1.5).fill(Color.brand).frame(width: 3) }
        }
    }
}

struct BrewCardView: View {
    let brew: Brew
    @State private var timer = BrewTimer()
    @State private var notesExpanded = false
    @State private var finishing = false
    @State private var confirmingReset = false
    @Environment(\.readOnly) private var readOnly   // 팀원 원두: 타이머만, 기록하기 없음

    @State private var cupML: Int?            // nil = 레시피 그대로
    @State private var iceFill = IceFill.full
    @State private var strength = Strength.normal

    /// 컵(양)과 농도를 적용한 사본을 본다 (타이머·단계표·기록 생성이 전부 이걸 읽는다). 컵은 비율 유지, 농도는 원두만 조정
    private var plan: Brew {
        let sized = cupML.map { brew.scaled(toTotal: Double($0) * (brew.isIced ? iceFill.factor : 1)) } ?? brew
        return strength == .normal ? sized : sized.withDose(factor: strength.factor, variant: strength.variant)
    }
    private var steps: [PourStep] { plan.steps }
    private var endSeconds: Int? { brew.endSeconds }
    /// 단계 시작 시각 + 종료 시각. 인덱스 steps.count = 종료 행
    private var times: [Int] { steps.map(\.atSeconds) + (endSeconds.map { [$0] } ?? []) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: !timer.isRunning)) { context in
            let elapsed = timer.elapsed(at: context.date)
            let phase = timer.started ? times.lastIndex { Double($0) <= elapsed } : nil
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    cupPicker
                    nowPanel(elapsed: elapsed, phase: phase)
                    stepList(phase: phase)
                    notes
                }
                .padding()
            }
            .background(Color.canvas)
            .sensoryFeedback(trigger: phase) { _, new in
                new == steps.count && endSeconds != nil ? .success : .impact
            }
        }
        .navigationTitle("추출 카드")
        .toolbarTitleDisplayMode(.inline)
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .safeAreaBar(edge: .bottom) {
            HStack {
                if !timer.started {
                    wide("타이머 시작", id: "startTimer") { start() }.buttonStyle(.glassProminent).tint(.cta)
                } else {
                    if timer.isRunning {
                        wide("일시정지", id: "pauseTimer") { timer.pause() }.buttonStyle(.glassProminent).tint(.cta)
                    } else {
                        wide("계속", id: "resumeTimer") { start() }.buttonStyle(.glassProminent).tint(.cta)
                    }
                    wide("초기화", id: "resetTimer") { confirmingReset = true }.buttonStyle(.glass)
                        .confirmationDialog("타이머를 0:00으로 되돌릴까요?", isPresented: $confirmingReset, titleVisibility: .visible) {
                            Button("초기화", role: .destructive) { reset() }
                        } message: {
                            Text("지금까지 측정한 시간은 저장되지 않습니다. 기록을 남기려면 '기록하기'를 누르세요.")
                        }
                    if !readOnly { wide("기록하기", id: "finishBrew") { finish() }.buttonStyle(.glass) }
                }
            }
            .controlSize(.large)
            .padding()
            #if os(macOS)
            .frame(maxWidth: 560)   // 넓은 창에서 버튼이 끝까지 늘어나지 않게
            #endif
        }
        .sheet(isPresented: $finishing) {
            if let bean = brew.bean {
                BrewFormView(bean: bean, template: plan, measuredTime: PourStep.timeString(Int(timer.elapsed(at: .now))))
            }
        }
        .onDisappear { keepScreenAwake(false) }
    }

    // MARK: 섹션

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(brew.bean?.name ?? "").font(.title2.bold()).foregroundStyle(Color.ink)
                if brew.isFavorite { Pill(text: "★ 기준 레시피", fill: Color.cherry.opacity(0.18)) }
                ServingChip(brew: brew)
                if !plan.variant.isEmpty { Pill(text: plan.variant) }
            }
            let origin = [brew.method, brew.bean?.countryText ?? "", brew.bean?.roastLevel ?? ""].filter { !$0.isEmpty }
            Text(origin.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.muted)
            ConditionStrip(items: plan.conditionItems)
            if !plan.grindParts.isEmpty {   // 그라인더마다 칩 하나 — 점으로만 이어 붙이면 어디서 끊기는지 안 보인다
                FlowLayout(spacing: 6) {
                    ForEach(plan.grindParts, id: \.self) { Pill(text: $0, font: .subheadline.weight(.semibold)) }
                }
            }
        }
    }

    /// 컵 용량 + 얼음 정도 → 원두·물·얼음·단계 g를 비율 그대로 곱한다. 타이머가 돌기 시작하면 잠근다.
    private var cupPicker: some View {
        VStack(alignment: .leading, spacing: Theme.s8) {
            Picker("컵", selection: $cupML) {
                Text("레시피").tag(Int?.none)
                ForEach(BrewCardView.cupPresets, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("cupPicker")
            if cupML != nil, brew.isIced {
                Picker("얼음", selection: $iceFill) {
                    ForEach(IceFill.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("iceFillPicker")
            }
            // 농도: 원두만 바꾼다 (연하게 ×0.75 = GPT '연하게' 버전과 같은 규칙). 기록하기를 누르면 변형 이름이 붙어 별도 ★로 남는다
            Picker("농도", selection: $strength) {
                ForEach(Strength.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("strengthPicker")
            if strength != .normal, let dose = plan.doseGrams {
                let ratio = [plan.ratioText, plan.isIced ? plan.finalRatioText.map { "최종 " + $0 } : nil].compactMap { $0 }.joined(separator: " · ")
                Text("원두 \(dose.gramsText) → \(ratio). 물·얼음·분쇄·온도는 그대로 — \(strength == .light ? "떫으면 한 눈금 굵게" : "텁텁하면 한 눈금 가늘게")")
                    .font(.caption).foregroundStyle(Color.muted)
            }
            if cupML != nil, brew.totalGrams == nil {
                Text(brew.isIced ? "이 레시피엔 얼음 g가 없어 컵 계산을 못 합니다 — 기록을 편집해 얼음 g를 넣으세요"
                                 : "물 양이 없는 레시피는 컵 계산을 못 합니다")
                    .font(.caption).foregroundStyle(Color.cherry)
            } else if let cupML {
                let dose = plan.doseGrams ?? 0
                Text("\(cupML)ml → 음료 \((plan.totalGrams ?? 0).gramsText) · 원두 \(dose.gramsText)")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Color.muted)
                if dose > brew.doseCap {
                    Text(brew.method == "칼리타 101" ? "칼리타 101은 18g 넘기면 수위가 필터 위로 올라옵니다 — 두 번 나눠 내리거나 102를 쓰세요"
                         : brew.method.contains("스위치") ? "스위치는 25g 넘기면 침지할 물이 드리퍼를 넘칩니다 — 두 번 나눠 내리세요"
                         : "\(brew.method)는 30g 넘기면 드로우다운이 늘어집니다 — 두 번 나눠 내리세요")
                        .font(.caption).foregroundStyle(Color.cherry)
                } else if brew.isIced, iceFill == .full {
                    Text("얼음이 가득이면 예상보다 더 녹습니다 — 얼음 5:5(진하게) 레시피가 맞습니다").font(.caption).foregroundStyle(Color.muted)
                }
            }
        }
        .disabled(timer.started)
    }

    /// 자주 쓰는 컵 (ml). 직접 입력은 필요해지면 추가
    static let cupPresets = [355, 473, 591]

    /// "지금" 패널: 카드 + 왼쪽 3pt brand 바
    private func nowPanel(elapsed: TimeInterval, phase: Int?) -> some View {
        nowContent(elapsed: elapsed, phase: phase)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.brand).frame(width: 3).padding(.vertical, Theme.s12).padding(.leading, 6)
            }
    }

    @ViewBuilder
    private func nowContent(elapsed: TimeInterval, phase: Int?) -> some View {
        if !timer.started {
            Text("타이머를 시작하면 단계가 순서대로 안내됩니다").foregroundStyle(Color.muted)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(PourStep.timeString(Int(elapsed)))
                    .font(.system(size: 56, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink)
                    .accessibilityIdentifier("elapsedTime")
                if let phase {
                    Text(phase < steps.count ? "지금 · \(phase + 1)차 푸어 → \(target(phase))" : "지금 · 드리퍼 제거 · 추출 종료")
                        .font(.title3.weight(.semibold)).foregroundStyle(Color.brand)
                    if phase < steps.count, !steps[phase].note.isEmpty {
                        let s = steps[phase].flowSplit
                        HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                            if let flow = s.flow { Pill(text: flow, fill: .brand, foreground: .white, font: .title3.weight(.bold)) }
                            Text(s.rest).foregroundStyle(Color.muted)
                        }
                    }
                } else {
                    Text("지금 · 대기").font(.title3.weight(.semibold)).foregroundStyle(Color.brand)
                }
                let next = (phase ?? -1) + 1
                if next < times.count {
                    let wait = max(0, Int((Double(times[next]) - elapsed).rounded(.up)))
                    let start = Double(phase.map { times[$0] } ?? 0), end = Double(times[next])
                    let progress = end > start ? min(1, max(0, (elapsed - start) / (end - start))) : 1
                    // 다음 단계: 남은 초가 가장 큰 숫자, 그 아래 목표와 메모. 진행 바는 지금 단계가 얼마나 지났는지
                    HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                        Text("\(wait)").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(wait <= 5 ? Color.cherry : Color.ink)
                            .contentTransition(.numericText(countsDown: true)).animation(.default, value: wait)
                        Text("초 후 · \(PourStep.timeString(times[next])) → \(target(next))").font(.subheadline).foregroundStyle(Color.ink)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("다음 \(PourStep.timeString(times[next])) \(target(next)) \(wait)초 후")
                    if next < steps.count, !steps[next].note.isEmpty {
                        Text(steps[next].note).font(.subheadline).foregroundStyle(Color.muted)
                    }
                    ProgressView(value: progress).tint(.brand).padding(.top, Theme.s4)
                        .accessibilityHidden(true)
                }
            }
            .font(.system(.body, design: .rounded)).monospacedDigit()
        }
    }

    /// 단계 i의 목표: "120g", 종료 행이면 "추출 종료"
    private func target(_ i: Int) -> String { i < steps.count ? steps[i].grams.gramsText : "추출 종료" }

    private func stepList(phase: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(steps.indices, id: \.self) { i in
                StepRow(time: steps[i].timeText, grams: steps[i].grams.gramsText, note: steps[i].note, state: state(i, phase))
            }
            if let endSeconds {
                StepRow(time: PourStep.timeString(endSeconds), grams: "", note: "드리퍼 제거 / 추출 종료", state: state(steps.count, phase))
            }
        }
    }

    private func state(_ i: Int, _ phase: Int?) -> StepRow.Status {
        guard let phase else { return .upcoming }
        return i < phase ? .done : i == phase ? .current : .upcoming
    }

    @ViewBuilder
    private var notes: some View {
        if !brew.notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(brew.notes.memoAttributed).lineLimit(notesExpanded ? nil : 2).foregroundStyle(Color.muted)
                Button(notesExpanded ? "접기" : "더 보기") { notesExpanded.toggle() }.font(.subheadline).tint(.brand)
            }
        }
    }

    // MARK: 동작

    private func wide(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }.accessibilityIdentifier(id)
    }

    private func start() {
        timer.start()
        keepScreenAwake(true)
    }

    /// 저장 없이 멈추고 0:00으로. 다시 '타이머 시작' 상태가 된다.
    private func reset() {
        timer.reset()
        keepScreenAwake(false)
    }

    /// 타이머를 멈추고 이 레시피로 새 기록(실측 시간 채움)을 연다. 원두가 없으면 멈추기만.
    private func finish() {
        timer.pause()
        keepScreenAwake(false)
        finishing = brew.bean != nil
    }
}

/// 농도 프리셋: 원두량 배율. 연하게 0.75 (20g→15g, 1:9→1:12), 진하게 1.2 (20g→24g)
enum Strength: CaseIterable {
    case normal, light, strong
    var label: String { switch self { case .normal: "기본"; case .light: "연하게"; case .strong: "진하게" } }
    var factor: Double { switch self { case .normal: 1; case .light: 0.75; case .strong: 1.2 } }
    var variant: String { switch self { case .normal: ""; case .light: "연하게"; case .strong: "진하게" } }
}

/// 컵에 얼음을 얼마나 채우는지 → 실제 음료가 차지하는 비율. 얼음 가득이면 액체는 컵의 60%쯤이다.
enum IceFill: CaseIterable {
    case recipeOnly, some, full
    var label: String { switch self { case .recipeOnly: "레시피 얼음만"; case .some: "보통"; case .full: "가득" } }
    var factor: Double { switch self { case .recipeOnly: 1.0; case .some: 0.75; case .full: 0.6 } }
}

/// 스톱워치. 경과 시간을 시각으로 계산하므로 탭 전환·백그라운드에도 어긋나지 않는다.
@Observable final class BrewTimer {
    private(set) var startDate: Date?
    private(set) var accumulated: TimeInterval = 0
    private(set) var started = false
    var isRunning: Bool { startDate != nil }

    func elapsed(at now: Date) -> TimeInterval {
        accumulated + (startDate.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
    func start() { started = true; startDate = .now }
    func pause() { accumulated = elapsed(at: .now); startDate = nil }
    func reset() { startDate = nil; accumulated = 0; started = false }
}

/// 추출 조건을 "라벨 위 · 값 아래" 셀로 늘어놓는다 — 점으로 이어 붙인 한 줄보다 어느 숫자가 무엇인지 바로 읽힌다. 좁으면 줄바꿈
/// 조건 셀(원두·물·얼음·온도·비율·최종·시간). 한 줄에 다 들어가면 한 줄, 아니면 열이 맞는 표(4·3·2열).
/// 줄 수를 먼저 정하고 열을 고르게 나눈다(7개 → 4+3, 5개 → 3+2) — 흘려 넣으면 "시간"만 홀로 둘째 줄에 떨어졌다(2026-12-03 아이폰 화면)
struct ConditionStrip: View {
    let items: [(label: String, value: String)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) { cells(items) }
            grid(maxColumns: 4)
            grid(maxColumns: 3)
            grid(maxColumns: 2)
        }
    }

    /// n개를 최대 k열로: 줄 수 = ⌈n/k⌉, 열 = ⌈n/줄 수⌉
    static func balanced(count n: Int, maxColumns k: Int) -> (rows: Int, columns: Int) {
        guard n > 0, k > 0 else { return (0, 0) }
        let rows = (n + k - 1) / k
        return (rows, (n + rows - 1) / rows)
    }

    private func grid(maxColumns k: Int) -> some View {
        let (rows, cols) = Self.balanced(count: items.count, maxColumns: k)
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: Theme.s8) {
            ForEach(0..<rows, id: \.self) { r in
                GridRow { cells(Array(items[(r * cols)..<min((r + 1) * cols, items.count)])) }
            }
        }
    }

    @ViewBuilder private func cells(_ items: [(label: String, value: String)]) -> some View {
        ForEach(items, id: \.label) { item in
            VStack(alignment: .leading, spacing: 1) {
                Text(item.label).font(.caption2).foregroundStyle(Color.muted)
                Text(item.value).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(Color.ink)
            }
        }
    }
}

/// HOT(앰버) / ICED(틸) 캡슐 태그
struct ServingChip: View {
    let brew: Brew

    var body: some View {
        Pill(text: brew.servingLabel, fill: (brew.isIced ? Color.iced : Color.hot).opacity(0.25))
    }
}

extension Brew {
    /// 마지막 단계보다 늦은 총 추출 시간이면 그 초 — "드리퍼 제거 / 추출 종료" 행 (추출 카드·원두 문서 레시피 카드 공용)
    var endSeconds: Int? {
        guard let end = PourStep.seconds(from: time), end > (steps.last?.atSeconds ?? -1) else { return nil }
        return end
    }
    /// 목록 행용 한 줄: "15g · 240g · 92℃ · 코만단테 24클릭 · 1:16" (없는 항목은 생략). ICED는 " · 얼음 120g · 최종 1:15"가 붙는다
    var conditionLine: String { line(includeGrind: true) }
    /// 레시피 카드용 (라벨, 값) 셀. 없는 항목은 빠진다: 원두 · 물 · 얼음 · 온도 · 비율 · 최종 · 시간
    var conditionItems: [(label: String, value: String)] {
        var items: [(label: String, value: String)] = []
        if let d = doseGrams { items.append(("원두", d.gramsText)) }
        if let w = waterGrams { items.append(("물", w.gramsText)) }
        if isIced, let i = iceGrams { items.append(("얼음", i.gramsText)) }
        if let t = waterTempC { items.append(("온도", "\(t)℃")) }
        if let r = ratioText { items.append(("비율", r)) }
        if isIced, let f = finalRatioText { items.append(("최종", f)) }
        if !time.isEmpty { items.append(("시간", time)) }   // 웹 레시피 카드와 같게
        return items
    }
    /// "타임모어 C3S 14클릭 · S5 PRO 4.0 · 코만단테 C40 22클릭" → 그라인더별 조각 (칩 하나씩)
    var grindParts: [String] {
        grind.split(separator: "·").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func line(includeGrind: Bool) -> String {
        var parts: [String?] = [doseGrams?.gramsText, waterGrams?.gramsText, waterTempC.map { "\($0)℃" },
                                includeGrind && !grind.isEmpty ? grind : nil, ratioText]
        if isIced { parts += [iceGrams.map { "얼음 " + $0.gramsText }, finalRatioText.map { "최종 " + $0 }] }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

extension Bean {
    /// "🇪🇹 에티오피아" (국기가 없으면 이름만)
    var countryText: String {
        let flag = BeanOptions.option(named: country, in: BeanOptions.countries)?.emoji ?? ""
        return flag.isEmpty ? country : "\(flag) \(country)"
    }
}

extension Double {
    /// 240 → "240g", 12.5 → "12.5g"
    var gramsText: String { formatted(.number.precision(.fractionLength(0...1))) + "g" }
}
