import SwiftUI
import SwiftData

/// 원두 문서(웹 원두 화면과 같은 순서, 2026-12-03): 헤더(사진·이름·메타·배전도·컵노트) → 레시피(ICED/HOT 탭 · 카드) → 메모 → 원산지 → 추출 기록. iPhone·Mac 같은 레이아웃.
struct BeanDetailView: View {
    let bean: Bean
    @Environment(\.modelContext) private var context
    @Environment(\.readOnly) private var readOnly   // 팀원 원두(TeamView)
    @Environment(\.teammateName) private var teammateName
    @State private var editing = false
    @State private var addingBrew = false
    @State private var editingBrew: Brew?
    @State private var serving: Bool?   // 고른 서빙 탭. nil = 있는 서빙 중 ICED 먼저
    @State private var pendingDelete: [Brew] = []   // 삭제 확인 중인 기록 (Mac 표는 여러 개)
    #if os(macOS)
    @State private var tableSelection: Set<Brew.ID> = []
    #endif

    private var brews: [Brew] { bean.brews.sorted { $0.date > $1.date } }

    /// 인포박스 행. groups가 있으면 국기/색 점 배지, rounded는 숫자 데이터(고도)
    private struct InfoRow: Identifiable {
        let label: String, value: String
        var groups: [BeanOptionGroup] = [], ownColor = false, rounded = false
        var id: String { label }
    }
    private var infoRows: [InfoRow] {
        [InfoRow(label: "로스터리", value: bean.roaster),
         InfoRow(label: "원산지", value: bean.country, groups: BeanOptions.countries),
         InfoRow(label: "지역", value: bean.region),
         InfoRow(label: "농장", value: bean.farm),
         InfoRow(label: "고도", value: bean.altitude, rounded: true),
         InfoRow(label: "품종", value: bean.variety, groups: BeanOptions.varieties),
         InfoRow(label: "가공", value: bean.process, groups: BeanOptions.processes),
         InfoRow(label: "로스팅", value: bean.roastLevel, groups: BeanOptions.roastLevels, ownColor: true)]
            .filter { !$0.value.isEmpty }
    }

