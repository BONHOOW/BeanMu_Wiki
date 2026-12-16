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
    /// 구조화된 공지(0.9.13~): 요약 한 줄 · 소제목별 항목(이름·설명·어디서) · 맨 아래 안내. 없으면 body를 그대로 — 글 한 덩어리라 읽기 어렵다는 피드백(2026-12-10)
    var summary: String?, sections: [Section]?, note: String?
    struct Section: Decodable, Equatable { let title: String; var items: [Item] = [] }
    struct Item: Decodable, Equatable { let title: String; var text: String?, path: String? }

    /// "2026-12-10" → "12월 10일"
    var dateLabel: String? {
        guard let date else { return nil }
        let p = date.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? "\(p[1])월 \(p[2])일" : date
    }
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
                               body: "**설정 › 내 장비**에서 드리퍼·그라인더를 고르면\n• 레시피 카드에 내 그라인더 값이 먼저 보이고\n• **AI로 만들기**의 기본 선택이 됩니다.",
                               summary: "12월 10일 업데이트 소식이에요.",
                               sections: [.init(title: "레시피 보기", items: [
                                   .init(title: "내 그라인더 값 먼저", text: "레시피 카드에 내 그라인더 값이 크게 보이고, 나머지는 '다른 그라인더'로 접혀요.", path: "설정 › 내 장비"),
                                   .init(title: "AI로 만들기는 요청마다 장비 선택", text: "'이번 요청 장비'에서 고른 그라인더 값이 레시피에 모두 들어가요.")])],
                               note: "맥 앱은 메뉴의 '업데이트 확인…'으로 최신 버전을 받을 수 있어요.")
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
        if debug { return [sample, Notice(id: "debug-old", title: "지난 공지", date: "2026-12-01", body: "지난 공지 내용")] }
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
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.s24) {
                    ForEach(batch.shown) { n in
                        if n.id != batch.shown.first?.id { Divider().overlay(Color.hairline) }
                        NoticeView(notice: n, open: n.id == batch.shown.first?.id)
                    }
                }
                .padding(Theme.s24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.canvas)
            .navigationTitle("새로워진 점")
            #if os(iOS)
            .toolbarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("확인") { dismiss() }.accessibilityIdentifier("noticeOK") }
            }
        }
        #if os(macOS)
        .frame(width: 560, height: 640)
        #endif
        .onDisappear { Notices.seenIDs = Notices.dismissed(batch.feed, seen: Notices.seenIDs, build: Notices.build) }
    }
}

/// 공지 한 건: 날짜·큰 제목·요약 → 소제목마다 카드(항목 이름 굵게 · 설명 · '어디서') → 맨 아래 안내. sections가 없으면 body(예전 형식).
/// 가장 새 공지만 펼치고 지난 공지는 날짜·제목만(사용자 요청 2026-12-16) — 머리를 누르면 펼침·접힘. 웹 NoticeItem과 같음
struct NoticeView: View {
    let notice: Notice
    @State var open: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s24) {
            VStack(alignment: .leading, spacing: 6) {
                Button { open.toggle() } label: {
                    HStack(spacing: Theme.s12) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let date = notice.dateLabel { Text(date).font(.caption.weight(.semibold)).foregroundStyle(Color.brand) }
                            Text(notice.title).font(open ? .title2.bold() : .body.weight(.semibold)).foregroundStyle(Color.ink)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "펼쳐짐" : "접힘")
                if open, let summary = notice.summary { Text(summary).font(.subheadline).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
            }
            if open { content }
        }
    }

    @ViewBuilder private var content: some View {
        if let sections = notice.sections, !sections.isEmpty {
            ForEach(sections.indices, id: \.self) { i in section(sections[i]) }
        } else if let body = notice.body {
            Text(body.memoAttributed).lineSpacing(4).foregroundStyle(Color.ink)
        }
        if let note = notice.note {
            Label { Text(note.memoAttributed) } icon: { Image(systemName: "info.circle") }
                .font(.footnote).foregroundStyle(Color.ink)
                .padding(Theme.s12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.cardTint, in: .rect(cornerRadius: Theme.chip))
        }
    }

    private func section(_ s: Notice.Section) -> some View {
        VStack(alignment: .leading, spacing: Theme.s8) {
            Text(s.title).font(.headline).foregroundStyle(Color.ink)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(s.items.indices, id: \.self) { j in
                    if j > 0 { Divider().overlay(Color.hairline) }
                    item(s.items[j])
                }
            }
            .background(Color.card, in: .rect(cornerRadius: Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.card).strokeBorder(Color.hairline))
        }
    }

    private func item(_ it: Notice.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(it.title).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
            if let text = it.text { Text(text.memoAttributed).font(.subheadline).foregroundStyle(Color.ink.opacity(0.8)).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
            if let path = it.path {
                Label(path, systemImage: "arrow.turn.down.right").font(.caption.weight(.medium)).foregroundStyle(Color.brand)
            }
        }
        .padding(.horizontal, Theme.s16).padding(.vertical, Theme.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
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
