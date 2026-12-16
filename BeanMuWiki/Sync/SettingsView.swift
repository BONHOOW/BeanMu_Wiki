import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// 설정: Google 동기화 + 내 장비 + JSON 백업(내보내기·공유·가져오기) + 업데이트 소식·피드백. iOS는 시트, macOS는 설정 창(⌘,).
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.syncEngine) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var exportDoc: SnapshotDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var shareURL: URL?
    @State private var message: String?
    @State private var equipmentTried = false   // 계정 장비 받기를 해 봤나(못 받았으면 '불러오지 못함')
    @State private var notices: Notices.Batch?

    /// 파일명용 yyyyMMdd (현지 시간대)
    private var dateStamp: String { Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.omitted)) }
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "BeanWiki \(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"
    }

    var body: some View {
        #if os(macOS)
        // macOS 26의 설정 창은 기본 배경이 반투명(유리)이라 뒤 창이 비친다 → 캔버스 색으로 불투명하게
        form.formStyle(.grouped).frame(width: 480, height: 600).navigationTitle("설정")
            .containerBackground(Color.canvas, for: .window)
        #else
        NavigationStack {
            form
                .navigationTitle("설정")
                .toolbarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        #endif
    }

    private var form: some View {
        Form {
            Section {
                googleRows
            } header: {
                Text("Google 동기화")
            } footer: {
                Text("원두·기록·사진을 이 계정의 Drive 앱 데이터 영역에 저장해 같은 계정으로 로그인한 기기끼리 맞춥니다. 웹 빈위키에 초대된 계정이면 웹과도 원두·기록을 맞춥니다(사진 제외).")
            }
            Section {
                equipmentRows
            } header: {
                Text("내 장비")
            } footer: {
                Text("레시피 카드에 내 그라인더 값을 먼저 보여 주고, AI로 만들기의 기본 선택이 됩니다.")
            }
            Section {
                Button("내보내기…", systemImage: "square.and.arrow.up") { export() }
                    .accessibilityIdentifier("exportBackup")
                if let shareURL {
                    ShareLink(item: shareURL) { Label("AirDrop / 공유", systemImage: "square.and.arrow.up") }
                }
                Button("백업 파일 가져오기…", systemImage: "square.and.arrow.down.on.square") { importing = true }
                    .accessibilityIdentifier("importBackup")
            } header: {
                Text("JSON 백업")
            } footer: {
                VStack(alignment: .leading, spacing: Theme.s12) {
                    Text("원두·기록 전체를 JSON 파일로 저장하거나 불러옵니다. 같은 항목은 더 최근 수정본이 남고, 사진은 포함되지 않습니다.")
                    Text(version)
                }
            }
            Section {
                #if os(macOS)
                CheckForUpdatesView()   // 메뉴 막대에만 있어 못 찾음(사용자 제보 2026-12-16 "업데이트확인이 없다")
                #endif
                Button("업데이트 소식", systemImage: "sparkles") { Task { await showNotices() } }
                    .accessibilityIdentifier("showNotices")
                Link(destination: URL(string: "https://beanmuwiki-bf8c7.web.app/#/feedback")!) {
                    Label("피드백 남기기", systemImage: "bubble.left.and.text.bubble.right")
                }
            } footer: {
                Text("불편한 점·바라는 기능을 웹 피드백 탭에 남기면 확인해 답해요.")
            }
        }
        .sheet(item: $notices) { NoticeSheet(batch: $0) }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json,
                      defaultFilename: "BeanWiki-\(dateStamp)") { result in
            if case .failure(let error) = result { message = "내보내기 실패: \(error.localizedDescription)" }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { importFile($0) }
        .alert("설정", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
        } message: { Text(message ?? "") }
        .task(id: engine?.auth.isSignedIn) {
            // 열 때·로그인할 때마다 계정 장비를 새로 받는다 — 웹에서 바꾼 값이 보이게(loadEquipmentIfNeeded는 한 번 받으면 다시 안 받음)
            equipmentTried = false
            await AIJob.shared.loadEquipment(TeamStore.auth(engine))
            equipmentTried = true
        }
        .task {
            prepareShareURL()
            #if DEBUG
            // `-debugSignIn`: 클릭 없이 로그인 흐름을 시작하고 결과를 stderr로 (Mac 진단용)
            if CommandLine.arguments.contains("-debugSignIn"), let engine {
                try? await Task.sleep(for: .seconds(1.5))
                do { try await engine.signIn(); debugLog("debugSignIn: OK \(engine.auth.email ?? "")") }
                catch { debugLog("debugSignIn: FAILED \(error) — \(error.localizedDescription)"); message = error.localizedDescription }
            }
            #endif
        }
    }

    @ViewBuilder private var googleRows: some View {
        if let engine { rows(for: engine) } else { Text("동기화 엔진을 사용할 수 없습니다.").foregroundStyle(.secondary) }
    }

    @ViewBuilder private func rows(for engine: SyncEngine) -> some View {
        switch engine.state {
        case .notConfigured:
            Text("Google 클라이언트 ID가 설정되지 않았습니다. GoogleAuth.swift의 GoogleConfig.clientID에 콘솔에서 만든 iOS 클라이언트 ID를 넣으세요.")
                .foregroundStyle(.secondary)
        case .signedOut:
            Button("Google 계정으로 로그인", systemImage: "person.crop.circle") {
                Task { do { try await engine.signIn() } catch AuthError.cancelled {} catch { message = error.localizedDescription } }
            }
            .accessibilityIdentifier("googleSignIn")
        default:
            LabeledContent("계정") {
                Label(engine.auth.email ?? "", systemImage: "person.crop.circle").labelStyle(.titleAndIcon)
            }
            LabeledContent("마지막 동기화", value: engine.lastSyncAt?.relativeKorean ?? "없음")
            LabeledContent("상태") {
                switch engine.state {
                case .syncing: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("동기화 중…") }.foregroundStyle(.secondary)
                case .error(let text): Text(text).foregroundStyle(.red)
                default: Text("동기화됨").foregroundStyle(.secondary)
                }
            }
            Button("지금 동기화", systemImage: "arrow.triangle.2.circlepath") { engine.requestSync() }
                .disabled(engine.state == .syncing)
                .accessibilityIdentifier("syncNow")
            Button("로그아웃", role: .destructive) { Task { await engine.signOut() } }
        }
    }

    /// 내 장비 = 계정 값(웹 회원 문서, 웹·앱 공용). TeamStore.auth: -inMemory UI 테스트에선 네트워크 없이 로그인 전 모양.
    /// 로그인 전엔 한 줄로만 — 칩 격자가 아래 백업 버튼을 화면 밖으로 밀지 않게
    @ViewBuilder private var equipmentRows: some View {
        if let auth = TeamStore.auth(engine) {
            if let e = AIJob.shared.equipment {
                EquipmentChips(title: "드리퍼", hint: "\(e.drippers.count)/\(AIRecipe.maxDrippers) · AI 레시피는 드리퍼마다 ICED·HOT",
                               all: AIRecipe.drippers, selected: e.drippers, max: AIRecipe.maxDrippers) {
                    saveEquipment(.init(drippers: $0, grinders: e.grinders), auth)
                }
                EquipmentChips(title: "그라인더", hint: "레시피 카드에 이 값을 먼저", all: AIRecipe.grinders, selected: e.grinders, max: AIRecipe.grinders.count) {
                    saveEquipment(.init(drippers: e.drippers, grinders: $0), auth)
                }
            } else if equipmentTried {
                Text("내 장비를 불러오지 못했습니다. 네트워크를 확인하고 설정을 다시 열어 주세요.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: Theme.s8) { ProgressView().controlSize(.small); Text("불러오는 중…").foregroundStyle(.secondary) }
            }
        } else {
            Label("Google 로그인하면 설정할 수 있어요", systemImage: "lock").foregroundStyle(.secondary)
        }
    }

    private func saveEquipment(_ e: AIRecipe.Equipment, _ auth: GoogleAuth) {
        Task {
            do { try await AIJob.shared.setEquipment(e, auth) }
            catch { message = "내 장비를 저장하지 못했습니다. 네트워크를 확인해 주세요. 웹 빈위키에 한 번도 들어가지 않은 계정이면 웹에 먼저 로그인해야 저장됩니다." }
        }
    }

    /// 지난 공지 다시 보기 — 본 기록과 상관없이 이 빌드의 최신 3개(켤 때 닫은 것도 다시 읽게)
    private func showNotices() async {
        let feed = await Notices.fetch()
        let shown = Array(Notices.eligible(feed, build: Notices.build).prefix(3))
        if shown.isEmpty { message = "아직 소식이 없어요." } else { notices = .init(shown: shown, feed: feed) }
    }

    private func export() {
        do {
            exportDoc = SnapshotDocument(data: try Snapshot.make(from: context).encoded())
            exporting = true
        } catch { message = "내보내기 실패: \(error.localizedDescription)" }
    }

    /// AirDrop·공유용 임시 파일. 화면을 열 때 한 번 만든다.
    private func prepareShareURL() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BeanWiki-\(dateStamp).json")
        if let data = try? Snapshot.make(from: context).encoded(), (try? data.write(to: url, options: .atomic)) != nil {
            shareURL = url
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            let report = try Snapshot.decode(Data(contentsOf: url)).merge(into: context)
            message = "가져오기 완료: \(report.summary)"
        } catch {
            message = "가져오기 실패: \(error.localizedDescription)"
        }
    }
}

extension Date {
    /// "17분 전" — 앱 문구가 모두 한국어라 시스템 로캘과 무관하게 한국어로 고정
    var relativeKorean: String { formatted(.relative(presentation: .named).locale(Locale(identifier: "ko_KR"))) }
}
