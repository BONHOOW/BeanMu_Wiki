import Foundation
import ImageIO
import Observation
import SwiftData
#if os(iOS)
import UIKit
#endif

/// AI로 레시피 만들기 — 웹(web/src/ai.ts)과 같은 요청을 Firebase AI Logic REST로 보낸다(SDK 없음, Gemini 무료 등급).
/// 키·지침은 앱에 넣지 않고 배포된 웹에서 받는다: /__/firebase/init.json(웹 공개 설정), /ai/prompt.md(웹과 같은 지침).
/// 하루 횟수는 웹과 같은 Firestore usage/{미국 서부 날짜} 문서 — 앱의 Google 로그인으로 Firebase에 로그인해 읽고 1씩 올린다
/// (Firebase 콘솔 › Authentication › Google › 외부 프로젝트 클라이언트 ID 허용 목록에 GoogleConfig.clientID가 있어야 함).
enum AIRecipe {
    static let site = URL(string: "https://beanmuwiki-bf8c7.web.app")!
    /// 웹 ImportPage AI_DAILY와 같은 값(팀 공용, 3.5 Flash-Lite 무료 하루 한도)
    static let daily = 500
    /// 무료 한도는 모델마다 따로라 앞 모델이 한도(429)·없음(404)·혼잡(5xx)이면 다음 모델로.
    /// Flash-Lite 먼저(웹 ai.ts와 같음, 2026-11-27 평가: Flash와 결과 차이는 작고 Flash-Lite는 15초 안팎, Flash는 1~4분·혼잡 실패 잦음)
    static let models = ["gemini-3.5-flash-lite", "gemini-3.8-flash", "gemini-3.6-flash"]
    /// 진행률 기준 글자 수(레시피 6개 = 드리퍼 3개 JSON 실측 ~7,500자). 드리퍼 수에 비례 (웹 ImportPage expectedChars와 같음)
    static func expectedChars(drippers: Int) -> Int { 7500 * max(1, drippers) / 3 }

    // MARK: 내 장비 (웹 model.ts DRIPPERS·GRINDERS·equipmentOf와 같은 목록·규칙, 회원 문서 members/{uid}.equipment 공용)

    static let drippers = ["V60", "V60 NEO", "V60 NEO 스위치", "하리오 스위치", "칼리타 웨이브", "칼리타 101", "오리가미", "클레버"]
    static let grinders = ["타임모어 C3S", "타임모어 S5 PRO", "코만단테 C40", "홀츠클로츠 E80", "홀츠클로츠 매버릭 1.0"]
    /// 레시피 6개(답변 ~7,500자)까지 — 더 늘리면 무료 모델 답이 잘리거나 규칙을 덜 지킴
    static let maxDrippers = 3

    struct Equipment: Equatable {
        var drippers: [String], grinders: [String]
        static let standard = Equipment(drippers: Array(AIRecipe.drippers.prefix(3)), grinders: AIRecipe.grinders)
        /// 저장값에서 지금 목록에 있는 것만 목록 순으로. 하나도 없으면 기본 (웹 equipmentOf)
        init(saved: [String: Any]?) {
            let pick = { (all: [String], got: Any?) -> [String] in
                let have = (got as? [Any])?.compactMap { $0 as? String } ?? []
                return all.filter(have.contains)
            }
            let d = Array(pick(AIRecipe.drippers, saved?["drippers"]).prefix(AIRecipe.maxDrippers)), g = pick(AIRecipe.grinders, saved?["grinders"])
            self.init(drippers: d.isEmpty ? Self.standard.drippers : d, grinders: g.isEmpty ? Self.standard.grinders : g)
        }
        init(drippers: [String], grinders: [String]) { self.drippers = drippers; self.grinders = grinders }
    }

    private static func memberURL(_ uid: String, _ query: String) async throws -> URL {
        URL(string: "https://firestore.googleapis.com/v1/projects/\(try await loadConfig().projectId)/databases/(default)/documents/members/\(uid)?\(query)")!
    }

    /// 회원 문서의 한 칸(map). 문서나 칸이 없으면 nil
    static func memberField(_ key: String, uid: String, token: String) async throws -> [String: Any]? {
        var req = URLRequest(url: try await memberURL(uid, "mask.fieldPaths=\(key)"), cachePolicy: .reloadIgnoringLocalCacheData)
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        do {
            let doc = try JSONSerialization.jsonObject(with: try await send(req)) as? [String: Any]
            return (doc?["fields"] as? [String: Any])?[key].map(FirestoreSync.plain) as? [String: Any]
        } catch let e as HTTPFailure where e.status == 404 {
            return nil
        }
    }

