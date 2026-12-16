import SwiftUI
import SwiftData

/// 팀원 원두 보기(읽기 전용) — 2026-12-10 사용자 요청 "앱에서도 다른 팀원 원두 볼 수 있게".
/// 웹 회원 목록과 고른 팀원의 원두 문서를 받아 팀원마다 따로 둔 메모리 저장소에 넣고, 내 원두 화면을 보기 전용(readOnly)으로 쓴다.
/// 내 저장소에 넣지 않는 이유: Snapshot.make가 내 저장소 전체를 웹·드라이브에 올려 팀원 원두가 내 것으로 퍼진다.
/// 저장(save)도 하지 않는다: SyncEngine이 모든 컨텍스트의 didSave를 보고 동기화를 건다.
@MainActor @Observable final class TeamStore {
    private(set) var members: [FirestoreSync.Member]?
    private(set) var beans: [String: [Bean]] = [:]
    private(set) var skipped: [String: Int] = [:]
    var error: String?
    // ponytail: 새로고침마다 저장소를 새로 만들고 옛것도 붙잡아 둔다 — 화면에 남은 옛 원두가 해제된 저장소를 읽으면 앱이 죽음(SyncTests makeContainer 주석). 원두 수십 개라 앱이 켜진 동안 둬도 작다
    private var keep: [(ModelContainer, ModelContext)] = []

    /// `-seedTeam`(DEBUG): 로그인 없이 '테스트 팀원' 한 명과 -seed 샘플 원두 — 채워진 팀원 화면 검증용(UserJourneyTests)
    #if DEBUG
    static let seeded = CommandLine.arguments.contains("-seedTeam")
    #else
    static let seeded = false
    #endif

    /// 동기화와 같은 조건(UI 테스트 -inMemory면 네트워크 안 씀)
    static func auth(_ engine: SyncEngine?) -> GoogleAuth? {
        guard let engine, engine.enabled, GoogleConfig.isConfigured, engine.auth.isSignedIn else { return nil }
        return engine.auth
    }
    static func ready(_ engine: SyncEngine?) -> Bool { seeded || auth(engine) != nil }

    func loadMembers(_ engine: SyncEngine?) async {
        if Self.seeded { members = [.init(id: "seed", name: "테스트 팀원", beanCount: 2)]; return }
        guard let auth = Self.auth(engine) else { members = nil; beans = [:]; return }   // 로그아웃·계정 변경: 지난 팀원 원두를 치움
        do { members = try await FirestoreSync.members(auth: auth); error = nil }
        catch let e where !Self.cancelled(e) { error = Self.message(e) }
        catch {}
    }

