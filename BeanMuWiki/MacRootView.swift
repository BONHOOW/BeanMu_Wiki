#if os(macOS)
import SwiftUI
import SwiftData
import AppKit

/// Mac 루트: 사이드바(색인) · 목록 · 문서 3열. 사이드바가 필터, 가운데가 결과, 오른쪽이 선택한 원두 문서/추출 카드.
struct MacRootView: View {
    enum SidebarItem: Hashable { case beans, liked, recipes(Bool?), kind(Bool), roaster(String), country(String), roast(String), member(String) }

    @Environment(\.modelContext) private var context
    @Environment(\.openSettings) private var openSettings
    @Environment(\.syncEngine) private var engine
    @State private var team = TeamStore()   // 팀원 원두(보기 전용)
    @Query(sort: \Bean.createdAt, order: .reverse) private var beans: [Bean]
    @State private var item: SidebarItem? = .beans
    @State private var bean: Bean?
    @State private var brew: Brew?
    @State private var search = ""
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var showingForm = false
    @State private var importError: String?

    private var current: SidebarItem { item ?? .beans }
    private var isRecipes: Bool { if case .recipes = current { true } else { false } }
    private var member: FirestoreSync.Member? { if case .member(let id) = current { team.members?.first { $0.id == id } } else { nil } }
    private var filteredBeans: [Bean] {
        switch current {
        case .liked: beans.filter(\.liked)
        case .kind(let blend): beans.filter { $0.isBlend == blend }
        case .roaster(let name): beans.filter { $0.roaster == name }
        case .country(let name): beans.filter { $0.countryParts.contains(name) }   // 블렌드는 구성 산지마다 포함
        case .roast(let name): beans.filter { $0.roastLevel == name }
        case .member(let id): team.beans[id] ?? []
        default: beans
        }
    }
    private var title: String {
        switch current {
        case .beans: "전체 원두"
        case .liked: "즐겨찾기"
        case .recipes(nil): "레시피"
        case .recipes(let iced?): iced ? "ICED 레시피" : "HOT 레시피"
        case .kind(let blend): blend ? "블렌드" : "싱글 오리진"
        case .roaster(let name): name
        case .country(let name): flagged(name)
        case .roast(let name): name
        case .member: member?.name ?? "팀원"
        }
    }
    /// 이름별 원두 수, 많은 순 → 이름 순
    /// 원산지별 원두 수. 블렌드는 구성 산지마다 센다
    private var countryCounts: [(name: String, count: Int)] {
        var tally: [String: Int] = [:]
        for bean in beans { for part in bean.countryParts { tally[part, default: 0] += 1 } }
        return tally.map { (name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    private func counts(_ key: (Bean) -> String) -> [(name: String, count: Int)] {
        Dictionary(grouping: beans.filter { !key($0).isEmpty }, by: key)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }
    private func flagged(_ country: String) -> String {
        let flag = BeanOptions.option(named: country, in: BeanOptions.countries)?.emoji ?? ""
        return flag.isEmpty ? country : "\(flag) \(country)"
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
        } content: {
            content
        } detail: {
            detail
        }
        .sheet(isPresented: $showingForm) { BeanFormView() }
        .importErrorAlert($importError)
        .onChange(of: AIJob.shared.saved) { _, saved in if let saved { item = .beans; bean = saved } }
        .onChange(of: item) {
            // 필터를 바꿨을 때 선택된 원두가 결과에 없으면 문서를 비운다
            if let bean, !filteredBeans.contains(bean) { self.bean = nil }
        }
        .task(id: engine?.auth.isSignedIn) { await team.loadMembers(engine) }
        .task {
            context.migrateLegacyIced(); context.fillIceGramsFromNotes(); Snapshot.repairIdentity(in: context)
            #if DEBUG
            if let seeded = context.seedIfNeeded(beansEmpty: beans.isEmpty) { bean = seeded }
            await debugHooks()
            #endif
        }
    }

    // MARK: 열

    private var sidebar: some View {
        List(selection: $item) {
            // 라이브러리: 원두 · 레시피(HOT / ICED 하위)
            Section("라이브러리") {
                Label("전체 원두", systemImage: "cup.and.saucer").badge(beans.count).tag(SidebarItem.beans)
                Label("즐겨찾기", systemImage: "heart").badge(beans.filter(\.liked).count).tag(SidebarItem.liked)
                Label("레시피", systemImage: "timer").badge(recipeCount(nil)).tag(SidebarItem.recipes(nil))
                child(Label("ICED", systemImage: "snowflake").badge(recipeCount(true))).tag(SidebarItem.recipes(true))
                child(Label("HOT", systemImage: "flame").badge(recipeCount(false))).tag(SidebarItem.recipes(false))
            }
            // 팀원 원두(웹 회원, 보기 전용). 색인 아래 두면 로스터리·원산지가 길어 스크롤해야 보였음(0.9.9 실측) → 라이브러리 바로 아래
            Section("팀원") {
                if !TeamStore.ready(engine) {
                    caption("설정에서 Google 로그인하면 보여요")
                } else if let error = team.error, team.members == nil {
                    caption(error)
                } else if let members = team.members {
                    if members.isEmpty { caption("아직 다른 팀원이 없어요") }
                    ForEach(members) { MemberRow(member: $0).tag(SidebarItem.member($0.id)) }
                } else {
                    caption("불러오는 중…")
                }
            }
            // 원두 색인: 유형 · 로스터리 · 원산지를 소제목 아래 들여쓰기 (전체 원두의 필터)
            Section("원두 색인") {
                caption("유형")
                child(Label("싱글 오리진", systemImage: "leaf").badge(beans.filter { !$0.isBlend }.count)).tag(SidebarItem.kind(false))
                child(Label("블렌드", systemImage: "square.stack.3d.up").badge(beans.filter(\.isBlend).count)).tag(SidebarItem.kind(true))
                let roasters = counts(\.roaster)
                if !roasters.isEmpty {
                    caption("로스터리")
                    ForEach(roasters, id: \.name) { r in child(Label(r.name, systemImage: "storefront").badge(r.count)).tag(SidebarItem.roaster(r.name)) }
                }
                let countries = countryCounts
                if !countries.isEmpty {
                    caption("원산지")
                    ForEach(countries, id: \.name) { c in child(Text(flagged(c.name)).badge(c.count)).tag(SidebarItem.country(c.name)) }
                }
                // 배전도: 라이트 → 베리 다크 순, 원두가 있는 단계만 (웹 사이드바와 같음)
                let levels = BeanOptions.roastLevels.flatMap(\.options).map(\.name).map { level in (name: level, count: beans.filter { $0.roastLevel == level }.count) }.filter { $0.count > 0 }
                if !levels.isEmpty {
                    caption("배전도")
                    ForEach(levels, id: \.name) { l in child(Text(l.name).badge(l.count)).tag(SidebarItem.roast(l.name)) }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: Theme.s8) {
                SyncStatusView()
                SettingsLink { Label("설정", systemImage: "gearshape") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.s12)
            .background(.bar)   // 투명하면 스크롤된 목록이 푸터 밑으로 비친다
            .overlay(alignment: .top) { Divider() }
        }
    }

    /// 사이드바 하위 항목: 한 단계 들여쓰기
    private func child<V: View>(_ view: V) -> some View { view.padding(.leading, Theme.s24) }
    /// 선택되지 않는 소제목 행
    private func caption(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, Theme.s4).selectionDisabled()
    }

    private func recipeCount(_ iced: Bool?) -> Int {
        let servings: [Bool] = iced.map { [$0] } ?? [false, true]
        return beans.reduce(0) { total, bean in total + servings.reduce(0) { $0 + bean.recipeCards(iced: $1).count } }
    }

    @ViewBuilder private var content: some View {
        if let member {
            Group {
                // 받기 전엔 목록을 만들지 않는다 — macOS List가 빈 채로 그려진 뒤 늦게 들어온 행은 높이가 눌려 한 줄로 잘림(0.9.9 실측)
                if team.beans[member.id] != nil { BeanListColumn(beans: filteredBeans, selection: $bean, search: search) } else { Color.clear }
            }
                .searchable(text: $search, prompt: "원두, 로스터리, 원산지, 가공, 컵노트")
                .navigationTitle(title)
                .navigationSubtitle("\(filteredBeans.count)개 원두 · 보기 전용")
                .safeAreaInset(edge: .top) { TeamSkippedNote(count: team.skipped[member.id] ?? 0) }
                .overlay { TeamStatus(team: team, member: member) }
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        SortMenu()
                        // 내 동기화(오른쪽 원형 화살표)와 같은 아이콘이라 둘이 구분되지 않았다 → 받기 아이콘 + 글자
                        Button("다시 받기", systemImage: "arrow.down.circle") { Task { bean = await team.reload(member, engine, showing: bean) } }
                            .labelStyle(.titleAndIcon)
                            .help("팀원 원두 다시 받기")
                    }
                }
                .environment(\.readOnly, true)
                .task(id: member.id) { await team.load(member, engine) }
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        } else if case .recipes(let iced) = current {
            RecipeListColumn(beans: beans, filter: iced, selection: $brew)
                .navigationTitle(title)
                .navigationSubtitle("\(recipeCount(iced))개 레시피")
                .overlay {
                    if recipeCount(iced) == 0 {
                        ContentUnavailableView("기준 레시피가 없어요", systemImage: "star",
                                               description: Text("원두 문서의 추출 기록에서 ★ 기준 레시피를 지정하면 여기에 모입니다."))
                    }
                }
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        } else {
            BeanListColumn(beans: filteredBeans, selection: $bean, search: search)
                .searchable(text: $search, prompt: "원두, 로스터리, 원산지, 가공, 컵노트")
                .navigationTitle(title)
                .navigationSubtitle("\(filteredBeans.count)개 원두")
                .overlay {
                    if beans.isEmpty {
                        ContentUnavailableView("원두를 추가해보세요", systemImage: "cup.and.saucer",
                                               description: Text("⌘N 또는 툴바 + 로 첫 원두를 기록합니다."))
                    } else if current == .liked, filteredBeans.isEmpty {
                        NoLikedBeans()
                    }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        SortMenu()
                        Button("AI로 만들기", systemImage: "sparkles") { AIJob.shared.open = true }
                            .help("판매 페이지 링크·사진으로 AI 레시피 만들기")
                        Button("가져오기", systemImage: "doc.on.clipboard") { importClipboard() }
                            .keyboardShortcut("v", modifiers: [.command, .shift])
                            .help("클립보드의 ChatGPT JSON 가져오기 (⇧⌘V)")
                        Button("추가", systemImage: "plus") { showingForm = true }
                            .keyboardShortcut("n")
                            .help("새 원두 (⌘N)")
                    }
                }
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        }
    }