    #if os(macOS)
    private let pad = Theme.s24
    #else
    private let pad = Theme.s16
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s24) {
                if readOnly { teammateBand }
                header
                recipes
                if !bean.memo.isEmpty {
                    card("메모") {
                        Text(bean.memo.memoAttributed).lineSpacing(4).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.s16)
                    }
                }
                if !infoRows.isEmpty || bean.pageURL != nil { infobox }
                brewsCard
            }
            .padding(pad)
            #if os(macOS)
            .frame(maxWidth: 760)
            #endif
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .navigationTitle(bean.name)
        .toolbarTitleDisplayMode(.inline)   // 본문에 큰 제목이 있으므로 바에는 작게
        .toolbar {
            if !readOnly { Button("편집") { editing = true } }
        }
        .sheet(isPresented: $editing) { BeanFormView(bean: bean) }
        // 기록 추가 = 지금 보고 있는 서빙 탭의 첫 레시피로 채움 (예전: HOT ★ 중 아무거나 — ICED 탭을 보고 있어도 HOT, 가끔 '연하게')
        .sheet(isPresented: $addingBrew) { BrewFormView(bean: bean, template: visibleServing.flatMap { bean.favoriteBrew(iced: $0) }) }
        .sheet(item: $editingBrew) { BrewFormView(brew: $0) }
        // 기록 삭제는 다른 기기·웹까지 지워진다 → 레시피 탭처럼 확인 후
        .confirmationDialog(pendingDelete.count > 1 ? "기록 \(pendingDelete.count)개를 삭제할까요?" : "'\(pendingDelete.first?.method ?? "") \(pendingDelete.first?.servingLabel ?? "")' 기록을 삭제할까요?",
                            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
                            titleVisibility: .visible) {
            Button("삭제", role: .destructive) { pendingDelete.forEach(context.delete(brew:)); pendingDelete = [] }
        } message: {
            Text("이 추출 기록이 지워지고 동기화된 다른 기기에서도 사라집니다. 원두는 남습니다.")
        }
        #if DEBUG
        .task {
            try? await Task.sleep(for: .seconds(1))   // 창이 key가 되기 전에는 시트가 뜨지 않는다
            switch debugSheet {
            case "bean", "flavor": editing = true
            case "brew": addingBrew = true
            default: break
            }
        }
        #endif
    }

    // MARK: 헤더

    /// 팀원 원두 표시 — 화면만 봐선 누구 원두인지 알 수 없었다
    private var teammateBand: some View {
        Label("\(teammateName.isEmpty ? "팀원" : teammateName)의 원두 · 보기 전용", systemImage: "eye")
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)   // muted는 cardTint 위에서 4.5:1이 안 된다
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.s12).padding(.vertical, Theme.s8)
            .background(Color.cardTint, in: .rect(cornerRadius: Theme.chip))
            .accessibilityIdentifier("teammateBand")
    }

    private var header: some View {
        let image = bean.photo.flatMap(Image.init(data:))
        let text = VStack(alignment: .leading, spacing: Theme.s8) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.s8) {
                Text(bean.name).font(.title.bold())
                if bean.isBlend { Pill(text: "블렌드", fill: Color.bean.opacity(0.18)) }
            }
            let meta = [bean.roaster, bean.countryText, bean.region].filter { !$0.isEmpty }
            if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.muted) }
            if !bean.roastLevel.isEmpty {
                HStack(spacing: 6) {
                    RoastBar(level: bean.roastLevel)
                    Text(bean.roastLevel).font(.caption.weight(.semibold))
                }
                .padding(.horizontal, Theme.s8).padding(.vertical, 3)
                .background(Color.cardTint, in: .capsule)
            }
            if !bean.cupNotes.isEmpty { FlavorChips(tags: bean.cupNotes) }
            if readOnly { MarkBadge(bean: bean) } else { MarkBar(bean: bean) }
        }
        #if os(macOS)
        return HStack(alignment: .top, spacing: Theme.s16) {
            if let image {
                image.resizable().scaledToFill()
                    .frame(width: 160, height: 160).clipShape(.rect(cornerRadius: Theme.hero))
            }
            text
        }
        #else
        return VStack(alignment: .leading, spacing: Theme.s16) {
            if let image {
                Color.clear.aspectRatio(4 / 3, contentMode: .fit).frame(maxHeight: 240)
                    .overlay { image.resizable().scaledToFill() }
                    .clipShape(.rect(cornerRadius: Theme.hero))
            }
            text
        }
        #endif
    }

    // MARK: 레시피

    /// 레시피가 있는 서빙, ICED 먼저 (웹 Recipes와 같음)
    private var servings: [Bool] { [true, false].filter { !bean.recipeCards(iced: $0).isEmpty } }
    /// 지금 보이는 서빙 탭 (레시피가 없으면 nil)
    private var visibleServing: Bool? {
        let list = servings
        return serving.flatMap { list.contains($0) ? $0 : nil } ?? list.first
    }

    @ViewBuilder private var recipes: some View {
        let list = servings
        if let iced = visibleServing {
            VStack(alignment: .leading, spacing: Theme.s12) {
                // 서빙이 하나뿐이면 탭 대신 카드의 서빙 칩이 말한다
                if list.count > 1 {
                    HStack(spacing: Theme.s8) {
                        ForEach(list, id: \.self) { s in
                            let on = s == iced, color = s ? Color.iced : Color.hot
                            Button { serving = s } label: {
                                Text(s ? "ICED" : "HOT").font(.subheadline.weight(.bold))
                                    .padding(.horizontal, 18).padding(.vertical, 7)
                                    .background(on ? color.opacity(0.25) : Color.card, in: .capsule)
                                    .overlay(Capsule().strokeBorder(on ? color : Color.hairline))
                                    .foregroundStyle(Color.ink)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(s ? "servingICED" : "servingHOT")
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                ForEach(bean.recipeCards(iced: iced), id: \.uuid) { BeanRecipeCard(first: $0, showsServing: list.count == 1) }
            }
        }
    }

    // MARK: 카드

    /// cardTint 헤더 바 + 본문
    private func card<Content: View>(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() },
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
                Spacer()
                trailing()
            }
            .padding(.horizontal, Theme.s12).padding(.vertical, Theme.s8)
            .frame(minHeight: 36)
            .background(Color.cardTint)
            content()
        }
        .clipShape(.rect(cornerRadius: Theme.card))
        .cardStyle(padding: 0)
    }

    private var infobox: some View {
        card("원산지") {
            Grid(alignment: .leading, horizontalSpacing: Theme.s16, verticalSpacing: 0) {
                ForEach(Array(infoRows.enumerated()), id: \.element.id) { i, row in
                    if i > 0 { Divider().overlay(Color.hairline).gridCellColumns(2) }
                    GridRow {
                        Text(row.label).font(.subheadline).foregroundStyle(Color.muted)
                            .frame(minWidth: 88, alignment: .trailing).gridColumnAlignment(.trailing)
                        HStack(spacing: 6) {
                            OptionBadge(value: row.value, groups: row.groups, ownColor: row.ownColor)
                            Text(row.value).fontDesign(row.rounded ? .rounded : .default).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                }
                if let url = bean.pageURL {
                    if !infoRows.isEmpty { Divider().overlay(Color.hairline).gridCellColumns(2) }
                    GridRow {
                        Text("판매 페이지").font(.subheadline).foregroundStyle(Color.muted)
                            .frame(minWidth: 88, alignment: .trailing).gridColumnAlignment(.trailing)
                        Link(destination: url) { Label(url.host() ?? "열기", systemImage: "safari") }
                            .foregroundStyle(Color.brand).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, Theme.s12)
        }
    }

    private var brewsCard: some View {
        card("추출 기록 \(brews.count)") {
            if !readOnly {
                Button("기록 추가", systemImage: "plus") { addingBrew = true }
                    .controlSize(.small)
                    #if os(macOS)
                    .buttonStyle(.bordered)
                    #else
                    .buttonStyle(.borderedProminent).tint(.cta)
                    #endif
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                // 기준 레시피는 위 레시피 카드에서 보고, 여기는 마셔 본 기록 전체
                if brews.isEmpty {
                    Text("아직 기록이 없습니다").font(.subheadline).foregroundStyle(Color.muted).padding(Theme.s12)
                } else {
                    history
                }
            }
        }
    }

    #if os(macOS)
    private var history: some View {
        Table(brews, selection: $tableSelection) {
            TableColumn("날짜") { Text($0.date.formatted(date: .abbreviated, time: .omitted)) }.width(min: 90)
            TableColumn("방식") { Text($0.method) }
            TableColumn("서빙") { ServingChip(brew: $0) }.width(52)
            TableColumn("원두 / 물") { brew in
                Text([brew.doseGrams?.gramsText, brew.waterGrams?.gramsText].compactMap { $0 }.joined(separator: " / "))
                    .fontDesign(.rounded).monospacedDigit()
            }
            TableColumn("비율") { Text($0.ratioText ?? "—").fontDesign(.rounded).monospacedDigit() }.width(48)
            TableColumn("시간") { Text($0.time.isEmpty ? "—" : $0.time).fontDesign(.rounded).monospacedDigit() }.width(48)
            TableColumn("평점") { Stars(rating: $0.rating) }.width(88)
            TableColumn("★") { brew in
                if brew.isFavorite { Image(systemName: "star.fill").foregroundStyle(Color.cherry) }
            }.width(24)
        }
        .tableStyle(.inset)
        .contextMenu(forSelectionType: Brew.ID.self) { ids in
            if !readOnly {
                Button("편집") { editingBrew = brews.first { ids.contains($0.id) } }
                Button("삭제", role: .destructive) { pendingDelete = brews.filter { ids.contains($0.id) } }
            }
        } primaryAction: { ids in
            if !readOnly { editingBrew = brews.first { ids.contains($0.id) } }   // 더블클릭
        }
        .frame(height: max(160, CGFloat(brews.count) * 30 + 44))
    }
    #else
    private var history: some View {
        ForEach(brews) { brew in
            Button { if !readOnly { editingBrew = brew } } label: { BrewRow(brew: brew) }
                .buttonStyle(.plain)
                .contextMenu { if !readOnly { Button("삭제", role: .destructive) { pendingDelete = [brew] } } }
            if brew != brews.last { Divider().overlay(Color.hairline) }
        }
    }
    #endif
}

/// 내 원두의 별점·즐겨찾기(웹 MarkBar와 같음). 같은 별을 다시 누르면 별점 지움
private struct MarkBar: View {
    let bean: Bean

    var body: some View {
        FlowLayout(spacing: Theme.s8) {
            HStack(spacing: 0) {
                Text("별점").font(.subheadline).foregroundStyle(Color.muted).padding(.trailing, Theme.s4)
                ForEach(1...5, id: \.self) { i in
                    Button { bean.mark(score: bean.score == i ? 0 : i) } label: {
                        Image(systemName: "star.fill").font(.title3)
                            .foregroundStyle(i <= bean.score ? Color.cherry : Color.hairline)
                            .frame(width: side - 4, height: side).contentShape(.rect)   // 폭 393pt(아이폰 14 Pro)에서 즐겨찾기와 한 줄
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("원두 별점 \(i)점")
                    .accessibilityAddTraits(i == bean.score ? .isSelected : [])
                }
            }
            Button { bean.mark(liked: !bean.liked) } label: {
                Label { Text("즐겨찾기").foregroundStyle(Color.ink) } icon: {
                    Image(systemName: bean.liked ? "heart.fill" : "heart").foregroundStyle(bean.liked ? Color.cherry : Color.muted)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Theme.s12).frame(height: side)
                .background(bean.liked ? Color.cherry.opacity(0.1) : Color.card, in: .capsule)
                .overlay(Capsule().strokeBorder(bean.liked ? Color.cherry.opacity(0.45) : Color.hairline))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("likeButton")
            .accessibilityAddTraits(bean.liked ? .isSelected : [])
        }
    }

    #if os(macOS)
    private let side: CGFloat = 28
    #else
    private let side: CGFloat = 44
    #endif
}

/// 목록·팀원 원두의 ♥ ★4. 표시가 없으면 아무것도 안 그림
struct MarkBadge: View {
    let bean: Bean

    var body: some View {
        if bean.liked || bean.score > 0 {
            HStack(spacing: Theme.s4) {
                if bean.liked { Image(systemName: "heart.fill").foregroundStyle(Color.cherry) }
                if bean.score > 0 {
                    HStack(spacing: 1) {
                        Image(systemName: "star.fill").foregroundStyle(Color.cherry)
                        Text("\(bean.score)").fontWeight(.semibold).foregroundStyle(rowTitle).monospacedDigit()
                    }
                }
            }
            .font(.caption)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([bean.liked ? "즐겨찾기" : nil, bean.score > 0 ? "별점 \(bean.score)점" : nil].compactMap { $0 }.joined(separator: ", "))
        }
    }
}

/// 평점 ★ 5개 (채움 cherry, 빈 별 hairline)
struct Stars: View {
    let rating: Int
    var font: Font = .caption

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: "star.fill").font(font).foregroundStyle(i <= rating ? Color.cherry : Color.hairline)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rating > 0 ? "평점 \(min(5, rating))점" : "평점 없음")   // 글리프 문자열("★★★★☆")은 VoiceOver가 '별 별 별…'로 읽었다
    }
}

#if os(iOS)
private struct BrewRow: View {
    let brew: Brew

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(brew.method).font(.headline)
                ServingChip(brew: brew)
                if brew.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.cherry) }
                Spacer()
                Stars(rating: brew.rating)
            }
            let parts: [String?] = [brew.date.formatted(date: .abbreviated, time: .omitted), brew.ratioText, brew.time.isEmpty ? nil : brew.time]
            Text(parts.compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Color.muted).fontDesign(.rounded).monospacedDigit()
            if let summary = brew.stepsSummary {
                Text(summary).font(.caption).foregroundStyle(Color.muted).lineLimit(1)
            }
            if !brew.notes.isEmpty {
                Text(brew.notes.memoAttributed).font(.caption).foregroundStyle(Color.muted).lineLimit(2)
            }
        }
        .padding(.horizontal, Theme.s12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
#endif

#if DEBUG
/// `-flag 값` 런치 인자의 값
func debugArg(_ flag: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}
/// `-debugSheet bean|brew|flavor` 런치 인자: 클릭 없이 시트를 열어 레이아웃을 검증한다
var debugSheet: String? { debugArg("-debugSheet") }
/// `-debugBean 이름일부`: 스크린샷용으로 그 원두(레시피 화면이면 그 원두의 ICED ★ 레시피)를 연다
func debugBean(in beans: [Bean]) -> Bean? {
    debugArg("-debugBean").flatMap { key in beans.first { $0.name.contains(key) } }
}
#endif