    /// 처음 열 때만 받는다. force = 새로고침
    func load(_ member: FirestoreSync.Member, _ engine: SyncEngine?, force: Bool = false) async {
        error = nil
        guard force || beans[member.id] == nil else { return }
        do {
            let container = try ModelContainer(for: Bean.self, Tombstone.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let context = ModelContext(container)
            context.autosaveEnabled = false
            if Self.seeded {
                #if DEBUG
                context.seedSample(); skipped[member.id] = 1
                #endif
            } else {
                guard let auth = Self.auth(engine) else { return }
                let got = try await FirestoreSync.beans(of: member.id, auth: auth)
                Self.insert(got.beans, into: context); skipped[member.id] = got.skipped
            }
            keep.append((container, context))
            beans[member.id] = try context.fetch(FetchDescriptor<Bean>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            error = nil
        }
        // 팀원을 바꿔 누르면 앞 요청은 취소된다 — 그걸 오류로 띄우면 다음 팀원 목록이 '불러오지 못했어요'에 가려짐
        catch let e where !Self.cancelled(e) { error = Self.message(e) }
        catch {}
    }

    private static func cancelled(_ error: Error) -> Bool {
        Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    /// 새로고침(회원 목록·그 팀원 원두). 보던 원두는 새 저장소의 같은 원두로 돌려준다
    func reload(_ member: FirestoreSync.Member, _ engine: SyncEngine?, showing bean: Bean?) async -> Bean? {
        let uuid = bean?.uuid
        await loadMembers(engine)
        await load(member, engine, force: true)
        return uuid.flatMap { id in beans[member.id]?.first { $0.uuid == id } }
    }

    /// Snapshot.merge의 새 원두 경로와 같지만 save하지 않는다
    @discardableResult static func insert(_ dtos: [Snapshot.BeanDTO], into context: ModelContext) -> [Bean] {
        dtos.map { dto in
            let bean = Bean(); bean.uuid = dto.uuid; bean.createdAt = dto.createdAt; bean.updatedAt = dto.updatedAt
            dto.apply(to: bean); dto.applyMark(to: bean); context.insert(bean)
            for b in dto.brews {
                let brew = Brew(); brew.uuid = b.uuid; brew.updatedAt = b.updatedAt; b.apply(to: brew)
                context.insert(brew); brew.bean = bean
            }
            return bean
        }
    }

    static func message(_ error: Error) -> String {
        if let e = error as? AIRecipe.HTTPFailure { return e.status == 403 ? "웹 빈위키에 초대된 계정이 아닙니다" : "HTTP \(e.status)" }
        if (error as? URLError)?.code == .notConnectedToInternet { return "오프라인" }
        return error.localizedDescription
    }
}

extension EnvironmentValues {
    /// 팀원 원두를 볼 때 true — 편집·기록·삭제·AI 맛 보정을 숨긴다(타이머는 그대로)
    @Entry var readOnly = false
    /// 보고 있는 팀원 이름 — 원두 문서 위 "OO의 원두 · 보기 전용" 띠. 모르면(Mac 새로고침 중) ""
    @Entry var teammateName = ""
}

/// 팀원 목록 행: 이름 · 원두 수
struct MemberRow: View {
    let member: FirestoreSync.Member
    var body: some View {
        Label { Text(member.name) } icon: { Image(systemName: "person.crop.circle") }
            .badge(Text("원두 \(member.beanCount)"))   // 숫자만이면 무엇의 수인지 안 보였다
    }
}

/// 팀원 원두 목록 위·빈 화면 안내. 로그인 안 됨 / 오류 / 불러오는 중 / 못 읽은 문서
struct TeamStatus: View {
    let team: TeamStore
    var member: FirestoreSync.Member?
    @Environment(\.syncEngine) private var engine
    @State private var showingSettings = false

    var body: some View {
        if !TeamStore.ready(engine) {
            ContentUnavailableView {
                Label("Google 로그인이 필요해요", systemImage: "person.2")
            } description: {
                Text("설정에서 웹 빈위키와 같은 Google 계정으로 로그인하면 팀원 원두를 볼 수 있어요.")
            } actions: {
                // 막다른 안내였다 → 바로 설정(로그인 버튼·오류 안내가 있는 곳)으로
                #if os(macOS)
                SettingsLink { Text("설정 열기") }
                #else
                Button("설정 열기") { showingSettings = true }
                    .buttonStyle(.borderedProminent).tint(.cta)
                    .sheet(isPresented: $showingSettings) { SettingsView() }
                #endif
            }
        } else if let error = team.error {
            ContentUnavailableView("불러오지 못했어요", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if let member {
            if team.beans[member.id] == nil {
                ProgressView()
            } else if team.beans[member.id]?.isEmpty == true {
                ContentUnavailableView("원두가 없어요", systemImage: "cup.and.saucer")
            }
        } else if team.members == nil {
            ProgressView()
        } else if team.members?.isEmpty == true {
            ContentUnavailableView("아직 다른 팀원이 없어요", systemImage: "person.2")
        }
    }
}

/// 못 읽은 문서가 있으면 목록 위에 한 줄
struct TeamSkippedNote: View {
    let count: Int
    var body: some View {
        if count > 0 {
            Text("원두 \(count)개는 형식이 달라 보여 줄 수 없어요").font(.caption).foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity).padding(.vertical, Theme.s4)
        }
    }
}

#if os(iOS)
/// iPhone/iPad '팀원' 탭: 팀원 → 그 사람 원두 → 원두 문서(보기 전용). Mac은 MacRootView 사이드바의 '팀원' 구역
struct TeamView: View {
    @Environment(\.syncEngine) private var engine
    @State private var team = TeamStore()
    @State private var member: FirestoreSync.Member?
    @State private var bean: Bean?
    @State private var search = ""

    var body: some View {
        NavigationSplitView {
            List(team.members ?? [], selection: $member) { m in
                NavigationLink(value: m) { MemberRow(member: m) }
            }
            .navigationTitle("팀원")
            .overlay { TeamStatus(team: team) }
            .refreshable { await team.loadMembers(engine) }
            .task(id: engine?.auth.isSignedIn) { await team.loadMembers(engine) }
        } content: {
            if let member {
                Group {
                    // 받기 전엔 목록을 만들지 않는다(MacRootView와 같은 이유)
                    if let list = team.beans[member.id] { BeanListColumn(beans: list, selection: $bean, search: search) } else { Color.clear }
                }
                    .searchable(text: $search, prompt: "원두, 로스터리, 원산지, 가공, 컵노트")
                    .navigationTitle(member.name)
                    .navigationSubtitle("보기 전용")
                    .safeAreaInset(edge: .top) { TeamSkippedNote(count: team.skipped[member.id] ?? 0) }
                    .overlay { TeamStatus(team: team, member: member) }
                    .toolbar { SortMenu() }
                    .refreshable { bean = await team.reload(member, engine, showing: bean) }
                    .task(id: member.id) { await team.load(member, engine) }
            } else {
                ContentUnavailableView("팀원을 선택하세요", systemImage: "person.2")
            }
        } detail: {
            if let bean, !bean.isDeleted, let context = bean.modelContext {
                NavigationStack { BeanDetailView(bean: bean) }.id(bean).modelContext(context)
            } else {
                ContentUnavailableView("원두를 선택하세요", systemImage: "cup.and.saucer")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)
            }
        }
        .environment(\.readOnly, true)
        .environment(\.teammateName, member?.name ?? "")
        .onChange(of: member) { bean = nil }
    }
}
#endif
