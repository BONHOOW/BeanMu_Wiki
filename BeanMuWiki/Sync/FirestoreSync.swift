import Foundation
import SwiftData

/// 웹 빈위키(Firestore `members/{uid}/beans`·`tombstones`)와 로컬 저장소를 맞춘다 — 2026-12-03 "웹이랑 앱 연동".
/// 드라이브와 같은 Snapshot LWW 병합을 쓴다: 웹 문서를 Snapshot으로 바꿔 merge(pull) → 병합 결과가 웹 문서와 다른 원두만 올림(push).
/// 문서 모양은 웹 model.ts의 Bean(id, 날짜는 ISO 문자열)이고 사진은 올리지 않는다(드라이브만).
/// 로그인은 AI와 같이 앱의 Google 토큰 → Firebase라 같은 Google 계정이면 웹과 같은 uid.
enum FirestoreSync {
    struct Remote {
        let uid: String
        /// 문서 id → (웹 모양 필드, updateTime). push가 비교하고, 그사이 웹이 바꿨으면 실패하도록 조건으로 쓴다
        var beans: [String: (fields: [String: Any], updateTime: String)] = [:]
        var stones: Set<String> = []
        /// 회원 문서 marks(원두 id → 즐겨찾기·별점). 원두 문서에 두지 않는 이유는 Bean.liked 주석
        var marks: [String: Any] = [:]
        var merged = false
    }
    /// pull 뒤에 웹에서 같은 문서가 바뀜 → pull부터 다시
    struct Conflict: Error {}

    /// 2026-12 이전 웹 기록엔 updatedAt이 없다 → 아주 옛날로 봐서 로컬 기록이 이기게(웹에만 있는 기록은 그대로 들어옴)
    static let epoch = "1970-01-01T00:00:00.000Z"

    static func pull(into context: ModelContext, auth: GoogleAuth) async throws -> Remote {
        let (token, uid) = try await AIRecipe.firebaseUser(auth)
        var remote = Remote(uid: uid)
        remote.marks = try await AIRecipe.memberField("marks", uid: uid, token: token) ?? [:]
        var beans: [Snapshot.BeanDTO] = []
        for doc in try await list("members/\(uid)/beans", token) {
            remote.beans[doc.id] = (doc.fields, doc.updateTime)
            if let dto = try? beanDTO(doc.fields, mark: remote.marks[doc.id]) { beans.append(dto) }   // 모양이 다른 문서는 건너뜀
        }
        var stones: [Snapshot.TombstoneDTO] = []
        for doc in try await list("members/\(uid)/tombstones", token) {
            remote.stones.insert(doc.id)
            if let uuid = UUID(uuidString: doc.id), let kind = doc.fields["kind"] as? String, let at = date(doc.fields["deletedAt"]) {
                stones.append(.init(uuid: uuid, kind: kind, deletedAt: at))
            }
        }
        let r = try Snapshot(device: "Web", beans: beans, tombstones: stones).merge(into: context)
        remote.merged = r.beansAdded + r.beansUpdated + r.beansDeleted + r.brewsAdded + r.brewsUpdated + r.brewsDeleted > 0
        return remote
    }

