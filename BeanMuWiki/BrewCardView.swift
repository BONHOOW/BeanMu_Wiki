import SwiftUI
import SwiftData

/// 추출하면서 보는 한 화면: 레시피 조건 · 지금/다음 단계 · 타이머. 읽기 전용.
/// 마지막 단계보다 늦은 총 추출 시간(brew.time)이 있으면 "드리퍼 제거" 행이 붙는다.
/// 추출 카드 + 위쪽 드리퍼 선택(같은 원두·서빙·변형의 ★가 둘 이상일 때). 고른 드리퍼의 카드로 바꿔 보여 준다
struct DripperBrewCard: View {
    let brew: Brew
    @State private var picked: Brew?
    @State private var portion: Portion      // 여기 둔다: 드리퍼를 바꿔도 적어 둔 용량·원두가 남게
    @State private var timer = BrewTimer()   // 여기 둔다: 드리퍼를 바꾸면 카드가 새로 만들어져(.id) 카드 안 타이머가 말없이 0:00이 됐다

    /// portion = 원두 문서 카드에서 적어 둔 용량·원두·농도를 이어받는다
    init(brew: Brew, portion: Portion = Portion()) {
        self.brew = brew
        _portion = State(initialValue: portion)
    }

    var body: some View {
        let siblings = brew.bean?.dripperSiblings(of: brew) ?? [brew]
        let current = picked.flatMap { siblings.contains($0) ? $0 : nil } ?? brew
        BrewCardView(brew: current, timer: timer, portion: $portion).id(current)
            .safeAreaInset(edge: .top, spacing: 0) {
                if siblings.count > 1, !timer.started {   // 추출 중엔 숨김 — 재는 도중 레시피가 바뀌면 단계가 안 맞는다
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
/// 드리퍼 선택 → 서빙·★/최근 기록·평점 → 조건(시간 포함) → 그라인더 → 용량·원두·농도 → 단계 → 노트 두 줄 + 더 보기 → 타이머로 추출
struct BeanRecipeCard: View {
    let first: Brew
    var showsServing = false   // 위에 ICED/HOT 탭이 없을 때(서빙이 하나뿐)만 카드에 서빙 칩
    @State private var picked: Brew?
    @State private var notesExpanded = false
    @State private var portion = Portion()
    @State private var calibrating: Brew?   // AI 맛 보정 시트 (지금 고른 드리퍼의 레시피)
    @State private var logging: Brew?   // 기록하기 — 용량·농도를 바꾼 양(plan)으로 새 기록
    @State private var editing: Brew?   // 레시피 편집 — 원래 레시피(brew). plan은 같은 uuid의 사본이라 넘기면 안 된다
    @Environment(\.readOnly) private var readOnly   // 팀원 원두: 보정·기록·편집 없음

    var body: some View {
        let siblings = first.bean?.dripperSiblings(of: first) ?? [first]
        let brew = picked.flatMap { siblings.contains($0) ? $0 : nil } ?? first
        let plan = portion.applied(to: brew)   // 보이는 양만. 평점·노트·보정은 원래 레시피(brew)로
        VStack(alignment: .leading, spacing: Theme.s12) {
            if siblings.count > 1 {
                Picker("드리퍼", selection: Binding(get: { brew }, set: { picked = $0 })) {
                    ForEach(siblings, id: \.uuid) { Text($0.method).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityIdentifier("recipeDripperPicker")
            }
            // 한 줄에 안 들어가면(큰 글자·좁은 화면) 두 줄로 — 2026-12-03 아이폰 17e + 아주 큰 글자에서 한 자씩 세로로 깨짐
            // 서빙은 위 ICED/HOT 탭이, 드리퍼는 위 세그먼트가 이미 말한다 → 겹치는 것만 뺀다. 변형(연하게)은 카드마다 달라 남김
            let title = siblings.count > 1 ? brew.variant : brew.methodVariantLabel
            let serving = HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                if showsServing { ServingChip(brew: brew) }
                if !title.isEmpty { Text(title).font(.headline) }
            }
            let star = HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                // cherry는 글자색 금지(4.4:1) — ★만 cherry
                if brew.isFavorite {
                    Text("\(Text("★").foregroundStyle(Color.cherry)) 기준 레시피").foregroundStyle(Color.ink)
                } else {
                    Text("최근 기록").foregroundStyle(Color.muted)
                }
                if brew.rating > 0 { Stars(rating: brew.rating) }
            }
            .font(.caption.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.s8) { serving; star }
                VStack(alignment: .leading, spacing: Theme.s4) { serving; star }
            }
            ConditionStrip(items: plan.conditionItems)
            if !brew.grindParts.isEmpty { GrindChips(parts: brew.grindParts) }
            PortionPicker(brew: brew, plan: plan, portion: $portion)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(plan.steps.indices, id: \.self) { i in
                    Divider().overlay(Color.hairline)
                    StepRow(time: plan.steps[i].timeText, grams: plan.steps[i].grams.gramsText, note: plan.steps[i].note, state: .upcoming)
                }
                if !brew.steps.isEmpty, let end = brew.endSeconds {   // 단계 없는 레시피에 종료 행만 덩그러니 남지 않게
                    Divider().overlay(Color.hairline)
                    StepRow(time: PourStep.timeString(end), grams: "", note: "드리퍼 제거 / 추출 종료", state: .upcoming)
                }
            }
            if !brew.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !portion.isOriginal { PortionPicker.notesHint }
                    Text(brew.notes.memoAttributed).font(.subheadline).foregroundStyle(Color.muted).lineLimit(notesExpanded ? nil : 2)
                    Button(notesExpanded ? "접기" : "더 보기") { notesExpanded.toggle() }.font(.subheadline).buttonStyle(.borderless).tint(.brand)
                }
            }
            NavigationLink { DripperBrewCard(brew: brew, portion: portion) } label: {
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
                HStack(spacing: Theme.s8) {
                    Button { logging = plan } label: { Text("기록하기").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("logBrew")
                    Button { editing = brew } label: { Text(brew.isFavorite ? "레시피 편집" : "이 기록 편집").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("editRecipe")
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .sheet(item: $calibrating) { CalibrateSheet(brew: $0) }
        .sheet(item: $logging) { plan in if let bean = first.bean { BrewFormView(bean: bean, template: plan) } }
        .sheet(item: $editing) { BrewFormView(brew: $0) }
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
    let timer: BrewTimer   // DripperBrewCard가 가진다(드리퍼를 바꿔도 측정 유지)
    @Binding var portion: Portion
    @State private var notesExpanded = false
    @State private var finishing = false
    @State private var confirmingReset = false
    @State private var confirmingLeave = false
    @State private var scroll = ScrollPosition(edge: .top)
    @Environment(\.readOnly) private var readOnly   // 팀원 원두: 타이머만, 기록하기 없음
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented   // 밀어 넣어진 화면(뒤로가 있음). Mac 레시피 상세 열 첫 화면은 false
    // 큰 숫자도 글자 크기를 따라 — 목표 g > 남은 초 > 경과 순서가 큰 글자에서도 유지되게
    @ScaledMetric(relativeTo: .largeTitle) private var targetSize: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var waitSize: CGFloat = 34

    /// 용량·원두·농도를 적용한 사본을 본다 (타이머·단계표·기록 생성이 전부 이걸 읽는다)
    private var plan: Brew { portion.applied(to: brew) }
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
                    // 추출 중엔 조건·용량·농도를 한 줄로 접고 '지금' 패널을 맨 위로 — 주전자 앞에서 볼 건 다음 목표뿐
                    if timer.started {
                        summary
                    } else {
                        header
                        PortionPicker(brew: brew, plan: plan, portion: $portion, showsCups: true)
                    }
                    nowPanel(elapsed: elapsed, phase: phase)
                    stepList(phase: phase)
                    notes
                }
                .padding()
            }
            .scrollPosition($scroll)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.canvas)
            .sensoryFeedback(trigger: phase) { _, new in
                new == steps.count && endSeconds != nil ? .success : .impact
            }
        }
        .onChange(of: timer.started) { _, on in if on { scroll.scrollTo(edge: .top) } }   // 단계표까지 내려 둔 채 시작해도 패널이 보이게
        .navigationTitle("추출 카드")
        .toolbarTitleDisplayMode(.inline)
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        // 재는 중 뒤로·가장자리 스와이프는 측정을 말없이 버렸다 → 뒤로를 숨기고(스와이프도 막힘) 물어보는 버튼으로
        .navigationBarBackButtonHidden(timer.started && isPresented)
        .toolbar {
            if timer.started && isPresented {
                ToolbarItem(placement: .navigation) {
                    Button("나가기", systemImage: "chevron.backward") { confirmingLeave = true }
                        .accessibilityIdentifier("leaveBrew")
                        .confirmationDialog("추출 중이에요. 나갈까요?", isPresented: $confirmingLeave, titleVisibility: .visible) {
                            if !readOnly { Button("기록하기") { finish() } }
                            Button("기록하지 않고 나가기", role: .destructive) { reset(); dismiss() }
                            Button("취소", role: .cancel) {}
                        } message: {
                            Text("기록하지 않고 나가면 지금까지 측정한 시간이 사라집니다.")
                        }
                }
            }
        }
        #if DEBUG
        .task { if CommandLine.arguments.contains("-debugStartTimer"), !timer.started { start() } }   // 스크린샷용: 추출 중 화면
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
                // 저장하면 측정은 기록에 남았으니 타이머를 처음으로 — 그대로 두면 나갈 때 또 '기록하기'를 묻고 두 번 기록될 수 있다
                BrewFormView(bean: bean, template: plan, measuredTime: PourStep.timeString(Int(timer.elapsed(at: .now)))) { reset() }
            }
        }
        .onDisappear { keepScreenAwake(false) }
    }

    // MARK: 섹션

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 이름 옆에 안 들어가면(긴 이름·큰 글자) 배지를 아랫줄로 — AX5에서 이름이 한두 자씩 세로로 깨졌다
            let name = Text(brew.bean?.name ?? "").font(.title2.bold()).foregroundStyle(Color.ink)
            let badges = Group {
                if brew.isFavorite { Pill(text: "★ 기준 레시피", fill: Color.cherry.opacity(0.18)) }
                ServingChip(brew: brew)
                if !plan.variant.isEmpty { Pill(text: plan.variant) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { name; badges }
                VStack(alignment: .leading, spacing: Theme.s4) { name; FlowLayout(spacing: 6) { badges } }
            }
            let origin = [brew.method, brew.bean?.countryText ?? "", brew.bean?.roastLevel ?? ""].filter { !$0.isEmpty }
            Text(origin.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.muted)
            ConditionStrip(items: plan.conditionItems)
            if !plan.grindParts.isEmpty { GrindChips(parts: plan.grindParts) }   // 그라인더마다 칩 하나 — 점으로만 이어 붙이면 어디서 끊기는지 안 보인다
        }
    }

    /// 추출 중 맨 위 한 줄: 원두 · 드리퍼 · 컵 · 원두 g · 비율 · 온도. 분쇄는 이미 끝난 일이라 뺀다
    private var summary: some View {
        let parts = [brew.bean?.name, plan.methodVariantLabel, portion.mlValue.map { "\($0.formatted(.number.grouping(.never)))ml" }, plan.doseGrams.map { "원두 " + $0.gramsText }, plan.ratioText, plan.waterTempC.map { "\($0)℃" }]
        return Text(parts.compactMap { $0 }.joined(separator: " · "))
            .font(.subheadline).monospacedDigit().foregroundStyle(Color.muted).lineLimit(2)
    }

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
            // 크기 순서 = 읽는 순서: 지금(아직 안 왔으면 다음) 푸어의 저울 목표 g → 다음까지 남은 초 → 경과 시간
            VStack(alignment: .leading, spacing: 8) {
                let pour = phase ?? 0   // 첫 단계가 0:00보다 늦으면 그 단계를 미리 보여 준다
                if pour < steps.count {
                    Text("\(phase == nil ? "다음" : "지금") · \(pour + 1)차 푸어").font(.headline).foregroundStyle(Color.brand)
                    Text(target(pour))
                        .font(.system(size: targetSize, weight: .bold, design: .rounded)).foregroundStyle(Color.ink)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("저울 목표 \(target(pour))")
                    if phase != nil, !steps[pour].note.isEmpty {
                        let s = steps[pour].flowSplit
                        HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                            if let flow = s.flow { Pill(text: flow, fill: .cta, foreground: .white, font: .title3.weight(.bold)) }   // brand(다크 #6DBB84)에 흰 글자는 대비 부족
                            Text(s.rest).foregroundStyle(Color.muted)
                        }
                    }
                } else if phase != nil {
                    Text("지금").font(.headline).foregroundStyle(Color.brand)
                    Text("드리퍼 제거 · 추출 종료").font(.title.bold()).foregroundStyle(Color.ink)
                } else {
                    Text("지금 · 대기").font(.headline).foregroundStyle(Color.brand)
                }
                let next = (phase ?? -1) + 1
                if next < times.count {
                    let wait = max(0, Int((Double(times[next]) - elapsed).rounded(.up)))
                    let start = Double(phase.map { times[$0] } ?? 0), end = Double(times[next])
                    let progress = end > start ? min(1, max(0, (elapsed - start) / (end - start))) : 1
                    // 다음 단계: 남은 초, 그 옆에 시각과 목표, 아래 메모. 진행 바는 지금 단계가 얼마나 지났는지
                    HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                        Text("\(wait)").font(.system(size: waitSize, weight: .bold, design: .rounded)).foregroundStyle(wait <= 5 ? Color.cherry : Color.ink)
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
                HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                    Text("경과").font(.subheadline).foregroundStyle(Color.muted)
                    Text(PourStep.timeString(Int(elapsed)))
                        .font(.title2.weight(.semibold)).foregroundStyle(Color.ink)
                        .accessibilityIdentifier("elapsedTime")
                }
                .padding(.top, Theme.s4)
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
            if !steps.isEmpty, let endSeconds {   // 단계 없는 레시피는 종료 행만 덩그러니 → 숨김 (타이머의 종료 카운트다운은 그대로)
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
                if !portion.isOriginal { PortionPicker.notesHint }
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

/// 용량·원두 입력 + 농도 — 원두 문서 카드와 추출 카드가 같이 쓴다(웹 BeanViews PortionPicker와 같은 구성).
/// 12-03에 레시피를 원두 문서에 펼치면서 컵·농도가 '타이머로 추출' 뒤로 숨어 "사라졌네"가 됐다 → 레시피가 보이는 곳마다 둔다
struct PortionPicker: View {
    let brew: Brew, plan: Brew   // 원래 레시피, 적용한 사본
    @Binding var portion: Portion
    var showsCups = false        // 추출 카드만: 컵 프리셋과 얼음 정도
    private enum Field { case ml, dose }
    @FocusState private var focus: Field?
    /// 입력 칸은 평소 접어 둔다(사용자 요청 2026-12-16 "기본적으론 가려져있고 버튼 누르면 나오게"). 농도는 늘 보임
    @State private var open = false

    /// 자주 쓰는 컵 (ml)
    static let cups = ["355", "473", "591"]
    static var notesHint: some View {
        Text("노트에 적힌 g은 원래 레시피 기준이에요").font(.caption).foregroundStyle(Color.muted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s8) {
            Button(open ? "입력 칸 접기" : "용량·원두 직접 입력") { open.toggle(); focus = nil }
                .font(.subheadline).buttonStyle(.borderless).foregroundStyle(Color.brand)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .accessibilityIdentifier("portionToggle")
            if open { HStack(alignment: .bottom, spacing: Theme.s8) {
                // 직접 적은 용량은 완성 음료 양 — 컵에서 얼음을 빼는 계산은 컵 프리셋에서만
                input("용량", unit: "ml", text: Binding(get: { portion.ml }, set: { if $0 != portion.ml { portion.ml = $0; portion.ice = .recipeOnly } }),
                      prompt: plan.totalGrams, field: .ml, id: "mlField")
                input("원두", unit: "g", text: $portion.dose, prompt: plan.doseGrams, field: .dose, id: "portionDoseField")
                #if os(iOS)
                // 숫자 키패드엔 닫는 키가 없다. 키보드 툴바에 두면 iOS 26+에서 떠 있는 버튼이 원두 칸을 덮어 눌리지 않았다 → 칸 옆에
                if focus != nil {
                    Button("완료") { focus = nil }.buttonStyle(.borderless).foregroundStyle(Color.brand).frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("portionDone")
                }
                #endif
            } }
            if showsCups {
                labeled("컵") {
                    Picker("컵", selection: Binding(get: { portion.ml }, set: { pick(cup: $0) })) {
                        Text("그대로").tag("")
                        ForEach(Self.cups, id: \.self) { Text("\($0)ml").tag($0) }
                        if !portion.ml.isEmpty, !Self.cups.contains(portion.ml) { Text("직접").tag(portion.ml) }
                    }
                    .accessibilityIdentifier("cupPicker")
                }
                if portion.mlValue != nil, brew.isIced {
                    labeled("얼음") {
                        Picker("얼음", selection: $portion.ice) {
                            ForEach(IceFill.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .accessibilityIdentifier("iceFillPicker")
                    }
                }
            }
            // 기록하기를 누르면 변형 이름(연하게·진하게)이 붙어 별도 기록으로 남는다
            labeled("농도") {
                Picker("농도", selection: portion.fixesRatio ? .constant(.normal) : $portion.strength) {
                    ForEach(Strength.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .disabled(portion.fixesRatio)
                .accessibilityIdentifier("strengthPicker")
            }
            captions
            if !portion.isOriginal {
                Button("레시피대로 되돌리기") { portion = Portion(); focus = nil }
                    .font(.subheadline).buttonStyle(.borderless).foregroundStyle(Color.brand)   // 원두 문서의 ink 글자색이 tint를 덮는다
                    .accessibilityIdentifier("resetPortion")
            }
        }
        // 원두 문서에서 적은 값을 들고 온 추출 카드는 펼쳐서 — 왜 양이 다른지 보이게(컵 프리셋은 피커가 보여 준다)
        .onAppear { if !portion.dose.isEmpty || !(portion.ml.isEmpty || Self.cups.contains(portion.ml)) { open = true } }
    }

    /// 컵을 새로 고르면 얼음은 '보통'부터('가득'이 기본이면 처음부터 자기 경고가 떴다). 컵끼리 바꿀 땐 고른 얼음 유지
    private func pick(cup: String) {
        if !Self.cups.contains(portion.ml) { portion.ice = .some }
        portion.ml = cup
        focus = nil
    }

    /// 조건 셀과 같은 '라벨 위 · 값 아래' — iOS 세그먼트 피커는 제목을 그리지 않는다
    private func labeled(_ title: String, @ViewBuilder _ picker: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            Text(title).font(.caption).foregroundStyle(Color.muted)
            picker().pickerStyle(.segmented).labelsHidden()
        }
    }

    private func input(_ title: String, unit: String, text: Binding<String>, prompt: Double?, field: Field, id: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            Text(title).font(.caption).foregroundStyle(Color.muted)
            HStack(spacing: Theme.s4) {
                TextField("\(title) (\(unit))", text: text, prompt: Text(prompt?.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) ?? "—"))
                    .textFieldStyle(.plain).numericKeyboard()
                    .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    .focused($focus, equals: field)
                    .accessibilityIdentifier(id)
                Text(unit).font(.subheadline).foregroundStyle(Color.muted)
            }
            .padding(.horizontal, Theme.s12).frame(minHeight: 44)
            .background(Color.canvas, in: .rect(cornerRadius: Theme.chip))
            .overlay(RoundedRectangle(cornerRadius: Theme.chip).strokeBorder(focus == field ? Color.brand : Color.hairline))
            .contentShape(.rect)
            .onTapGesture { focus = field }
        }
    }

    @ViewBuilder private var captions: some View {
        if portion.mlValue != nil, brew.totalGrams == nil {
            note(brew.isIced ? "이 레시피엔 얼음 g가 없어 용량 계산을 못 합니다 — 기록을 편집해 얼음 g를 넣으세요" : "물 양이 없는 레시피는 용량 계산을 못 합니다")
        } else if showsCups, let ml = portion.mlValue {
            Text("\(ml.formatted(.number.grouping(.never)))ml → 음료 \((plan.totalGrams ?? 0).gramsText) · 원두 \((plan.doseGrams ?? 0).gramsText)")
                .font(.subheadline).monospacedDigit().foregroundStyle(Color.muted)
        }
        if !portion.isOriginal, !plan.isIced, let water = plan.waterGrams, let bypass = plan.bypassGrams, let total = plan.totalGrams {
            note("\(total.gramsText) = 물 \(water.gramsText) + 바이패스 온수 \(bypass.gramsText)")
        }
        if let text = portion.ratioNote(brew: brew, plan: plan) { note(text) }
        if let dose = plan.doseGrams, !portion.isOriginal, dose > brew.doseCap {
            note(brew.method == "칼리타 101" ? "칼리타 101은 18g 넘기면 수위가 필터 위로 올라옵니다 — 두 번 나눠 내리거나 102를 쓰세요"
                 : brew.method.contains("스위치") ? "스위치는 25g 넘기면 침지할 물이 드리퍼를 넘칩니다 — 두 번 나눠 내리세요"
                 : "\(brew.method)는 30g 넘기면 드로우다운이 늘어집니다 — 두 번 나눠 내리세요", warning: true)
        } else if showsCups, portion.mlValue != nil, brew.isIced, portion.ice == .full {
            note("얼음이 가득이면 예상보다 더 녹습니다 — 얼음 5:5(진하게) 레시피가 맞습니다")
        }
    }

    /// cherry는 글자색 금지(대비 4.4:1) → 경고는 아이콘만 cherry
    private func note(_ text: String, warning: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.s4) {
            if warning { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.cherry).accessibilityHidden(true) }
            Text(text).foregroundStyle(warning ? Color.ink : Color.muted)
        }
        .font(.caption)
    }
}