    /// 회원 문서의 equipment(없으면 기본)
    static func loadEquipment(_ auth: GoogleAuth) async throws -> Equipment {
        let (token, uid) = try await firebaseUser(auth)
        return Equipment(saved: try await memberField("equipment", uid: uid, token: token))
    }

    /// equipment 필드만 바꾼다(updateMask) — 마스크 없이 쓰면 회원 문서 전체(이름·사진·원두 수)가 지워진다.
    /// 회원 문서가 없으면(웹에 한 번도 안 들어온 계정) 만들지 않는다 — 웹 팀원 목록에 이름 없는 회원이 생기지 않게
    /// 판매 페이지 HTML의 대표 이미지 주소 — og:image → og:image:secure_url → twitter:image(속성 순서·따옴표 무관, 상대 주소는 페이지 기준). 없으면 nil
    nonisolated static func pageImageURL(html: String, base: URL) -> URL? {
        let tags = html.matches(of: /<meta\b[^>]*>/.ignoresCase()).map { String($0.output) }
        func attr(_ tag: String, _ name: String) -> String? {
            guard let re = try? Regex("\\b\(name)\\s*=\\s*[\"']([^\"']*)[\"']").ignoresCase(),
                  let m = tag.firstMatch(of: re), let v = m.output[1].substring else { return nil }
            return String(v)
        }
        for key in ["og:image", "og:image:secure_url", "twitter:image"] {
            guard let tag = tags.first(where: { (attr($0, "property") ?? attr($0, "name"))?.lowercased() == key }),
                  let content = attr(tag, "content")?.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces), !content.isEmpty,
                  let url = URL(string: content, relativeTo: base)?.absoluteURL, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            return url
        }
        return nil
    }

    /// 링크만으로 만든 원두에 판매 페이지 대표 이미지를 붙인다. 이미지 없음·네트워크 실패는 조용히 넘어간다(사진은 덤).
    /// 2026-12-24 실측: 팀 원두 판매 페이지 12곳(imweb·cafe24·고도몰·스마트스토어 등) 모두 og:image 있음
    static func attachPageImage(_ page: URL, to bean: Bean) async {
        var request = URLRequest(url: page, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")   // 기본 UA를 막는 쇼핑몰이 있다
        guard let (html, _) = try? await URLSession.shared.data(for: request),
              let image = pageImageURL(html: String(decoding: html, as: UTF8.self), base: page),   // EUC-KR 페이지도 주소(ASCII)는 그대로 읽힌다
              let (data, _) = try? await URLSession.shared.data(from: https(image)),
              let small = Bean.compressedPhoto(data),
              bean.modelContext != nil, bean.photo == nil else { return }   // 그 사이 지웠거나 직접 사진을 넣었으면 그대로
        bean.photo = small; bean.photoUpdatedAt = .now
    }

    /// http 이미지는 ATS가 막는다 → https로 (프릳츠 og:image가 http)
    private static func https(_ u: URL) -> URL {
        guard u.scheme?.lowercased() == "http", var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return u }
        c.scheme = "https"; return c.url ?? u
    }

    static func saveEquipment(_ e: Equipment, _ auth: GoogleAuth) async throws {
        let (token, uid) = try await firebaseUser(auth)
        var req = URLRequest(url: try await memberURL(uid, "updateMask.fieldPaths=equipment&currentDocument.exists=true"))
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["fields": ["equipment": FirestoreSync.value(["drippers": e.drippers, "grinders": e.grinders] as [String: Any])]])
        _ = try await send(req)
    }

    struct Generated { let text: String; let model: String; let pageRead: Bool? }
    struct Failure: LocalizedError { let message: String; var errorDescription: String? { message } }
    struct HTTPFailure: Error { let status: Int; let body: String }
    struct Config: Decodable { let apiKey: String; let projectId: String }

    private static var config: Config?
    private static var firebase: (token: String, uid: String, expires: Date)?

    static func loadConfig() async throws -> Config {
        if let config { return config }
        let c = try JSONDecoder().decode(Config.self, from: try await get(site.appending(path: "__/firebase/init.json")))
        config = c
        return c
    }

    // MARK: 생성

    static func generate(url: String, note: String, photos: [Data], equipment: Equipment, onChars: @escaping @MainActor (Int) -> Void) async throws -> Generated {
        let cfg = try await loadConfig()
        let system = String(decoding: try await get(site.appending(path: "ai/prompt.md")), as: UTF8.self)
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines), note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = photos.compactMap(jpeg)
        // 장비 줄은 ai-rules.md '장비' 절이 읽음 — 웹 ai.ts와 글자까지 같게
        let text = [url.isEmpty ? nil : "판매 페이지: \(url)", note.isEmpty ? nil : "요청·메모: \(note)", images.isEmpty ? nil : "사진 \(images.count)장 첨부",
                    "장비: 드리퍼 \(equipment.drippers.joined(separator: ", ")) / 그라인더 \(equipment.grinders.joined(separator: ", "))"]
            .compactMap { $0 }.joined(separator: "\n")
        var parts: [[String: Any]] = [["text": text]]
        parts += images.map { ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]] }
        var body: [String: Any] = ["systemInstruction": ["parts": [["text": system]]], "contents": [["role": "user", "parts": parts]]]
        if !url.isEmpty { body["tools"] = [["urlContext": [String: Any]()]] }
        return try await ask(payload: try JSONSerialization.data(withJSONObject: body), cfg: cfg, withURL: !url.isEmpty, onChars: onChars) { g in
            // 근거 없이 지어낸 결과는 보여 주지 않음(실측: 페이지를 못 읽으면 프롬프트 예시 원두를 베껴 냄)
            if g.pageRead == false && images.isEmpty { throw Failure(message: "판매 페이지를 읽지 못했습니다. 봉투나 상세페이지 사진을 함께 올려 주세요.") }
            if !g.text.contains("{") { throw Failure(message: "링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.") }
        }
    }

    /// AI 맛 보정(모드 B) — 지침은 배포된 /ai/calibrate.md(웹 ai.ts calibrateRecipe와 같은 글), 요청문은 calibrationText
    static func calibrate(text: String, onChars: @escaping @MainActor (Int) -> Void) async throws -> Generated {
        let cfg = try await loadConfig()
        let system = String(decoding: try await get(site.appending(path: "ai/calibrate.md")), as: UTF8.self)
        let body: [String: Any] = ["systemInstruction": ["parts": [["text": system]]], "contents": [["role": "user", "parts": [["text": text]]]]]
        return try await ask(payload: try JSONSerialization.data(withJSONObject: body), cfg: cfg, withURL: false, onChars: onChars) { g in
            if !g.text.contains("{") { throw Failure(message: "보정 레시피를 받지 못했습니다. 다시 시도해 주세요.") }
        }
    }

    /// 모델 체인으로 한 번 요청. 한도(429)·없음(404)·혼잡(5xx)·연결 끊김이면 다음 모델로. check가 던지면 그대로 실패
    private static func ask(payload: Data, cfg: Config, withURL: Bool, onChars: @escaping @MainActor (Int) -> Void,
                            check: (Generated) throws -> Void) async throws -> Generated {
        var last: Error = Failure(message: "AI 응답이 없습니다")
        for model in models {
            do {
                let g = try await stream(model: model, payload: payload, cfg: cfg, withURL: withURL, onChars: onChars)
                try check(g)
                return g
            } catch let e as HTTPFailure {
                last = e
                if e.status != 429 && e.status != 404 && e.status < 500 { break }
            } catch let e as URLError where e.code != .cancelled {
                last = e   // 연결 끊김·시간 초과도 다음 모델로 (웹에서 3.6 Flash가 'Failed to fetch'로 끊긴 적 있음)
            }
        }
        throw Failure(message: explain(last))
    }

    /// 스트리밍(SSE)으로 받아 글자 수를 진행률로 알린다
    private static func stream(model: String, payload: Data, cfg: Config, withURL: Bool, onChars: @escaping @MainActor (Int) -> Void) async throws -> Generated {
        struct Chunk: Decodable {
            struct Part: Decodable { var text: String?; var thought: Bool? }
            struct Content: Decodable { var parts: [Part]? }
            struct Meta: Decodable { struct Item: Decodable { var urlRetrievalStatus: String? }; var urlMetadata: [Item]? }
            struct Candidate: Decodable { var content: Content?; var urlContextMetadata: Meta? }
            struct APIError: Decodable { var code: Int?; var message: String? }
            var candidates: [Candidate]?
            var error: APIError?
        }
        var req = URLRequest(url: URL(string: "https://firebasevertexai.googleapis.com/v1beta/projects/\(cfg.projectId)/models/\(model):streamGenerateContent?alt=sse")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(cfg.apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = payload
        await onChars(0)
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            throw HTTPFailure(status: status, body: String(decoding: data.prefix(300), as: UTF8.self))
        }
        var text = "", read = false
        for try await line in bytes.lines where line.hasPrefix("data:") {
            let chunk = try JSONDecoder().decode(Chunk.self, from: Data(line.dropFirst(5).utf8))
            if let e = chunk.error { throw HTTPFailure(status: e.code ?? 500, body: e.message ?? "") }
            let c = chunk.candidates?.first
            text += (c?.content?.parts ?? []).filter { $0.thought != true }.compactMap(\.text).joined()
            if c?.urlContextMetadata?.urlMetadata?.contains(where: { $0.urlRetrievalStatus == "URL_RETRIEVAL_STATUS_SUCCESS" }) == true { read = true }
            await onChars(text.count)
        }
        return Generated(text: text, model: model, pageRead: withURL ? read : nil)
    }

    private static func explain(_ e: Error) -> String {
        if e is URLError { return "AI 서버와 연결이 끊겼습니다. 잠시 뒤 다시 시도하거나, ChatGPT로 만들어 가져오기 해 주세요." }
        guard let e = e as? HTTPFailure else { return e.localizedDescription }
        switch e.status {
        // 분당 한도(Flash-Lite 15회)일 수도, 하루 한도일 수도 있음 — Google이 구분해 주지 않음
        case 429: return "무료 사용 한도에 걸렸습니다. 1분 뒤 다시 해 보고, 그래도 안 되면 오늘 한도를 다 쓴 것이라 \(resetText)에 다시 채워집니다. 급하면 ChatGPT로 만들어 가져오기 해 주세요."
        case 500...: return "AI 서버가 지금 붐빕니다. 잠시 뒤 다시 시도하거나, ChatGPT로 만들어 가져오기 해 주세요."
        default: return "AI 요청 실패 (HTTP \(e.status)): \(e.body)"
        }
    }

    /// 상세페이지 캡처도 글자가 읽히게 넓이 1600·면적 1200만 픽셀까지 줄인 JPEG (웹 toJpegPart와 같은 기준)
    static func jpeg(_ data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              var w = p[kCGImagePropertyPixelWidth] as? Double, var h = p[kCGImagePropertyPixelHeight] as? Double else { return nil }
        if ((p[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5 { swap(&w, &h) }   // 세로로 찍은 사진은 EXIF로 돌려 보인다
        let s = min(1, 1600 / w, (12e6 / (w * h)).squareRoot())
        return Bean.compressedPhoto(data, maxPixel: Int((max(w, h) * s).rounded()))
    }

    // MARK: 하루 횟수 (웹 firebase.ts watchAiUsage·countAiUse와 같은 문서)

    private static let la = TimeZone(identifier: "America/Los_Angeles")!

    /// 무료 한도가 다시 채워지는 시각(미국 서부 자정)을 현지 시각으로: "오후 5시"
    static var resetText: String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = la
        let next = cal.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime) ?? .now
        return next.formatted(.dateTime.hour())
    }

    private static func usageURL(_ cfg: Config) -> URL {
        let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: la).year().month().day())
        return URL(string: "https://firestore.googleapis.com/v1/projects/\(cfg.projectId)/databases/(default)/documents/usage/\(day)")!
    }

    static func usedToday(_ auth: GoogleAuth) async throws -> Int {
        struct Doc: Decodable { struct Field: Decodable { var integerValue: String? }; var fields: [String: Field]? }
        let cfg = try await loadConfig()
        var req = URLRequest(url: usageURL(cfg))
        req.setValue("Bearer " + (try await firebaseToken(auth, cfg)), forHTTPHeaderField: "Authorization")
        do {
            let doc = try JSONDecoder().decode(Doc.self, from: try await send(req))
            return Int(doc.fields?["count"]?.integerValue ?? "0") ?? 0
        } catch let e as HTTPFailure where e.status == 404 {
            return 0
        } catch let e as HTTPFailure where e.status == 403 {
            throw Failure(message: "웹 빈위키에 초대된 Google 계정이 아닙니다 (\(auth.email ?? "")).")
        }
    }

    /// 레시피가 만들어졌을 때 1 올림(규칙: 1씩만 증가)
    static func countUse(_ auth: GoogleAuth) async throws {
        let cfg = try await loadConfig()
        let doc = usageURL(cfg).absoluteString.replacingOccurrences(of: "https://firestore.googleapis.com/v1/", with: "")
        let body: [String: Any] = ["writes": [["transform": ["document": doc, "fieldTransforms": [["fieldPath": "count", "increment": ["integerValue": "1"]]]]]]]
        var req = URLRequest(url: URL(string: "https://firestore.googleapis.com/v1/projects/\(cfg.projectId)/databases/(default)/documents:commit")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + (try await firebaseToken(auth, cfg)), forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await send(req)
    }

    /// 로그아웃·계정 변경 시 — 남은 토큰으로 이전 계정에 쓰지 않게
    static func forgetFirebase() { firebase = nil }

    /// Firebase ID 토큰과 uid(웹 members/{uid}) — Firestore 동기화용
    static func firebaseUser(_ auth: GoogleAuth) async throws -> (token: String, uid: String) {
        let token = try await firebaseToken(auth, try await loadConfig())
        return (token, firebase?.uid ?? "")
    }

    /// 앱의 Google 액세스 토큰으로 Firebase Auth 로그인 → Firebase ID 토큰(1시간). 웹과 같은 사용자(같은 이메일)로 규칙이 적용된다
    private static func firebaseToken(_ auth: GoogleAuth, _ cfg: Config) async throws -> String {
        if let firebase, firebase.expires > .now.addingTimeInterval(60) { return firebase.token }
        guard auth.isSignedIn else { throw Failure(message: "설정에서 Google 로그인을 하면 만들 수 있습니다.") }
        struct Res: Decodable { var idToken: String; var localId: String; var expiresIn: String }
        let access = try await auth.validAccessToken()
        var req = URLRequest(url: URL(string: "https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=\(cfg.apiKey)")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "postBody": "access_token=\(access)&providerId=google.com", "requestUri": "http://localhost", "returnSecureToken": true,
        ] as [String: Any])
        do {
            let r = try JSONDecoder().decode(Res.self, from: try await send(req))
            firebase = (r.idToken, r.localId, .now.addingTimeInterval(Double(r.expiresIn) ?? 3600))
            return r.idToken
        } catch let e as HTTPFailure where e.body.contains("INVALID_IDP_RESPONSE") {
            throw Failure(message: "웹 빈위키 로그인에 이 앱이 아직 허용되지 않았습니다 (관리자: Firebase 콘솔 › Authentication › Google › 외부 프로젝트 클라이언트 ID 허용 목록).")
        }
    }

    // MARK: HTTP

    private static func get(_ url: URL) async throws -> Data {
        try await send(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    static func send(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw HTTPFailure(status: status, body: String(decoding: data.prefix(300), as: UTF8.self)) }
        return data
    }
}

