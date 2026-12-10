import SwiftUI
import SwiftData

/// iPhone/iPad 레시피 탭: 원두 × 서빙(HOT/ICED)별 기준 레시피(★, 없으면 그 서빙의 최근 기록) 카드 → 추출 카드
struct RecipesView: View {
    @Environment(\.syncEngine) private var engine
    @Query(sort: \Bean.createdAt, order: .reverse) private var beans: [Bean]
    @State private var filter: Bool?   // nil = 전체, true = ICED, false = HOT
    @State private var selection: Brew?

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                Picker("서빙 필터", selection: $filter) {
                    Text("전체").tag(Bool?.none)
                    Text("ICED").tag(Bool?.some(true))
                    Text("HOT").tag(Bool?.some(false))
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityIdentifier("recipeFilter")
                .padding(.horizontal, Theme.s16).padding(.vertical, Theme.s8)
                .background(Color.canvas)
                RecipeListColumn(beans: beans, filter: filter, selection: $selection)
                #if os(iOS)
                .refreshable { await engine?.syncNow() }
                #endif
            }
            .navigationTitle("레시피")
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
            .overlay {
                if beans.allSatisfy(\.brews.isEmpty) {
                    ContentUnavailableView("기준 레시피가 없어요", systemImage: "star",
                                           description: Text("원두의 추출 기록에서 ★ 기준 레시피를 지정하면 여기에 모입니다."))
                }
            }
        } detail: {
            if let selection, !selection.isDeleted {
                DripperBrewCard(brew: selection).id(selection)
            } else {
                ContentUnavailableView("레시피를 선택하세요", systemImage: "timer")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)   // 빈 상세도 크림 캔버스
            }
        }
        #if DEBUG
        .task { if CommandLine.arguments.contains("-debugOpen") { selection = debugBean(in: beans)?.favoriteBrew(iced: true) } }
        #endif
    }
}

/// 레시피 카드 목록 열. filter nil = 전체, false = HOT, true = ICED. 삭제(컨텍스트 메뉴·⌫)는 그 기록을 지운다.
struct RecipeListColumn: View {
    let beans: [Bean]
    var filter: Bool?
    @Binding var selection: Brew?
    @Environment(\.modelContext) private var context
    @State private var pendingDelete: Brew?

    private var servings: [Bool] { filter.map { [$0] } ?? [true, false] }   // ICED 먼저(웹과 같음)
    /// (원두, 기록) 쌍 — 원두 순서 유지
    var recipes: [(bean: Bean, brew: Brew)] {
        beans.flatMap { bean in servings.flatMap { iced in bean.recipeCards(iced: iced).map { (bean, $0) } } }
    }

    /// 원두 유형별 섹션 (싱글 오리진 / 블렌드). 비어 있으면 숨김
    private var sections: [(title: String, items: [(bean: Bean, brew: Brew)])] {
        [("싱글 오리진", recipes.filter { !$0.bean.isBlend }), ("블렌드", recipes.filter { $0.bean.isBlend })].filter { !$0.1.isEmpty }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.items, id: \.brew.uuid) { bean, brew in
                        NavigationLink(value: brew) { RecipeCard(bean: bean, brew: brew) }
                            .contextMenu { Button("기록 삭제", role: .destructive) { pendingDelete = brew } }
                            .cardRow()
                    }
                }
            }
        }
        .cardList()
        .deleteCommand { if let selection { pendingDelete = selection } }
        .confirmationDialog("'\(pendingDelete?.bean?.name ?? "")' \(pendingDelete?.servingLabel ?? "") 기록을 삭제할까요?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { brew in
            Button("삭제", role: .destructive) {
                if selection == brew { selection = nil }
                context.delete(brew: brew)
            }
        } message: { _ in
            Text("이 추출 기록이 지워지고 동기화된 다른 기기에서도 사라집니다. 원두는 남습니다.")
        }
    }
}

/// 레시피 카드: 원두명 + 서빙 칩 + ★ · 라벨 붙은 조건 줄 · 그라인더 칩 · 방식/단계 요약 · 플레이버 도트
private struct RecipeCard: View {
    let bean: Bean
    let brew: Brew
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.syncEngine) private var engine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let badges = Group {
                if brew.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.cherry) }
                ServingChip(brew: brew)
                if !brew.variant.isEmpty { Pill(text: brew.variant) }
            }
            // 접근성 큰 글자: 배지를 이름 아래 줄로 — 한 줄에 두면 이름이 한두 자씩 세로로 깨졌다(AX5)
            if typeSize.isAccessibilitySize {
                Text(bean.name).font(.headline).foregroundStyle(rowTitle)
                HStack(alignment: .firstTextBaseline, spacing: Theme.s8) { badges }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                    Text(bean.name).font(.headline).foregroundStyle(rowTitle).lineLimit(1)
                    Spacer(minLength: 0)
                    badges
                }
            }
            // 라벨은 흐리게, 값은 굵게. 라벨·값 쌍 단위로 줄바꿈 (좁은 iPhone에서 "비율 / 1:9"가 갈라지지 않게)
            FlowLayout(spacing: 10) {
                ForEach(brew.conditionItems, id: \.label) { item in
                    HStack(spacing: 3) {
                        Text(item.label).foregroundStyle(rowMeta)
                        Text(item.value).fontWeight(.semibold).foregroundStyle(rowTitle)
                    }
                }
            }
            .font(.subheadline).fontDesign(.rounded).monospacedDigit()
            if !brew.grindParts.isEmpty {
                // 목록에선 내 장비 그라인더 값만(웹 레시피 목록과 같음) — 카드마다 칩 5개로 한 화면에 두 장 보이던 것. 모르면 전부
                let parts = myGrindParts(brew.grindParts, grinders: AIJob.shared.equipment?.grinders) ?? brew.grindParts
                FlowLayout(spacing: 4) { ForEach(parts, id: \.self) { Pill(text: $0) } }
            }
            let others = bean.dripperSiblings(of: brew).count - 1
            let methods = others > 0 ? "\(brew.method) 외 \(others)" : brew.method
            let summary = [bean.countryText.isEmpty ? nil : bean.countryText, methods,
                           brew.stepsSummary ?? (brew.time.isEmpty ? nil : brew.time)].compactMap { $0 }
            Text(summary.joined(separator: " · ")).font(.caption).foregroundStyle(rowMeta).lineLimit(1)
            if !bean.cupNotes.isEmpty { FlavorDots(tags: bean.cupNotes) }
        }
        .task(id: engine?.auth.isSignedIn) { await AIJob.shared.loadEquipmentIfNeeded(TeamStore.auth(engine)) }   // 카드가 여러 장이어도 한 번만 받음
    }
}

#Preview {
    RecipesView().modelContainer(for: Bean.self, inMemory: true)
}