    private var detail: some View {
        Group {
            if isRecipes {
                if let brew, !brew.isDeleted {
                    DripperBrewCard(brew: brew).id(brew)
                } else {
                    ContentUnavailableView("레시피를 선택하세요", systemImage: "timer")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)   // 빈 상세도 크림 캔버스
                }
            } else if let bean, !bean.isDeleted {
                // 팀원 원두는 그 팀원 메모리 저장소의 컨텍스트로, 보기 전용(내 저장소 원두가 아니면 — 새로고침 중 팀원 목록이 비어도)
                NavigationStack { BeanDetailView(bean: bean) }.id(bean)
                    .modelContext(bean.modelContext ?? context)
                    .environment(\.readOnly, bean.modelContext !== context)
                    .environment(\.teammateName, member?.name ?? "")
            } else {
                ContentUnavailableView("원두를 선택하세요", systemImage: "cup.and.saucer")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)   // 빈 상세도 크림 캔버스
            }
        }
        // 상세 열에 항목이 하나는 있어야 가운데 열의 +/가져오기가 그 열 위에 고정된다 (없으면 macOS가 오른쪽으로 합쳐 버림)
        .toolbar { ToolbarItem(placement: .automatic) { SyncStatusView(compact: true) } }
    }

    private func importClipboard() {
        switch ClipboardImport.run(into: context, existing: beans) {
        case .success(let imported): item = .beans; bean = imported
        case .failure(let error): importError = error.message
        }
    }

    #if DEBUG
    /// 접근성 권한 없이 스크린샷 검증용: -debugWindow 1000x640 · -debugSidebar recipes · -debugSettings
    private func debugHooks() async {
        let args = CommandLine.arguments
        try? await Task.sleep(for: .milliseconds(600))
        if let mode = debugArg("-debugAppearance") { NSApp.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua) }
        if args.contains("-debugWindow") { NSApp.activate() }   // 스크린샷이 비활성 창(회색 툴바)으로 찍히지 않게
        if let i = args.firstIndex(of: "-debugWindow"), i + 1 < args.count {
            let parts = args[i + 1].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2, let window = NSApp.windows.first(where: { $0.isVisible }) {
                window.setContentSize(NSSize(width: parts[0], height: parts[1]))
            }
        }
        if let i = args.firstIndex(of: "-debugSidebar"), i + 1 < args.count, args[i + 1] == "recipes" {
            item = .recipes(nil)
            brew = (debugBean(in: beans) ?? beans.first)?.favoriteBrew(iced: true)
        } else if let target = debugBean(in: beans) {
            bean = target
        }
        if args.contains("-debugSettings") { openSettings() }
    }
    #endif
}