// MARK: - AI 맛 보정 (웹 model.ts TASTE_PRESETS·calibrationText·fitCalibration·applyCalibration·recipeChanges와 같은 규칙)

extension AIRecipe {
    /// 프리셋 = 프롬프트 '맛 표현별 기본 진단' 제목과 같은 말(모델이 진단표를 그대로 타게). 웹과 같은 목록
    static let tastePresets: [(group: String, items: [String])] = [
        ("맛", ["쓴맛이 난다", "떫다 / 입안이 마른다", "시다 / 산미가 날카롭다", "밋밋하다 / 물 같다", "너무 진하다", "단맛이 부족하다"]),
        ("향", ["향이 안 난다", "산미가 향을 가린다", "탄 맛 / 스모키", "여운이 짧다"]),
        ("추출", ["물이 너무 빨리 빠졌다", "물이 너무 늦게 빠졌다"]),
    ]

    /// 보정 요청문: 원두 한 줄 + 이전 레시피 JSON(가져오기 스키마, 키 정렬) + 피드백
    static func calibrationText(bean: Bean, brew: Brew, picks: [String], memo: String, time: String) -> String {
        let n = { (d: Double?) -> Any in d ?? NSNull() }
        let prev: [String: Any] = [
            "doseGrams": n(brew.doseGrams), "grind": brew.grind, "iceGrams": brew.isIced ? n(brew.iceGrams) : NSNull(), "iced": brew.isIced,
            "method": brew.method, "notes": brew.notes, "steps": brew.steps.map { ["at": $0.timeText, "grams": $0.grams, "note": $0.note] as [String: Any] },
            "time": brew.time, "variant": brew.variant, "waterGrams": n(brew.waterGrams), "waterTempC": brew.waterTempC.map { $0 as Any } ?? NSNull(),
        ]
        let json = (try? JSONSerialization.data(withJSONObject: prev, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let info = [bean.name, bean.roaster, bean.country, bean.process, bean.roastLevel].filter { !$0.isEmpty }.joined(separator: " / ")
        let memo = memo.trimmingCharacters(in: .whitespacesAndNewlines), time = time.trimmingCharacters(in: .whitespacesAndNewlines)
        // 쓸 그라인더를 명시 — 없으면 AI가 프롬프트 기본 5대를 다시 적음(웹 calibrationText와 같은 줄, 2026-12-03 측정 4/8건 → 0/8건)
        var seen = Set<String>()
        let grinders = brew.grindParts.map(grinderName).filter { seen.insert($0).inserted }
        return ["원두: \(info)\(bean.cupNotes.isEmpty ? "" : " / 컵노트 \(bean.cupNotes.joined(separator: ", "))")",
                "이전 레시피:\n\(json)",
                grinders.isEmpty ? nil : "쓸 그라인더: \(grinders.joined(separator: ", ")) (이전 표기 그대로, 다른 그라인더는 grind·notes 어디에도 적지 말 것)",
                "피드백: \(picks.isEmpty ? "(고른 항목 없음 — 메모 참고)" : picks.joined(separator: ", "))",
                memo.isEmpty ? nil : "메모: \(memo)", time.isEmpty ? nil : "실제 추출 시간: \(time)"].compactMap { $0 }.joined(separator: "\n")
    }

    /// AI 결과를 이전 레시피 자리에 맞춘다: 서빙·드리퍼·변형은 이전 그대로, 그라인더는 이전에 있던 것만
    /// (2026-12-03 실측 4건 중 2건이 이전 메모의 매버릭을 grind에 끼워 넣음 — 지침으로는 안 막혀 코드로)
    /// "타임모어 C3S 14클릭" → "타임모어 C3S", "홀츠클로츠 E80 35 Step" → "홀츠클로츠 E80" (웹 grinderName)
    static func grinderName(_ p: String) -> String {
        p.replacingOccurrences(of: #"\s+[\d.~–-]+\s*(클릭|[Ss]tep|단계)?\s*(\(추정\))?\s*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func fitCalibration(_ next: Brew, to old: Brew) -> Brew {
        let name = grinderName
        // 이름이 서로 포함되면 같은 그라인더("코만단테 22클릭"으로 적힌 옛 기록 ↔ AI의 "코만단테 C40 23클릭" — 2026-12-03 실측)
        let had = old.grindParts.map(name)
        let kept = next.grindParts.filter { p in let n = name(p); return had.contains { $0.contains(n) || n.contains($0) } }
        next.method = old.method; next.isIced = old.isIced; next.variant = old.variant
        if !old.isIced { next.iceGrams = nil } else if next.iceGrams == nil { next.iceGrams = old.iceGrams }   // AI가 iced를 빠뜨리면 변환 때 얼음이 빠짐
        if !had.isEmpty, !kept.isEmpty { next.grind = kept.joined(separator: " · ") }
        return next
    }

    /// 저장: 마셔 본 이전 ★는 지우지 않고 ★만 떼어 기록으로(평점을 줬으면 그 값), 새 레시피는 같은 자리 ★. 원두 정보는 그대로
    static func applyCalibration(_ next: Brew, replacing old: Brew, rating: Int?, in context: ModelContext) {
        guard let bean = old.bean else { return }
        old.isFavorite = false; old.rating = rating ?? old.rating; old.updatedAt = .now
        next.isFavorite = false; next.rating = 0; next.date = .now; next.updatedAt = .now
        context.insert(next)
        next.bean = bean
        bean.setFavorite(next)
        bean.updatedAt = .now
    }

    /// 보정 미리보기: 바뀐 값만 (항목, 이전, 새)
    static func changes(from a: Brew, to b: Brew) -> [(label: String, old: String, new: String)] {
        let g = { (d: Double?) in d?.gramsText ?? "—" }, c = { (t: Int?) in t.map { "\($0)℃" } ?? "—" }, t = { (s: String) in s.isEmpty ? "—" : s }
        let ga = a.grindParts, gb = b.grindParts
        let steps = { (x: Brew) in x.steps.map { "\($0.timeText) \($0.grams.formatted(.number.precision(.fractionLength(0...1))))" }.joined(separator: " · ") }
        var rows = [("원두", g(a.doseGrams), g(b.doseGrams)), ("물", g(a.waterGrams), g(b.waterGrams))]
        if a.isIced { rows.append(("얼음", g(a.iceGrams), g(b.iceGrams))) }
        rows += [("온도", c(a.waterTempC), c(b.waterTempC)), ("시간", t(a.time), t(b.time))]
        rows += (0..<max(ga.count, gb.count)).map { ("분쇄", $0 < ga.count ? ga[$0] : "—", $0 < gb.count ? gb[$0] : "—") }
        rows.append(("단계", steps(a), steps(b)))
        return rows.filter { $0.1 != $0.2 }.map { (label: $0.0, old: $0.1, new: $0.2) }
    }

    /// notes 맨 앞 `**보정 N차**` 섹션(다음 `**` 제목 전까지). 없으면 ""
    static func calibrationNote(_ notes: String) -> String {
        notes.range(of: #"\*\*보정[^*]*\*\*[\s\S]*?(?=\n\s*\*\*|$)"#, options: .regularExpression).map { String(notes[$0]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    }
}

/// 만드는 중인 작업 하나(앱 전체 공용). 시트를 닫아도 계속 돌고, 화면 오른쪽 아래 AIPill이 진행을 보여 준다(웹 ImportPage 스토어와 같은 역할)
@MainActor @Observable final class AIJob {
    static let shared = AIJob()

    enum Phase {
        case idle
        case running(started: Date, chars: Int)
        case draft(BeanImport, model: String, pageRead: Bool?)
        case failed(String)
    }

    var phase = Phase.idle
    var open = false                 // 시트 표시
    var url = ""
    var note = ""
    var photos: [Data] = []
    var left: Int?                   // 오늘 남은 횟수 (nil = 아직 모름)
    var equipment: AIRecipe.Equipment?   // 계정의 내 장비(설정에서 바꿈) — 레시피 카드 '내 그라인더'·AI 창 기본값. nil = 아직 모름(로그인 전·못 받음)
    var requestEquipment: AIRecipe.Equipment?   // 이번 요청 장비(AI 창에서 고친 것, nil = 계정 값 그대로). 계정엔 저장하지 않는다
    private(set) var expectedChars = AIRecipe.expectedChars(drippers: 3)   // 지금 작업의 진행률 기준
    var usageError: String?
    var saved: Bean?                 // 저장 직후 목록에서 선택할 원두

    var isRunning: Bool { if case .running = phase { true } else { false } }

    func refreshUsage(_ auth: GoogleAuth?) async {
        guard let auth else { return }
        do { left = max(0, AIRecipe.daily - (try await AIRecipe.usedToday(auth))); usageError = nil }
        catch { usageError = error.localizedDescription }
    }

    /// 계정 장비를 새로 받는다(설정·AI 창을 열 때 — 웹에서 바꿨을 수 있음). 로그인 전·실패면 그대로 둔다:
    /// 기본 장비를 계정 값처럼 채우면 로그인 뒤 loadEquipmentIfNeeded가 다시 받지 않고, 설정에서 그 기본값이 저장돼 웹 값을 덮을 수 있다
    func loadEquipment(_ auth: GoogleAuth?) async {
        guard let auth else { return }
        let before = equipment
        if let e = try? await AIRecipe.loadEquipment(auth), equipment == before { equipment = e }   // 받는 사이 설정에서 바꿨으면 그 값을 둔다
    }

    /// 레시피 카드의 '내 그라인더'(GrindChips)용 — 아직 모를 때 한 번만(카드가 여러 장이어도). 로그인 전·실패면 nil로 둬 전부 보이고 다음에 다시
    func loadEquipmentIfNeeded(_ auth: GoogleAuth?) async {
        #if DEBUG
        // `-debugGrinders "코만단테 C40,타임모어 S5 PRO"`: 로그인 없이 내 그라인더 접힘 화면 검증용
        if equipment == nil, let g = debugArg("-debugGrinders") { equipment = .init(drippers: AIRecipe.Equipment.standard.drippers, grinders: g.components(separatedBy: ",")) }
        #endif
        guard equipment == nil, !loadingEquipment else { return }
        loadingEquipment = true
        defer { loadingEquipment = false }
        await loadEquipment(auth)
    }
    private var loadingEquipment = false

    /// 계정 장비를 바꾸고 저장(설정 '내 장비'). 저장 못 하면 되돌리고 던진다 — 저장 안 된 값이 저장된 것처럼 남지 않게
    func setEquipment(_ e: AIRecipe.Equipment, _ auth: GoogleAuth) async throws {
        let old = equipment
        equipment = e
        do { try await AIRecipe.saveEquipment(e, auth) } catch { if equipment == e { equipment = old }; throw error }
    }

    /// equipment = 이번 요청 장비(AI 창 칩). 계정 값(self.equipment)은 쓰지 않는다 — 고른 드리퍼·그라인더가 그대로 프롬프트·진행률에 들어간다
    func start(_ auth: GoogleAuth, equipment: AIRecipe.Equipment) {
        let started = Date.now
        let expected = AIRecipe.expectedChars(drippers: equipment.drippers.count)
        expectedChars = expected
        phase = .running(started: started, chars: 0)
        let (url, note, photos) = (url, note, photos)
        #if os(iOS)
        // 다른 앱으로 가도 iOS가 잠깐(~30초) 더 돌려 준다. 그 뒤엔 앱이 멈춰 요청이 끊긴다
        let bg = UIApplication.shared.beginBackgroundTask(withName: "AI 레시피")
        #endif
        Task {
            defer {
                #if os(iOS)
                UIApplication.shared.endBackgroundTask(bg)
                #endif
            }
            do {
                let g = try await AIRecipe.generate(url: url, note: note, photos: photos, equipment: equipment) { [weak self] chars in
                    guard let self, case .running(started, let old) = self.phase else { return }
                    // 1%마다만 갱신 (글자마다 다시 그리지 않게)
                    if chars * 100 / expected != old * 100 / expected { self.phase = .running(started: started, chars: chars) }
                }
                let imp = try BeanImport.parse(g.text)
                if imp.isUnidentified { throw AIRecipe.Failure(message: "링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.") }
                guard case .running(started, _) = phase else { return }
                phase = .draft(imp, model: g.model, pageRead: g.pageRead)
                // 차감 기준 = 레시피가 만들어졌을 때(웹과 같음). 기록 실패는 결과를 막지 않는다
                try? await AIRecipe.countUse(auth)
                await refreshUsage(auth)
            } catch {
                guard case .running(started, _) = phase else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func save(into context: ModelContext, existing: [Bean]) -> Bean? {
        guard case .draft(let imp, _, _) = phase else { return nil }
        let bean = imp.apply(to: context, existing: existing, regenerate: true)
        // 원두 사진(사진이 없는 원두만): 올린 사진 첫 장, 링크만 줬으면 판매 페이지 대표 이미지(상품 카드 사진) — 2026-12-24 사용자 요청
        if bean.photo == nil {
            if let first = photos.first, let small = Bean.compressedPhoto(first) {
                bean.photo = small; bean.photoUpdatedAt = .now
            } else if let page = pageURL(url) {
                Task { await AIRecipe.attachPageImage(page, to: bean) }
            }
        }
        reset()
        open = false
        saved = bean
        return bean
    }

    /// "fritz.co.kr/…"처럼 스킴이 없어도 https로 (Bean.pageURL과 같은 규칙)
    private func pageURL(_ s: String) -> URL? {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let u = URL(string: s.contains("://") ? s : "https://" + s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host() != nil else { return nil }
        return u
    }

    /// 입력까지 비운다 (저장·버리기)
    func reset() { phase = .idle; url = ""; note = ""; photos = []; requestEquipment = nil }
}
