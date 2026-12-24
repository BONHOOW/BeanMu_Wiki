import SwiftUI
import SwiftData

/// 추출 기록 · 레시피 편집 — 같은 기록(Brew)을 두 모양으로(2026-12-24 사용자: "추출기록이랑 레시피 편집이랑 똑같은거 아니야", 웹 BrewDialog와 같음).
/// 기록(새 기록·★ 아닌 기록): 날짜·실제 시간·평점·맛 메모가 위, 레시피 숫자는 '내린 레시피'로 접힘, 기존 기록은 ★로 올리기.
/// 레시피(★ 편집): 레시피 숫자·메모만 — 날짜·평점·★ 칸 없음. 새 기록은 ★가 되지 않는다(★는 '★ 기준 레시피로'로만).
struct BrewFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var brew: Brew
    @State private var waterTyped = false   // 이번 편집에서 사용자가 물 총량을 단계와 다르게 직접 적었는지
    @State private var showsRecipe = false   // 기록 모양: '내린 레시피' 펼침
    @State private var confirmingDelete = false
    @State private var deleted = false
    private let bean: Bean?   // 새 기록일 때만 세팅
    private var isNew: Bool { bean != nil }
    private let asRecipe: Bool   // 열 때 정함 — '★ 기준 레시피로'를 눌러도 열린 창 모양은 그대로
    @State private var before: Snapshot.BrewDTO   // 편집 전 지문
    private var onSave: () -> Void = {}

    /// template = 원두 문서에서 지금 보이는 레시피(고른 서빙 탭의 첫 카드). 없으면 HOT ★ → ICED ★ → 최근 기록
    init(bean: Bean, template: Brew? = nil) {
        let brew = Brew(template: template ?? bean.favoriteBrew)
        brew.rating = 0   // Brew 기본값 3이 그대로 저장되면 매기지 않은 평점이 남는다(웹 newBrew도 0)
        _brew = State(initialValue: brew)
        _before = State(initialValue: Snapshot.BrewDTO(brew))
        self.bean = bean
        asRecipe = false
    }

    init(brew: Brew) {
        _brew = State(initialValue: brew)
        _before = State(initialValue: Snapshot.BrewDTO(brew))
        bean = nil
        asRecipe = brew.isFavorite
    }

    /// 추출 카드의 "기록하기": 이 레시피대로 새 기록을 만들고 실측 시간만 채운다. 평점·기준 레시피는 비워 둔다. onSave = 저장됐을 때(카드가 타이머를 되돌림)
    init(bean: Bean, template: Brew, measuredTime: String, onSave: @escaping () -> Void) {
        let brew = Brew(template: template)
        brew.time = measuredTime
        brew.rating = 0
        brew.isFavorite = false
        _brew = State(initialValue: brew)
        _before = State(initialValue: Snapshot.BrewDTO(brew))
        self.bean = bean
        self.onSave = onSave
        asRecipe = false
    }

    var body: some View {
        NavigationStack {
            Form {
                if asRecipe {
                    statHeader
                    recipeSections
                    Section("레시피 메모") {
                        TextField("준비 · 팁 (**굵게** 쓸 수 있음)", text: $brew.notes, axis: .vertical).lineLimit(4...)
                    }
                } else {
                    Section {
                        DatePicker("날짜", selection: $brew.date)
                        LabeledContent("실제 추출 시간") {
                            TextField("2:45", text: $brew.time).trailingNumber()
                                .accessibilityIdentifier("timeField")
                        }
                        ratingRow
                        TextField("맛 메모 — 예: 산미가 밝고 끝맛이 깔끔함", text: $brew.notes, axis: .vertical).lineLimit(3...)
                            .accessibilityIdentifier("tasteNotes")
                    }
                    Section {
                        Button { withAnimation { showsRecipe.toggle() } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("내린 레시피").font(.headline).foregroundStyle(Color.ink)
                                    Text(recipeSummary).font(.caption).foregroundStyle(Color.muted)
                                }
                                Spacer()
                                Image(systemName: showsRecipe ? "chevron.up" : "chevron.down").foregroundStyle(Color.muted)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recipeToggle")
                    } footer: {
                        if !showsRecipe { Text("레시피와 다르게 내렸으면 눌러서 고치세요") }
                    }
                    if showsRecipe { recipeSections }
                    if !isNew {
                        Section {
                            Button("★ 기준 레시피로") { promote() }.accessibilityIdentifier("promoteButton")
                        } footer: {
                            Text("이 기록이 카드의 레시피가 돼요. 지금 \(brew.servingLabel) · \(brew.methodVariantLabel)의 ★ 레시피는 기록으로 남아요.")
                        }
                    }
                }
                if !isNew {
                    Section {
                        Button(asRecipe ? "이 레시피 삭제" : "이 기록 삭제", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .confirmationDialog(asRecipe ? "이 레시피를 삭제할까요?" : "이 추출 기록을 삭제할까요?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("삭제", role: .destructive) { deleted = true; context.delete(brew: brew); dismiss() }
            } message: {
                Text("동기화된 다른 기기와 웹에서도 사라집니다. 원두는 남습니다.")
            }
            .onChange(of: brew.isIced) { _, iced in refill(iced: iced, method: brew.method) }
            .onChange(of: brew.method) { _, method in refill(iced: brew.isIced, method: method) }
            .onChange(of: brew.waterGrams) { waterTyped = brew.waterGrams != brew.steps.last?.grams }
            .onChange(of: brew.steps) { _, new in
                // 물 총량은 마지막 단계를 따라간다. 사용자가 직접 더 큰 값을 적었으면(바이패스 등) 그대로 둔다.
                guard let last = new.last?.grams else { return }
                if !waterTyped || (brew.waterGrams ?? 0) < last { brew.waterGrams = last }
            }
            .navigationTitle(asRecipe ? "레시피 편집" : isNew ? "새 기록" : "추출 기록")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "저장" : "완료") { save() }
                }
            }
        }
        .onDisappear {
            if deleted { return }
            if isNew ? brew.modelContext != nil : Snapshot.BrewDTO(brew) != before { brew.updatedAt = .now }
        }
        .formSheet()
    }

    #if os(macOS)
    private static let timeWidth: CGFloat = 64, gramsWidth: CGFloat = 72
    #else
    private static let timeWidth: CGFloat = 48, gramsWidth: CGFloat = 56
    #endif

    /// 숫자 헤더: 이 레시피의 숫자(비율·온도·시간)를 크게. 입력하면 바로 갱신
    private var statHeader: some View {
        Section {
            HStack(spacing: 0) {
                stat("비율", brew.ratioText ?? "—")
                if brew.isIced { stat("최종", brew.finalRatioText ?? "—") }   // "최종 비율" 행은 결과 섹션에
                stat("온도", brew.waterTempC.map { "\($0)℃" } ?? "—")
                stat("시간", brew.time.isEmpty ? "—" : brew.time)
            }
            .cardStyle()
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    /// 레시피 숫자 — 레시피 편집은 그대로, 기록은 '내린 레시피'를 펼쳤을 때
    @ViewBuilder private var recipeSections: some View {
        Section("추출 조건") {
            Picker("서빙", selection: $brew.isIced) {
                Text("HOT").tag(false)
                Text("ICED").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("servingPicker")
            Picker("추출 방식", selection: $brew.method) {
                ForEach(brewMethods.contains(brew.method) ? brewMethods : brewMethods + [brew.method], id: \.self) { Text($0) }
            }
            LabeledContent("변형 이름") {
                TextField("예: 연하게 · 여자친구용", text: $brew.variant).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("variantField")
            }
            LabeledContent("원두 (g)") {
                TextField("15", value: $brew.doseGrams, format: .number.grouping(.never))
                    .accessibilityIdentifier("doseField")
                    .numericKeyboard().trailingNumber()
            }
            if brew.isIced {
                LabeledContent("얼음 (g)") {
                    TextField("120", value: $brew.iceGrams, format: .number.grouping(.never))
                        .accessibilityIdentifier("iceField")
                        .numericKeyboard().trailingNumber()
                }
            }
            LabeledContent("물 온도 (℃)") {
                TextField("92", value: $brew.waterTempC, format: .number.grouping(.never))
                    .numericKeyboard(.integer).trailingNumber()
            }
            LabeledContent("분쇄도") {
                TextField("코만단테 24클릭", text: $brew.grind).trailingNumber(width: 220)
            }
        }
        Section {
            ForEach(brew.steps.indices, id: \.self) { i in
                let step = step(i)
                HStack {
                    Text("\(i + 1)차").font(.caption).foregroundStyle(Color.muted).frame(width: 28, alignment: .leading)
                    TextField("0:00", value: step.atSeconds, format: PourTimeFormat())
                        .accessibilityIdentifier("stepTime\(i)")
                        .numericKeyboard(.time).plainField().frame(width: Self.timeWidth)
                    TextField("g", value: step.grams, format: .number.grouping(.never))
                        .accessibilityIdentifier("stepGrams\(i)")
                        .numericKeyboard().plainField().multilineTextAlignment(.trailing).frame(width: Self.gramsWidth)
                    Text("g").foregroundStyle(Color.muted)
                    TextField("블룸 · 나선형 푸어", text: step.note)
                        .accessibilityIdentifier("stepNote\(i)").plainField()
                }
                .contextMenu { Button("삭제", role: .destructive) { brew.steps.remove(at: i) } }
            }
            .onDelete { brew.steps.remove(atOffsets: $0) }
            Button("단계 추가", systemImage: "plus") { addStep() }
                .accessibilityIdentifier("addStepButton")
        } header: {
            Text("푸어 단계")
        } footer: {
            Text("시작 시각 m:ss · 저울 누적 g · 메모")
        }
        Section("결과") {
            LabeledContent("물 총량 (g)") {
                TextField("240", value: $brew.waterGrams, format: .number.grouping(.never))
                    .accessibilityIdentifier("waterField")
                    .numericKeyboard().trailingNumber()
            }
            if brew.isIced {
                if let ratio = brew.ratioText { LabeledContent("브루 비율", value: ratio) }
                if let final = brew.finalRatioText { LabeledContent("최종 비율", value: final) }
                if let water = brew.waterGrams { LabeledContent("최종 음료", value: (water + (brew.iceGrams ?? 0)).gramsText) }
            } else if let ratio = brew.ratioText {
                LabeledContent("비율", value: ratio)
            }
            if asRecipe {   // 기록은 맨 위 '실제 추출 시간'
                LabeledContent("추출 시간") {
                    TextField("2:45", text: $brew.time).trailingNumber()
                }
            }
        }
    }

    private var ratingRow: some View {
        HStack(spacing: 0) {
            Text("평점")
            Spacer()
            ForEach(1...5, id: \.self) { i in
                Button { brew.rating = brew.rating == i ? 0 : i } label: {
                    Image(systemName: "star.fill").font(.title3)
                        .foregroundStyle(i <= brew.rating ? Color.cherry : Color.hairline)
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)   // 별 하나 = 44pt 칸 (글리프만 눌리면 젖은 손으로 옆 별을 누른다)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(i)점")
            }
        }
    }

    /// "ICED · V60 · 원두 20g · 물 180g · 92℃"
    private var recipeSummary: String {
        [brew.servingLabel, brew.methodVariantLabel, brew.doseGrams.map { "원두 \($0.gramsText)" }, brew.waterGrams.map { "물 \($0.gramsText)" },
         brew.waterTempC.map { "\($0)℃" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// 이 기록을 그 조합(서빙·드리퍼·변형)의 ★로 — 그 조합의 다른 ★는 기록으로
    private func promote() {
        if !brew.isIced { brew.iceGrams = nil }
        brew.bean?.setFavorite(brew)
        dismiss()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.weight(.semibold)).fontDesign(.rounded).monospacedDigit().foregroundStyle(Color.ink)
            Text(label).font(.caption).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity)
    }

    /// 새 기록만: 서빙·드리퍼를 바꾸면 그 조합의 기준 레시피(없으면 같은 서빙의 다른 드리퍼 기준)로 다시 채운다
    private func refill(iced: Bool, method: String) {
        guard let bean else { return }
        let variant = brew.variant
        let exact = bean.favoriteBrew(iced: iced, method: method, variant: variant)
        if let template = exact ?? bean.favoriteBrew(iced: iced) {
            brew.copyRecipe(from: template); brew.isIced = iced; brew.method = method; brew.variant = variant
        }
    }

    /// 행을 지우면 SwiftUI가 사라지는 행을 옛 인덱스로 한 번 더 그린다 → 범위 밖이면 빈 값으로 받아넘긴다 (직접 $brew.steps[i]를 쓰면 크래시)
    private func step(_ i: Int) -> Binding<PourStep> {
        Binding(get: { brew.steps.indices.contains(i) ? brew.steps[i] : PourStep(atSeconds: 0, grams: 0, note: "") },
                set: { if brew.steps.indices.contains(i) { brew.steps[i] = $0 } })
    }

    /// 첫 단계는 블룸(원두 ×3), 이후는 이전 단계 +30초 / +60g
    private func addStep() {
        if let prev = brew.steps.last {
            brew.steps.append(PourStep(atSeconds: prev.atSeconds + 30, grams: prev.grams + 60, note: ""))
        } else {
            brew.steps.append(PourStep(atSeconds: 0, grams: (brew.doseGrams ?? 15) * 3, note: "블룸"))
        }
    }

    private func save() {
        if !brew.isIced { brew.iceGrams = nil }
        if let bean {
            context.insert(brew)
            brew.bean = bean
        }
        if brew.isFavorite { brew.bean?.setFavorite(brew) }   // 같은 서빙의 다른 ★만 해제
        onSave()
        dismiss()
    }
}

private extension View {
    /// macOS 그룹 폼은 TextField의 title을 라벨로 그린다 → LabeledContent 안의 필드는 title(placeholder)을 숨긴다. iOS no-op
    func plainField() -> some View {
        #if os(macOS)
        labelsHidden()
        #else
        self
        #endif
    }
    /// LabeledContent 오른쪽의 값 필드. macOS는 폭 고정 + 라벨 숨김
    func trailingNumber(width: CGFloat = 96) -> some View {
        #if os(macOS)
        plainField().frame(width: width).multilineTextAlignment(.trailing)
        #else
        multilineTextAlignment(.trailing)
        #endif
    }
}

/// "m:ss" ↔ 초. TextField(value:format:)가 커밋 시점에만 파싱하므로 입력 중 값이 튀지 않는다.
private struct PourTimeFormat: ParseableFormatStyle {
    struct Strategy: ParseStrategy {
        func parse(_ value: String) throws -> Int {
            guard let seconds = PourStep.seconds(from: value) else { throw CocoaError(.formatting) }
            return seconds
        }
    }
    var parseStrategy: Strategy { Strategy() }
    func format(_ value: Int) -> String { PourStep.timeString(value) }
}