    static func push(from context: ModelContext, auth: GoogleAuth, remote: Remote) async throws {
        let (token, uid) = try await AIRecipe.firebaseUser(auth)
        guard uid == remote.uid else { return }
        let root = "projects/\(try await AIRecipe.loadConfig().projectId)/databases/(default)/documents/members/\(uid)"
        let json = try JSONSerialization.jsonObject(with: try Snapshot.make(from: context).encoded()) as? [String: Any] ?? [:]
        let local = json["beans"] as? [[String: Any]] ?? []
        let beans = local.map(webShape)
        var writes: [[String: Any]] = []
        for var w in beans {
            guard let id = w["id"] as? String else { continue }
            let old = remote.beans[id]
            // createdAt은 병합이 맞춰 주지 않아(새 원두일 때만 받음) 기기마다 다를 수 있다 → 웹에 있으면 그 값을 둠
            if let created = old?.fields["createdAt"] { w["createdAt"] = created }
            if let old, NSDictionary(dictionary: old.fields).isEqual(to: w) { continue }
            writes.append(["update": ["name": "\(root)/beans/\(id)", "fields": w.mapValues(value)],
                           "currentDocument": old.map { ["updateTime": $0.updateTime] } ?? ["exists": false]])
        }
        let ids = Set(beans.compactMap { $0["id"] as? String })
        for s in json["tombstones"] as? [[String: Any]] ?? [] {
            guard let id = s["uuid"] as? String else { continue }
            if !remote.stones.contains(id) {
                writes.append(["update": ["name": "\(root)/tombstones/\(id)", "fields": ["kind": value(s["kind"] ?? "bean"), "deletedAt": value(s["deletedAt"] ?? epoch)]]])
            }
            if s["kind"] as? String == "bean", !ids.contains(id), let old = remote.beans[id] {
                writes.append(["delete": "\(root)/beans/\(id)", "currentDocument": ["updateTime": old.updateTime]])
            }
        }
        // 웹 회원 목록의 원두 수·최근 업데이트 (웹 refreshCount와 같음)
        if !writes.isEmpty {
            writes.append(["update": ["name": root, "fields": ["beanCount": ["integerValue": String(beans.count)]]],
                           "updateMask": ["fieldPaths": ["beanCount"]],
                           "updateTransforms": [["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"]]])
        }
        // 웹보다 최근에 바꾼 즐겨찾기·별점만, 그 원두 칸만(마스크) — 회원 문서의 나머지와 다른 원두 표시는 그대로
        let marks = newerMarks(local, than: remote.marks)
        if !marks.isEmpty {
            writes.append(["update": ["name": root, "fields": ["marks": value(marks)]],
                           "updateMask": ["fieldPaths": marks.keys.sorted().map { "marks.`\($0)`" }]])
        }
        guard !writes.isEmpty else { return }
        let url = URL(string: "https://firestore.googleapis.com/v1/\(root.components(separatedBy: "/documents/")[0])/documents:commit")!
        for start in stride(from: 0, to: writes.count, by: 400) {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["writes": Array(writes[start..<min(start + 400, writes.count)])])
            do { _ = try await AIRecipe.send(req) }
            catch let e as AIRecipe.HTTPFailure where [404, 409].contains(e.status) || e.body.contains("FAILED_PRECONDITION") { throw Conflict() }
        }
    }

    // MARK: 팀원 원두 (읽기 전용, TeamStore) — 2026-12-10

    struct Member: Identifiable, Hashable { let id: String; let name: String; let beanCount: Int }

    /// 웹 회원 목록에서 나를 뺀 팀원, 이름 순 (웹 홈과 같음). 이메일·사진은 쓰지 않는다
    static func members(auth: GoogleAuth) async throws -> [Member] {
        let (token, uid) = try await AIRecipe.firebaseUser(auth)
        return try await list("members", token).filter { $0.id != uid }
            .map { Member(id: $0.id, name: $0.fields["name"] as? String ?? "이름 없음", beanCount: $0.fields["beanCount"] as? Int ?? 0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// 팀원 원두 문서 → BeanDTO. skipped = 모양이 달라 못 읽은 문서 수(숨기지 않고 화면에 알린다)
    static func beans(of uid: String, auth: GoogleAuth) async throws -> (beans: [Snapshot.BeanDTO], skipped: Int) {
        let (token, _) = try await AIRecipe.firebaseUser(auth)
        let marks = try await AIRecipe.memberField("marks", uid: uid, token: token) ?? [:]
        let docs = try await list("members/\(uid)/beans", token)
        let beans = docs.compactMap { try? beanDTO($0.fields, mark: marks[$0.id]) }
        return (beans, docs.count - beans.count)
    }

    // MARK: 문서 모양 (웹 Bean ↔ Snapshot.BeanDTO)

    /// Snapshot JSON의 원두들 중 웹 marks보다 최근에 바꾼 즐겨찾기·별점 (웹 model.ts Mark + at)
    static func newerMarks(_ beans: [[String: Any]], than web: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for b in beans {
            guard let id = b["uuid"] as? String, let at = b["markedAt"] as? String, let mine = date(at) else { continue }
            if let theirs = date((web[id] as? [String: Any])?["at"]), theirs >= mine { continue }
            out[id] = ["liked": b["liked"] ?? false, "score": b["score"] ?? 0, "at": at] as [String: Any]
        }
        return out
    }

    /// 웹 문서 → BeanDTO. Snapshot JSON 모양으로 바꿔 Snapshot.decode를 그대로 쓴다. mark = 회원 문서 marks의 이 원두 칸
    static func beanDTO(_ web: [String: Any], mark: Any? = nil) throws -> Snapshot.BeanDTO {
        var b = web
        b["uuid"] = web["id"]; b["id"] = nil
        b["createdAt"] = web["createdAt"] ?? web["updatedAt"]
        b["hasPhoto"] = false
        b["brews"] = (web["brews"] as? [[String: Any]] ?? []).map { r in
            var r = r
            r["updatedAt"] = r["updatedAt"] ?? epoch
            for k in ["waterTempC", "rating"] { if let n = r[k] as? NSNumber { r[k] = Int(n.doubleValue.rounded()) } }
            return r
        }
        let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "exportedAt": epoch, "device": "Web", "beans": [b], "tombstones": []] as [String: Any])
        guard var dto = try Snapshot.decode(data).beans.first else { throw CocoaError(.coderValueNotFound) }
        let m = mark as? [String: Any]
        dto.liked = m?["liked"] as? Bool; dto.score = (m?["score"] as? NSNumber).map { max(0, min(5, Int($0.doubleValue.rounded()))) }; dto.markedAt = date(m?["at"])
        return dto
    }

    /// Snapshot JSON의 원두 하나 → 웹 문서 필드. 빈 숫자는 null로 둔다(웹은 `!== null`로 봄)
    static func webShape(_ b: [String: Any]) -> [String: Any] {
        var w = b
        w["id"] = b["uuid"]; w["uuid"] = nil; w["hasPhoto"] = nil; w["photoUpdatedAt"] = nil
        w["liked"] = nil; w["score"] = nil; w["markedAt"] = nil   // 회원 문서 marks에
        w["isBlend"] = b["isBlend"] ?? false
        w["brews"] = (b["brews"] as? [[String: Any]] ?? []).map { r in
            var r = r
            for k in ["doseGrams", "waterGrams", "iceGrams", "waterTempC"] where r[k] == nil { r[k] = NSNull() }
            r["variant"] = r["variant"] ?? ""
            return r
        }
        return w
    }

    // MARK: Firestore REST 값 ↔ JSON

    static func value(_ x: Any) -> [String: Any] {
        switch x {
        case let s as String: ["stringValue": s]
        case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): ["booleanValue": n.boolValue]
        case let n as NSNumber where CFNumberIsFloatType(n): ["doubleValue": n.doubleValue]
        case let n as NSNumber: ["integerValue": n.stringValue]
        case let a as [Any]: ["arrayValue": ["values": a.map(value)]]
        case let m as [String: Any]: ["mapValue": ["fields": m.mapValues(value)]]
        default: ["nullValue": NSNull()]
        }
    }

    static func plain(_ v: Any) -> Any {
        guard let v = v as? [String: Any] else { return NSNull() }
        if let s = v["stringValue"] as? String { return s }
        if let b = v["booleanValue"] as? Bool { return b }
        if let i = v["integerValue"] as? String { return Int(i) ?? 0 }
        if let d = v["doubleValue"] as? NSNumber { return d.doubleValue }
        if let t = v["timestampValue"] as? String { return t }
        if let a = v["arrayValue"] as? [String: Any] { return (a["values"] as? [Any] ?? []).map(plain) }
        if let m = v["mapValue"] as? [String: Any] { return (m["fields"] as? [String: Any] ?? [:]).mapValues(plain) }
        return NSNull()
    }

    private struct Doc { let id: String; let fields: [String: Any]; let updateTime: String }

    private static func list(_ path: String, _ token: String) async throws -> [Doc] {
        let base = "https://firestore.googleapis.com/v1/projects/\(try await AIRecipe.loadConfig().projectId)/databases/(default)/documents/\(path)"
        var docs: [Doc] = [], page: String?
        repeat {
            var c = URLComponents(string: base)!
            c.queryItems = [URLQueryItem(name: "pageSize", value: "300")] + (page.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            var req = URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData)
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let json = try JSONSerialization.jsonObject(with: try await AIRecipe.send(req)) as? [String: Any] ?? [:]
            for d in json["documents"] as? [[String: Any]] ?? [] {
                docs.append(Doc(id: (d["name"] as? String ?? "").components(separatedBy: "/").last ?? "",
                                fields: (d["fields"] as? [String: Any] ?? [:]).mapValues(plain),
                                updateTime: d["updateTime"] as? String ?? ""))
            }
            page = json["nextPageToken"] as? String
        } while page != nil
        return docs
    }

    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        return (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(s, strategy: Date.ISO8601FormatStyle()))
    }
}
