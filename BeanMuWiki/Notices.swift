import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// 업데이트 공지 — 웹 호스팅의 notices.json(웹·앱 공용, 최신이 앞). 2026-12-10 사용자 요청 "업데이트 모달로 공지할 수 있게".
/// date·body는 비어도 보여 준다(웹은 id·title만 있으면 보임 — 하나가 덜 채워졌다고 전체를 버리지 않게). minBuild는 앱 전용(그 CFBundleVersion부터)
struct Notice: Decodable, Identifiable, Equatable {
    let id: String, title: String
    var date: String?, body: String?, minBuild: Int?
}

enum Notices {
    /// 시트 한 번 분량: 보여 줄 것 + 받은 전체(닫을 때 '봤음' 기록용)
    struct Batch: Identifiable { let shown, feed: [Notice]; var id: [String] { shown.map(\.id) } }

    static let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0

    /// 이 빌드에서 보일 것(minBuild가 더 큰 건 다음 버전 소식)
    static func eligible(_ all: [Notice], build: Int) -> [Notice] { all.filter { ($0.minBuild ?? 0) <= build } }

    /// 켤 때 띄울 것 — 웹 noticesToShow와 같은 규칙: 본 기록이 없으면(새 설치) 가장 새 것 하나만(지난 소식이 쌓이지 않게), 있으면 안 본 것 최대 3개
    static func unseen(_ all: [Notice], seen: [String]?, build: Int) -> [Notice] {
        let e = eligible(all, build: build)
        guard let seen else { return Array(e.prefix(1)) }
        return Array(e.filter { !seen.contains($0.id) }.prefix(3))
    }

    /// 닫은 뒤 저장할 본 id = 기존 + 이 빌드에서 보일 공지 전부(웹과 같음 — 3개 넘게 밀려 있어도 다음에 또 뜨지 않게)
    static func dismissed(_ all: [Notice], seen: [String]?, build: Int) -> [String] {
        let old = seen ?? []
        return old + eligible(all, build: build).map(\.id).filter { !old.contains($0) }
    }

    #if DEBUG
    /// `-debugNotice`: 네트워크·본 기록 없이 샘플 하나(UI 테스트·스크린샷). 본 기록도 쓰지 않는다 — 시뮬레이터 UserDefaults는 -inMemory여도 남는다
    static let debug = CommandLine.arguments.contains("-debugNotice")
    static let sample = Notice(id: "debug", title: "내 장비는 이제 설정에서", date: "2026-12-10",
                               body: "**설정 › 내 장비**에서 드리퍼·그라인더를 고르면\n• 레시피 카드에 내 그라인더 값이 먼저 보이고\n• **AI로 만들기**의 기본 선택이 됩니다.")
    #else
    static let debug = false
    #endif

    private static let key = "notice.seenIDs"
    static var seenIDs: [String]? {
        get { debug ? nil : UserDefaults.standard.stringArray(forKey: key) }
        set { if !debug { UserDefaults.standard.set(newValue, forKey: key) } }
    }

    /// 캐시 없이 받는다. 배포 전(404)·오프라인·깨진 JSON이면 조용히 빈 목록
    static func fetch() async -> [Notice] {
        #if DEBUG
        if debug { return [sample] }
        #endif
        let req = URLRequest(url: AIRecipe.site.appending(path: "notices.json"), cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (data, res) = try? await URLSession.shared.data(for: req), (res as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return parse(data)
    }

    /// `{"notices": [...]}` → 공지. 모양이 다르면(배포 전 호스팅이 index.html을 돌려주는 등) 빈 목록
    static func parse(_ data: Data) -> [Notice] {
        struct Feed: Decodable { let notices: [Notice] }
        return (try? JSONDecoder().decode(Feed.self, from: data))?.notices ?? []
    }

    /// 다른 시트·알림이 떠 있나 — SwiftUI엔 '뭔가 떠 있음'을 묻는 API가 없어 창으로 본다
    static var presenting: Bool {
        #if os(iOS)
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).contains { $0.rootViewController?.presentedViewController != nil }
        #else
        NSApp.windows.contains { $0.attachedSheet != nil }
        #endif
    }
}

/// '새로워진 점' 시트. 어떻게 닫든(확인·끌어내림) 받은 공지 전부를 본 것으로
struct NoticeSheet: View {
    let batch: Notices.Batch
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach(batch.shown) { n in
                    Section {
                        VStack(alignment: .leading, spacing: Theme.s8) {
                            Text(n.title).font(.headline)
                            if let date = n.date { Text(date).font(.caption).foregroundStyle(Color.muted).monospacedDigit() }
                            if let body = n.body { Text(body.memoAttributed).lineSpacing(3) }
                        }
                        .padding(.vertical, Theme.s4)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("새로워진 점")
            #if os(iOS)
            .toolbarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("확인") { dismiss() }.accessibilityIdentifier("noticeOK") }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 480)
        #endif
        .onDisappear { Notices.seenIDs = Notices.dismissed(batch.feed, seen: Notices.seenIDs, build: Notices.build) }
    }
}

extension View {
    /// 켤 때 한 번 안 본 공지를 띄운다. 앱 루트(iOS TabView·Mac MacRootView)에 한 번만 붙인다
    func noticeHost() -> some View { modifier(NoticeHost()) }
}

private struct NoticeHost: ViewModifier {
    @Environment(\.syncEngine) private var engine
    @State private var batch: Notices.Batch?
    private static var checked = false   // 켤 때 한 번(Mac 창을 닫았다 다시 열어도 또 받지 않게)

    func body(content: Content) -> some View {
        content
            .sheet(item: $batch) { NoticeSheet(batch: $0) }
            .task {
                // 동기화가 꺼진 실행(-inMemory UI 테스트)에선 완전히 끈다 — 켤 때 뜨는 시트가 모든 UI 테스트를 막는다
                guard !Self.checked, Notices.debug || engine?.enabled == true else { return }
                Self.checked = true
                let feed = await Notices.fetch()
                let shown = Notices.unseen(feed, seen: Notices.seenIDs, build: Notices.build)
                guard !shown.isEmpty else { return }
                // 다른 시트(AI로 만들기·설정·편집) 위에 겹치지 않게 닫힐 때까지 미룬다
                do { while AIJob.shared.open || Notices.presenting { try await Task.sleep(for: .seconds(1)) } } catch { return }
                batch = .init(shown: shown, feed: feed)
            }
    }
}
