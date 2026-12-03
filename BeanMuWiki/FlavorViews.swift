import SwiftUI

/// 빈카이브식 선택 시트. 검색 · 카테고리 탭 · "직접 추가". selection은 선택 순서를 유지하고 목록에 없는 값도 허용한다.
/// 단일 선택(singleSelection)은 길이 0~1 배열 Binding으로 감싸고, 탭하면 바로 닫힌다.
struct OptionPickerSheet: View {
    let title: String
    let groups: [BeanOptionGroup]
    @Binding var selection: [String]
    var singleSelection = false
    var prompt = "검색 또는 직접 입력"
    var searchIdentifier = "optionSearch"
    /// 직접 입력을 목록 표준 이름으로 (nil = BeanOptions.canonicalName). 플레이버 피커는 FlavorWheel.canonicalName.
    var canonicalize: (@MainActor (String) -> String?)?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var group: String?   // nil = 전체

    private var query: String { search.trimmingCharacters(in: .whitespaces) }
    private var options: [BeanOption] {
        let base = groups.first { $0.name == group }?.options ?? groups.flatMap(\.options)
        guard !query.isEmpty else { return base }
        return base.filter { $0.name.localizedStandardContains(query) || $0.english.localizedStandardContains(query) }
    }
    private var customs: [String] { selection.filter { BeanOptions.option(named: $0, in: groups) == nil } }
    private var canonical: String { canonicalize.flatMap { $0(query) } ?? BeanOptions.canonicalName(query, in: groups) ?? query }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                    TextField(prompt, text: $search)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier(searchIdentifier)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color.cardTint, in: .rect(cornerRadius: Theme.chip))
                .padding(.horizontal)

                // 카테고리 탭 (Claude category-tab: 활성 = cardTint 배경, 비활성 = muted 글자)
                // 카테고리 탭은 줄바꿈으로 전부 보이게 (가로 스크롤은 뒤쪽 카테고리가 숨는다)
                FlowLayout(spacing: Theme.s4) {
                    tab(nil, title: "전체")
                    ForEach(groups) { tab($0.name, title: $0.name) }
                }
                .padding(.horizontal)
                .padding(.vertical, Theme.s8)

                List {
                    ForEach(options) { row($0) }
                    if !query.isEmpty, !options.contains(where: { $0.name == query }) {
                        Button(canonical == query ? "\"\(query)\" 직접 추가" : "\"\(query)\" → \(canonical) 추가", systemImage: "plus") {
                            if singleSelection || !selection.contains(canonical) { select(canonical) }
                            search = ""
                        }
                    }
                    if group == nil, query.isEmpty, !customs.isEmpty {
                        Section("직접 추가") {
                            ForEach(customs, id: \.self) { row(BeanOption(name: $0, english: "", emoji: "", hex: "")) }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle(title)
            .navigationSubtitle(singleSelection || selection.isEmpty ? "" : "\(selection.count)개 선택")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
        }
        .formSheet()
    }

    private func tab(_ name: String?, title: String) -> some View {
        Button(title) { group = name }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(group == name ? Color.ink : Color.muted)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(group == name ? Color.cardTint : .clear, in: .rect(cornerRadius: Theme.chip))
    }

    private func row(_ option: BeanOption) -> some View {
        Button { select(option.name) } label: {
            HStack(spacing: 12) {
                if option.emoji.isEmpty {
                    Circle().fill(option.color).frame(width: 20, height: 20)
                } else {
                    Text(option.emoji).font(.title2).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name).foregroundStyle(Color.ink)
                    // english에는 검색용 별칭이 " · "로 이어져 있어 첫 표기만 보여 준다
                    if let first = option.english.split(separator: " · ").first, !first.isEmpty {
                        Text(first).font(.caption).foregroundStyle(Color.muted)
                    }
                }
                Spacer()
                if selection.contains(option.name) {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.brand)
                }
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        #if os(macOS)
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
        #endif
        .accessibilityLabel(option.name)
    }

    private func select(_ name: String) {
        if singleSelection { selection = [name]; dismiss(); return }
        if let i = selection.firstIndex(of: name) { selection.remove(at: i) } else { selection.append(name) }
    }
}

/// 플레이버 다중 선택 (SCA 플레이버 휠).
struct FlavorPickerSheet: View {
    @Binding var selection: [String]

    var body: some View {
        OptionPickerSheet(title: "플레이버", groups: BeanOptions.flavors, selection: $selection,
                          prompt: "향과 맛을 검색해보세요", searchIdentifier: "flavorSearch", canonicalize: { FlavorWheel.canonicalName($0) })
    }
}

extension BeanOptions {
    /// FlavorWheel → 피커 그룹 (색 점 배지, 국기 없음)
    static let flavors: [BeanOptionGroup] = FlavorWheel.categories.map { c in
        BeanOptionGroup(name: c.name, hex: c.hex, options: c.flavors.map {
            BeanOption(name: $0.name, english: $0.english, emoji: "", hex: $0.hex)
        })
    }
}