/// 동기화 상태. compact = 툴바 아이콘(툴팁에 상세), 아니면 사이드바 푸터 한 줄. 클릭하면 지금 동기화. notConfigured면 숨김.
struct SyncStatusView: View {
    @Environment(\.syncEngine) private var engine
    var compact = false

    var body: some View {
        if let engine, engine.state != .notConfigured {
            if compact {
                Button { engine.requestSync() } label: {
                    if engine.state == .syncing { ProgressView().controlSize(.small) } else { Label(text(engine), systemImage: icon(engine)) }
                }
                .labelStyle(.iconOnly)
                .help("\(text(engine)) — 클릭하면 지금 동기화")
                .disabled(engine.state == .syncing || engine.state == .signedOut)
            } else {
                Button { engine.requestSync() } label: {
                    HStack(spacing: 6) {
                        if engine.state == .syncing { ProgressView().controlSize(.small) } else { Image(systemName: icon(engine)) }
                        Text(text(engine)).lineLimit(1)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("클릭하면 지금 동기화")
                .disabled(engine.state == .syncing || engine.state == .signedOut)
            }
        }
    }

    private func icon(_ engine: SyncEngine) -> String {
        if case .error = engine.state { "exclamationmark.triangle" } else { "arrow.triangle.2.circlepath" }
    }

    private func text(_ engine: SyncEngine) -> String {
        switch engine.state {
        case .syncing: "동기화 중…"
        case .idle: engine.lastSyncAt.map { "동기화됨 · " + $0.relativeKorean } ?? "아직 동기화 안 됨"
        case .signedOut: "로그인 필요"
        case .error(let message): compact ? "동기화 오류: " + message : message
        case .notConfigured: ""
        }
    }
}
#endif
