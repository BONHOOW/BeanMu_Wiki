import Testing
import Foundation
import SwiftData
@testable import BeanMuWiki

/// 스냅샷 직렬화와 LWW 병합. 날짜는 초 단위 정수로 만들어 인코딩 반올림 영향을 없앤다
@MainActor
struct SyncTests {
    let t0 = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded() - 3600)   // 90일 tombstone TTL 안쪽

    private func snapshot(beans: [Snapshot.BeanDTO] = [], tombstones: [Snapshot.TombstoneDTO] = []) -> Snapshot {
        Snapshot(device: "test", beans: beans, tombstones: tombstones)
    }

    @Test func snapshotRoundTrip() throws {
        let a = try makeContainer(); let ctxA = a.mainContext
        let bean = Bean(name: "Kenya AA"); bean.roaster = "Fritz"; bean.cupNotes = ["자몽", "흑설탕"]; bean.memo = "m"; bean.isBlend = true
        bean.photo = Data([1, 2, 3]); bean.photoUpdatedAt = t0; ctxA.insert(bean)
        let hot = Brew(); hot.date = t0.addingTimeInterval(-100); hot.doseGrams = 15; hot.waterGrams = 240; hot.waterTempC = 93
        hot.steps = [PourStep(atSeconds: 0, grams: 45, note: "블룸"), PourStep(atSeconds: 165, grams: 240, note: "")]
        ctxA.insert(hot); hot.bean = bean
        let iced = Brew(); iced.date = t0; iced.isIced = true; iced.iceGrams = 100; iced.rating = 5; iced.variant = "연하게"; ctxA.insert(iced); iced.bean = bean
        bean.setFavorite(iced)
        let stone = Tombstone(uuid: UUID(), kind: "brew"); ctxA.insert(stone)

        let snap = try Snapshot.decode(try Snapshot.make(from: ctxA).encoded())
        #expect(snap.schemaVersion == 1 && snap.device == "iPhone" && snap.tombstones.count == 1)
        let dto = try #require(snap.beans.first)
        #expect(snap.beans.count == 1 && dto.hasPhoto && dto.brews.map(\.uuid) == [hot.uuid, iced.uuid])   // date 순
        #expect(abs(snap.latestChange.timeIntervalSince(stone.deletedAt)) < 0.001)

        let b = try makeContainer(); let ctxB = b.mainContext
        let report = try snap.merge(into: ctxB)
        #expect(report.beansAdded == 1 && report.brewsAdded == 2 && report.beansUpdated == 0 && report.brewsUpdated == 0)
        let copy = try #require(try ctxB.fetch(FetchDescriptor<Bean>()).first)
        #expect(copy.uuid == bean.uuid && copy.createdAt ~= bean.createdAt && copy.updatedAt ~= bean.updatedAt)
        #expect(copy.name == "Kenya AA" && copy.roaster == "Fritz" && copy.cupNotes == ["자몽", "흑설탕"] && copy.memo == "m" && copy.isBlend)
        #expect(try #require(copy.brews.first { $0.isIced }).variant == "연하게")
        #expect(copy.photo == nil && copy.photoUpdatedAt == nil)   // 사진은 엔진이 따로
        let copyHot = try #require(copy.brews.first { $0.uuid == hot.uuid })
        #expect(copyHot.bean === copy && copyHot.steps == hot.steps && copyHot.ratioText == "1:16" && copyHot.waterTempC == 93 && copyHot.date == hot.date)
        let copyIced = try #require(copy.brews.first { $0.uuid == iced.uuid })
        #expect(copyIced.isIced && copyIced.iceGrams == 100 && copyIced.rating == 5 && copyIced.isFavorite && copy.favoriteBrew(iced: true) === copyIced)
        #expect(try ctxB.fetch(FetchDescriptor<Tombstone>()).map(\.uuid) == [stone.uuid])
        #expect(try snap.merge(into: ctxB).summary == "변경 없음")   // 같은 스냅샷 재병합
    }

    @Test func mergeNewerRemoteWins() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let bean = Bean(name: "old"); bean.updatedAt = t0; ctx.insert(bean)
        var dto = Snapshot.BeanDTO(bean); dto.name = "new"; dto.updatedAt = t0.addingTimeInterval(60)
        let report = try snapshot(beans: [dto]).merge(into: ctx)
        #expect(bean.name == "new" && bean.updatedAt == dto.updatedAt && report.beansUpdated == 1 && report.beansAdded == 0)
    }

    @Test func mergeOlderRemoteIgnored() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let bean = Bean(name: "local"); bean.updatedAt = t0; ctx.insert(bean)
        var dto = Snapshot.BeanDTO(bean); dto.name = "remote"; dto.updatedAt = t0.addingTimeInterval(-60)
        #expect(try snapshot(beans: [dto]).merge(into: ctx).summary == "변경 없음")
        // 동률(같은 밀리초)은 어느 기기에서 합쳐도 같은 쪽이 남게 내용으로 정한다 — 인코딩이 작은 쪽은 짐
        dto.updatedAt = t0; dto.name = "a-remote"
        #expect(try snapshot(beans: [dto]).merge(into: ctx).summary == "변경 없음")
        #expect(bean.name == "local" && bean.updatedAt == t0)
        dto.name = "remote"
        #expect(try snapshot(beans: [dto]).merge(into: ctx).summary == "원두 1개 갱신")
        #expect(bean.name == "remote")
    }

    @Test func tombstoneDeletesWhenNewer() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let bean = Bean(name: "X"); bean.updatedAt = t0; ctx.insert(bean)
        let brew = Brew(); ctx.insert(brew); brew.bean = bean
        let keep = Bean(name: "K"); keep.updatedAt = t0; ctx.insert(keep)
        let keepBrew = Brew(); keepBrew.updatedAt = t0; ctx.insert(keepBrew); keepBrew.bean = keep
        let report = try snapshot(tombstones: [.init(uuid: bean.uuid, kind: "bean", deletedAt: t0.addingTimeInterval(60)),
                                               .init(uuid: keepBrew.uuid, kind: "brew", deletedAt: t0.addingTimeInterval(60))]).merge(into: ctx)
        #expect(report.beansDeleted == 1 && report.brewsDeleted == 1)
        #expect(try ctx.fetch(FetchDescriptor<Bean>()).map(\.uuid) == [keep.uuid])
        #expect(try ctx.fetchCount(FetchDescriptor<Brew>()) == 0)   // X의 기록은 cascade, K의 기록은 tombstone
        #expect(try ctx.fetchCount(FetchDescriptor<Tombstone>()) == 2)
    }

    @Test func tombstoneLosesToLaterEdit() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let bean = Bean(name: "X"); bean.updatedAt = t0.addingTimeInterval(60); ctx.insert(bean)
        let report = try snapshot(tombstones: [.init(uuid: bean.uuid, kind: "bean", deletedAt: t0)]).merge(into: ctx)
        #expect(report.beansDeleted == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<Bean>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<Tombstone>()) == 1)   // tombstone은 보관
    }

    @Test func tombstoneBlocksReinsert() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let bean = Bean(name: "X"); bean.updatedAt = t0
        let dto = Snapshot.BeanDTO(bean)
        let report = try snapshot(beans: [dto], tombstones: [.init(uuid: dto.uuid, kind: "bean", deletedAt: t0.addingTimeInterval(60))]).merge(into: ctx)
        #expect(report.beansAdded == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<Bean>()) == 0)
    }

    @Test func tombstonesDroppedAfter90Days() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let old = Tombstone(uuid: UUID(), kind: "bean"); old.deletedAt = .now.addingTimeInterval(-91 * 86400); ctx.insert(old)
        let fresh = Tombstone(uuid: UUID(), kind: "bean"); ctx.insert(fresh)
        #expect(try Snapshot.make(from: ctx).tombstones.map(\.uuid) == [fresh.uuid])
        _ = try snapshot().merge(into: ctx)
        #expect(try ctx.fetch(FetchDescriptor<Tombstone>()).map(\.uuid) == [fresh.uuid])
    }

    @Test func brewReparenting() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let x = Bean(name: "X"); let y = Bean(name: "Y"); ctx.insert(x); ctx.insert(y)
        let brew = Brew(); ctx.insert(brew); brew.bean = x
        var yDTO = Snapshot.BeanDTO(y); yDTO.brews = [Snapshot.BrewDTO(brew)]
        let report = try snapshot(beans: [yDTO]).merge(into: ctx)
        #expect(brew.bean?.uuid == y.uuid && x.brews.isEmpty && y.brews.count == 1)
        #expect(report.summary == "변경 없음")
        #expect(try ctx.fetchCount(FetchDescriptor<Brew>()) == 1)
    }

    @Test func repairIdentityDedupes() throws {
        let container = try makeContainer(); let ctx = container.mainContext
        let shared = UUID()
        let beans = (0..<3).map { i in
            let b = Bean(name: "\(i)"); b.uuid = shared; b.createdAt = t0.addingTimeInterval(Double(i)); ctx.insert(b); return b
        }
        beans[0].photo = Data([1])   // 구버전 사진: photoUpdatedAt 없음
        let brews = (0..<2).map { _ in let b = Brew(); b.uuid = shared; ctx.insert(b); b.bean = beans[1]; return b }
        Snapshot.repairIdentity(in: ctx, force: true)
        #expect(beans[0].uuid == shared && Set(beans.map(\.uuid)).count == 3)   // 첫 항목 유지
        #expect(Set(brews.map(\.uuid)).count == 2)
        #expect(beans[0].photoUpdatedAt == t0 && beans[1].photoUpdatedAt == nil)
    }

    @Test func decodeRejectsFutureSchema() throws {
        var snap = snapshot(); snap.schemaVersion = 2
        let data = try snap.encoded()
        #expect(throws: SnapshotError.self) { try Snapshot.decode(data) }
        #expect(try Snapshot.decode(try snapshot().encoded()).device == "test")
    }

    @Test func mergeReportSummary() {
        var report = MergeReport()
        #expect(report.summary == "변경 없음")
        report.beansAdded = 3; report.beansUpdated = 2; report.brewsAdded = 5
        #expect(report.summary == "원두 3개 추가, 2개 갱신 · 기록 5개 추가")
        report = MergeReport(); report.brewsDeleted = 1
        #expect(report.summary == "기록 1개 삭제")
    }

    /// 읽은 날짜를 다시 쓰면 같은 문자열(포맷이 밀리초를 버려 1ms씩 작아지던 문제), 밀리초 아래는 반올림
    @Test func dateRoundTripIsStable() throws {
        let a = try makeContainer(); let ctx = a.mainContext
        let bean = Bean(name: "A"); ctx.insert(bean)
        for ms in 0..<1000 {
            let brew = Brew(); brew.date = try Date(String(format: "2026-11-21T07:22:54.%03dZ", ms), strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            ctx.insert(brew); brew.bean = bean
        }
        let once = try Snapshot.make(from: ctx).encoded()
        let again = try Snapshot.decode(once)
        let b = try makeContainer(); _ = try again.merge(into: b.mainContext)
        let twice = try Snapshot.make(from: b.mainContext).encoded()
        let text = { (d: Data) in String(decoding: d, as: UTF8.self).components(separatedBy: "\n").filter { $0.contains("\"date\"") } }
        #expect(text(once) == text(twice))
        #expect(text(once).contains { $0.contains("54.082Z") } && text(once).count == 1000)
        let sub = Brew(); sub.date = Date(timeIntervalSinceReferenceDate: 785_000_000.0826); ctx.insert(sub); sub.bean = bean
        #expect(String(decoding: try Snapshot.make(from: ctx).encoded(), as: UTF8.self).contains(".083Z"))
    }

    /// 두 기기가 같은 기록을 밀리초 아래만 다른 시각으로 들고 있으면, 어느 쪽에서 합쳐도 같은 내용이 남는다(서로 다시 쓰지 않음)
    @Test func sameMillisecondTieConvergesBothWays() throws {
        let base = 785_000_000.0
        func device(_ notes: String, updated: Double, date: Double) throws -> (ModelContainer, Brew) {
            let c = try makeContainer(); let ctx = c.mainContext
            let bean = Bean(name: "A"); bean.uuid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!; bean.updatedAt = Date(timeIntervalSinceReferenceDate: base); ctx.insert(bean)
            let brew = Brew(); brew.uuid = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!; brew.notes = notes
            brew.updatedAt = Date(timeIntervalSinceReferenceDate: base + updated); brew.date = Date(timeIntervalSinceReferenceDate: base + date)
            ctx.insert(brew); brew.bean = bean; try ctx.save()
            return (c, brew)
        }
        let (mac, _) = try device("A", updated: 0.0821, date: 0.0826)
        let (phone, _) = try device("B", updated: 0.0824, date: 0.0834)
        let fromMac = try Snapshot.decode(Snapshot.make(from: mac.mainContext).encoded())
        let fromPhone = try Snapshot.decode(Snapshot.make(from: phone.mainContext).encoded())
        _ = try fromMac.merge(into: phone.mainContext)
        _ = try fromPhone.merge(into: mac.mainContext)
        let a = try Snapshot.make(from: mac.mainContext).beans, b = try Snapshot.make(from: phone.mainContext).beans
        let enc = Snapshot.encoder()
        #expect(try enc.encode(a[0].brews) == enc.encode(b[0].brews))
        // 한 번 더 합쳐도 바뀌는 것 없음
        #expect(try Snapshot.decode(Snapshot.make(from: mac.mainContext).encoded()).merge(into: phone.mainContext).summary == "변경 없음")
    }

    /// 웹(Firestore) 문서 ↔ 로컬: 올린 문서를 다시 읽으면 같은 값(같으면 다시 올리지 않음), 빈 숫자는 null
    @Test func firestoreRoundTrip() throws {
        let a = try makeContainer(); let ctx = a.mainContext
        let bean = Bean(name: "Kenya AA"); bean.cupNotes = ["자몽"]; ctx.insert(bean)
        let hot = Brew(); hot.date = t0; hot.doseGrams = 15.5; hot.waterTempC = 93; hot.rating = 4
        hot.steps = [PourStep(atSeconds: 0, grams: 45, note: "블룸")]; ctx.insert(hot); hot.bean = bean
        let json = try JSONSerialization.jsonObject(with: try Snapshot.make(from: ctx).encoded()) as! [String: Any]
        let local = FirestoreSync.webShape((json["beans"] as! [[String: Any]])[0])
        // REST 값으로 갔다가 돌아옴 (JSON 텍스트를 거쳐 실제 응답처럼)
        let wire = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: FirestoreSync.value(local)))
        let back = FirestoreSync.plain(wire) as! [String: Any]
        #expect(NSDictionary(dictionary: back).isEqual(to: local))
        let brew = (back["brews"] as! [[String: Any]])[0]
        #expect(brew["iceGrams"] is NSNull && brew["doseGrams"] as? Double == 15.5 && back["id"] as? String == bean.uuid.uuidString)
        let dto = try FirestoreSync.beanDTO(back)
        #expect(dto.uuid == bean.uuid && dto.name == "Kenya AA" && dto.brews.first?.steps == hot.steps && dto.brews.first?.rating == 4)
    }

    /// 2026-12 이전 웹 문서(기록 updatedAt·createdAt 없음): 로컬 기록은 그대로, 웹에만 있는 기록은 들어옴, 웹 삭제 표시는 반영
    @Test func firestoreLegacyWebDocMerge() throws {
        let a = try makeContainer(); let ctx = a.mainContext
        let bean = Bean(name: "A"); bean.updatedAt = t0; ctx.insert(bean)
        let mine = Brew(); mine.notes = "앱에서 고침"; mine.updatedAt = t0; ctx.insert(mine); mine.bean = bean
        let doomed = Brew(); doomed.updatedAt = t0; ctx.insert(doomed); doomed.bean = bean
        try ctx.save()
        func brew(_ id: UUID, _ notes: String) -> [String: Any] {
            ["uuid": id.uuidString, "date": "2026-11-20T16:22:00.000Z", "method": "V60", "isIced": false, "doseGrams": NSNull(), "waterGrams": 240,
             "iceGrams": NSNull(), "waterTempC": 92.0, "grind": "", "time": "", "notes": notes, "variant": "", "isFavorite": true, "rating": 0, "steps": [] as [Any]]
        }
        let web: [String: Any] = ["id": bean.uuid.uuidString, "name": "A", "roaster": "", "country": "", "region": "", "farm": "", "altitude": "",
                                  "variety": "", "process": "", "roastLevel": "", "url": "", "memo": "", "cupNotes": [] as [Any], "isBlend": false,
                                  "updatedAt": "2020-01-01T00:00:00.000Z", "brews": [brew(mine.uuid, "옛 내용"), brew(UUID(), "웹에서 만듦")]]
        let stone = Snapshot.TombstoneDTO(uuid: doomed.uuid, kind: "brew", deletedAt: t0.addingTimeInterval(10))
        _ = try Snapshot(device: "Web", beans: [try FirestoreSync.beanDTO(web)], tombstones: [stone]).merge(into: ctx)
        #expect(mine.notes == "앱에서 고침")
        #expect(bean.brews.count == 2 && bean.brews.contains { $0.notes == "웹에서 만듦" && $0.waterTempC == 92 })
        #expect(!bean.brews.contains { $0.uuid == doomed.uuid })
    }

    /// 즐겨찾기·별점: 원두 정보와 따로 최근 것이 남고, 칸이 없는 옛 앱 스냅샷은 지우지 못하며, 웹 원두 문서에는 안 들어간다
    @Test func marksMergeSeparately() throws {
        let a = try makeContainer(), b = try makeContainer()
        let bean = Bean(name: "A"); bean.updatedAt = t0; a.mainContext.insert(bean)
        bean.mark(score: 4); bean.mark(liked: true); bean.markedAt = t0
        #expect(bean.liked && bean.score == 4 && bean.updatedAt == t0)
        let snap = try Snapshot.decode(Snapshot.make(from: a.mainContext).encoded())
        #expect(try snap.merge(into: b.mainContext).beansAdded == 1)
        let copy = try #require(try b.mainContext.fetch(FetchDescriptor<Bean>()).first)
        #expect(copy.liked && copy.score == 4 && copy.markedAt == t0)
        #expect(try snap.merge(into: b.mainContext).summary == "변경 없음")
        // 0.9.15 이하 스냅샷(칸 없음): 더 최근에 고친 원두라도 표시는 그대로
        var old = Snapshot.BeanDTO(copy); old.liked = nil; old.score = nil; old.markedAt = nil; old.name = "옛 앱에서 고침"; old.updatedAt = t0.addingTimeInterval(60)
        _ = try snapshot(beans: [old]).merge(into: b.mainContext)
        #expect(copy.name == "옛 앱에서 고침" && copy.liked && copy.score == 4)
        // 표시만 최근(웹 marks): 원두 정보는 그대로, 표시만 바뀜. 더 옛 표시는 무시
        let web = ["liked": false, "score": 5, "at": t0.addingTimeInterval(30).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))] as [String: Any]
        let doc = FirestoreSync.webShape((try JSONSerialization.jsonObject(with: Snapshot.make(from: a.mainContext).encoded()) as! [String: Any])["beans"].map { ($0 as! [[String: Any]])[0] }!)
        #expect(doc["liked"] == nil && doc["score"] == nil && doc["markedAt"] == nil)
        #expect(try snapshot(beans: [FirestoreSync.beanDTO(doc, mark: web)]).merge(into: b.mainContext).beansUpdated == 1)
        #expect(copy.name == "옛 앱에서 고침" && !copy.liked && copy.score == 5)
        #expect(try snap.merge(into: b.mainContext).summary == "변경 없음" && copy.score == 5)
    }

    /// 웹에 올릴 표시: 웹보다 최근 것만. 표시한 적 없는 원두는 안 올림
    @Test func onlyNewerMarksUpload() throws {
        let a = try makeContainer(); let ctx = a.mainContext
        let mine = Bean(name: "내가 최근"), same = Bean(name: "같음"), theirs = Bean(name: "웹이 최근"), none = Bean(name: "표시 없음")
        for (i, b) in [mine, same, theirs].enumerated() { ctx.insert(b); b.mark(liked: true, score: i + 1); b.markedAt = t0 }
        ctx.insert(none)
        let json = try JSONSerialization.jsonObject(with: Snapshot.make(from: ctx).encoded()) as! [String: Any]
        let at = { (d: Date) in d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        let up = FirestoreSync.newerMarks(json["beans"] as! [[String: Any]], than: [
            mine.uuid.uuidString: ["liked": false, "at": at(t0.addingTimeInterval(-1))], same.uuid.uuidString: ["at": at(t0)], theirs.uuid.uuidString: ["at": at(t0.addingTimeInterval(1))]])
        #expect(Set(up.keys) == [mine.uuid.uuidString])
        let m = up[mine.uuid.uuidString] as? [String: Any]
        #expect(m?["liked"] as? Bool == true && m?["score"] as? Int == 1 && m?["at"] as? String == at(t0))
        // 방금 찍은 시각(밀리초 아래 값 있음)을 올린 뒤엔 다시 올리지도, 되받지도 않는다 — 기기마다 번갈아 다시 쓰던 f48f121과 같은 함정
        for ns in [0.0001, 0.0004, 0.0006, 0.0009] {
            mine.markedAt = t0.addingTimeInterval(ns)
            let beans = (try JSONSerialization.jsonObject(with: Snapshot.make(from: ctx).encoded()) as! [String: Any])["beans"] as! [[String: Any]]
            let doc = beans.first { $0["uuid"] as? String == mine.uuid.uuidString }!
            let uploaded = FirestoreSync.newerMarks([doc], than: [:])
            #expect(uploaded.count == 1 && FirestoreSync.newerMarks([doc], than: uploaded).isEmpty)
            #expect(try !FirestoreSync.beanDTO(FirestoreSync.webShape(doc), mark: uploaded[mine.uuid.uuidString]).applyMark(to: mine))
        }
    }

    @Test func scoreSortPutsUnratedLast() {
        let beans = [0, 5, 0, 3].enumerated().map { i, s in let b = Bean(name: "\(i)"); b.score = s; b.createdAt = t0.addingTimeInterval(Double(i)); return b }
        #expect(BeanSort.score.apply(beans).map(\.name) == ["1", "3", "2", "0"])
    }

    /// 팀원 원두(TeamStore): 웹 문서 → 따로 둔 메모리 저장소에 원두·기록. 저장(save)하지 않아 동기화(didSave)가 안 걸리고 내 저장소엔 없음
    @Test func teammateBeansStayOutOfMyStore() throws {
        let mine = try makeContainer(), team = try makeContainer()
        let ctx = ModelContext(team); ctx.autosaveEnabled = false
        let brew: [String: Any] = ["uuid": UUID().uuidString, "date": "2026-11-20T16:22:00.000Z", "updatedAt": "2026-11-20T16:22:00.000Z",
                                   "method": "V60", "isIced": false, "doseGrams": 15, "waterGrams": 240, "iceGrams": NSNull(), "waterTempC": 92,
                                   "grind": "", "time": "", "notes": "", "variant": "", "isFavorite": true, "rating": 4, "steps": [] as [Any]]
        let web: [String: Any] = ["id": UUID().uuidString, "name": "팀원 원두", "roaster": "", "country": "", "region": "", "farm": "", "altitude": "",
                                  "variety": "", "process": "", "roastLevel": "", "url": "", "memo": "", "cupNotes": [] as [Any], "isBlend": false,
                                  "updatedAt": "2026-11-20T16:22:00.000Z", "brews": [brew]]
        let beans = TeamStore.insert([try FirestoreSync.beanDTO(web)], into: ctx)
        #expect(beans.count == 1 && beans[0].name == "팀원 원두" && beans[0].favoriteBrew(iced: false)?.waterGrams == 240)
        #expect(ctx.hasChanges)   // save 안 함
        #expect(try Snapshot.make(from: mine.mainContext).beans.isEmpty)
    }
}

/// 스냅샷 인코딩 정밀도(밀리초) 안에서 같은 시각
private func ~= (a: Date, b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 0.001 }

/// 인메모리 컨테이너. 반환값을 테스트가 끝날 때까지 변수로 잡아 두어야 한다 — 컨테이너가 해제되면 mainContext 사용 시 SIGTRAP.
@MainActor
private func makeContainer() throws -> ModelContainer {
    try ModelContainer(for: Bean.self, Tombstone.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}