/// 폼 행: 현재 값(배지 + 이름) 또는 "선택" → 탭하면 단일 선택 시트. 빈 문자열 = 미선택.
/// 접근성 식별자: "\(id)PickerButton", 시트 검색창 "\(id)Search".
struct OptionPickerRow: View {
    let title: String
    @Binding var value: String
    let groups: [BeanOptionGroup]
    let id: String
    var ownColor = false
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            LabeledContent(title) {
                if value.isEmpty {
                    Text("선택")
                } else {
                    HStack(spacing: 6) {
                        OptionBadge(value: value, groups: groups, ownColor: ownColor)
                        Text(value).foregroundStyle(.primary)
                    }
                }
            }
        }
        .tint(.primary)
        #if os(macOS)
        .buttonStyle(.plain)   // 그룹 폼에서 테두리 상자 대신 다른 행과 같은 평면 행
        #endif
        .accessibilityIdentifier("\(id)PickerButton")
        .accessibilityLabel(title)
        .accessibilityValue(value.isEmpty ? "선택" : value)
        .sheet(isPresented: $picking) {
            OptionPickerSheet(title: title, groups: groups,
                              selection: Binding(get: { value.isEmpty ? [] : [value] }, set: { value = $0.last ?? "" }),
                              singleSelection: true, searchIdentifier: "\(id)Search")
        }
    }
}

/// 표시용 배지: 국기 이모지가 있으면 이모지, 없으면 색 점. ownColor = 옵션 고유색(로스팅 원두색), 아니면 그룹색.
/// 목록에 없는 값(직접 입력)은 아무것도 그리지 않는다.
struct OptionBadge: View {
    let value: String
    let groups: [BeanOptionGroup]
    var ownColor = false

    var body: some View {
        if let group = groups.first(where: { $0.options.contains { $0.name == value } }),
           let option = group.options.first(where: { $0.name == value }) {
            if option.emoji.isEmpty {
                Circle().fill(ownColor ? option.color : group.color).frame(width: 10, height: 10)
            } else {
                Text(option.emoji)
            }
        }
    }
}

/// 상세 화면용 읽기 전용 칩. 색 점 + 이름, 여러 줄로 줄바꿈.
struct FlavorChips: View {
    let tags: [String]

    var body: some View {
        FlowLayout {
            ForEach(tags, id: \.self) { tag in
                HStack(spacing: 6) {
                    FlavorDot(color: FlavorWheel.color(for: tag))
                    Text(tag).foregroundStyle(Color.ink)
                }
                .font(.subheadline)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.cardTint, in: .capsule)
            }
        }
    }
}

/// 로스팅 바: 로스팅 포인트(라이트 … 베리 다크)를 5칸 바로. 칸 색은 그 단계의 원두색, 빈 칸은 cardTint.
/// 목록에 없는 표기면 아무것도 그리지 않는다 (호출 쪽에서 텍스트만).
struct RoastBar: View {
    let level: String
    var height: CGFloat = 6
    @Environment(\.colorScheme) private var scheme

    private static let order = BeanOptions.roastLevels.flatMap(\.options).map(\.name)   // 라이트 → 베리 다크
    private var index: Int? { Self.order.firstIndex(of: level) }

    var body: some View {
        if let index {
            let filled = Int((Double(index + 1) / Double(Self.order.count) * 5).rounded(.up))   // 7단계 → 5칸
            let color = BeanOptions.option(named: level, in: BeanOptions.roastLevels)?.color ?? .bean
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    // 다크 모드: 다크·베리 다크 원두색이 카드에 묻히지 않게 채운 칸을 밝게(웹 .roast i.on과 같음)
                    Capsule().fill(i < filled ? color : Color.cardTint).frame(height: height)
                        .brightness(scheme == .dark && i < filled ? 0.18 : 0)
                }
            }
            .frame(width: 5 * 12 + 4 * 3)
            .accessibilityLabel("로스팅 \(level)")
        }
    }
}

/// 컵노트 색 점 — 옅은 테두리로 밝은 색(자스민)·짙은 색(블랙베리) 둘 다 배경에서 보이게(웹 .dot과 같음)
struct FlavorDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75))
    }
}

/// 목록 행용 색 점 묶음 (최대 8개).
struct FlavorDots: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tags.prefix(8), id: \.self) { FlavorDot(color: FlavorWheel.color(for: $0)) }
        }
    }
}

/// 가로로 채우다 넘치면 다음 줄로 넘기는 최소 레이아웃.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let size = arrange(width: width, subviews).size
        // 배치 때와 같은 폭을 돌려준다. 가장 긴 줄의 폭(maxX)을 돌려주면 부모가 그 폭(픽셀 반올림)으로 배치해
        // 그 줄이 한 번 더 접히고 아래 내용과 겹친다 — 2026-12-03 아이폰 14 Pro 레시피 카드 그라인더 칩
        return CGSize(width: width.isFinite ? width : size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(width: bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), points)
    }
}

#Preview("Picker") {
    @Previewable @State var selection = ["레몬", "자스민", "패션후르츠"]
    FlavorPickerSheet(selection: $selection)
}

#Preview("Country") {
    @Previewable @State var country = ["에티오피아"]
    OptionPickerSheet(title: "원산지", groups: BeanOptions.countries, selection: $country, singleSelection: true)
}