/// 농도 프리셋: 원두량 배율. 연하게 0.75 (20g→15g, 1:9→1:12), 진하게 1.2 (20g→24g)
enum Strength: CaseIterable {
    case normal, light, strong
    var label: String { switch self { case .normal: "기본"; case .light: "연하게"; case .strong: "진하게" } }
    var factor: Double { switch self { case .normal: 1; case .light: 0.75; case .strong: 1.2 } }
    var variant: String { switch self { case .normal: ""; case .light: "연하게"; case .strong: "진하게" } }
}

/// 그라인더 칩 — 내 장비 그라인더 눈금을 앞에 굵게, 나머지는 '다른 그라인더 N'을 눌러야 보인다(5대를 다 읽고 내 것을 찾던 수고).
/// 내 장비를 모르거나(로그인 전·-inMemory) 5대 전부(기본)거나 맞는 조각이 없으면 예전처럼 전부 보인다
struct GrindChips: View {
    let parts: [String]
    @State private var expanded = false
    @Environment(\.syncEngine) private var engine

    var body: some View {
        let mine = myGrindParts(parts, grinders: AIJob.shared.equipment?.grinders)
        let others = mine.map { m in parts.filter { !m.contains($0) } } ?? []
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 6) {
                ForEach(mine ?? parts, id: \.self) {
                    Pill(text: $0, fill: mine == nil ? .cardTint : Color.brand.opacity(0.14), font: .subheadline.weight(mine == nil ? .semibold : .bold))
                }
                if expanded { ForEach(others, id: \.self) { Pill(text: $0, font: .subheadline) } }
            }
            if !others.isEmpty {   // 칩 줄 밖 한 줄 — 칩 사이에 두면 44pt로 키울 수 없다(줄이 위로 맞춰져 어긋남)
                Button(expanded ? "접기" : "다른 그라인더 \(others.count)") { expanded.toggle() }
                    .font(.subheadline).buttonStyle(.borderless).foregroundStyle(Color.brand)   // tint는 원두 문서의 ink 글자색에 덮여 그냥 글자처럼 보였다
                    .frame(minHeight: 44).contentShape(.rect)
            }
        }
        .task(id: engine?.auth.isSignedIn) { await AIJob.shared.loadEquipmentIfNeeded(TeamStore.auth(engine)) }
    }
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
            .accessibilityElement(children: .ignore).accessibilityLabel("\(item.label) \(item.value)")   // VoiceOver가 "얼음"·"120g"을 따로 읽던 것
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
