import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

@Model
final class Bean {
    var name = ""
    var roaster = ""
    var country = ""      // 원산지(국가)
    var region = ""       // 산지 / 재배지
    var farm = ""
    var altitude = ""     // "1,900~2,100m" 같은 범위 표기가 흔해 문자열
    var variety = ""
    var process = ""
    var roastLevel = ""   // 로스팅 포인트
    var isBlend = false   // 블렌드(여러 산지 혼합) 여부. 블렌드는 country에 구성 산지를 " · "로 이어 적는다
    /// "콜롬비아 · 브라질" / "에티오피아, 케냐" → ["콜롬비아", "브라질"]. 싱글 오리진은 한 개
    var countryParts: [String] { country.split { $0 == "·" || $0 == "," || $0 == "/" }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var url = ""          // 판매 페이지
    @Attribute(.externalStorage) var photo: Data?   // 패키지 사진 (긴 변 1200px JPEG)
    var cupNotes: [String] = []
    var memo = ""
    var createdAt = Date.now
    var uuid = UUID()             // 기기 간 동일성 (동기화)
    var updatedAt = Date.now      // 마지막 수정 시각. LWW 병합 기준 — 필드를 바꾸면 갱신할 것
    var photoUpdatedAt: Date?     // 사진 변경 시각. 사진은 스냅샷과 별도로 동기화
    /// 즐겨찾기(♥)·별점(0 = 없음) — 2026-12-16 팀원 요청. 기준 레시피 ★(Brew.isFavorite)·기록 평점(Brew.rating)과 다른, 원두 자체의 표시.
    /// 원두 정보와 따로 동기화(markedAt LWW)하고 웹은 원두 문서가 아닌 회원 문서 marks에 둔다: 0.9.15 이하 앱은 원두 문서를 통째로 다시 써서 새 칸을 지운다
    var liked = false
    var score = 0
    var markedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \Brew.bean) var brews: [Brew] = []

    init(name: String = "") { self.name = name }

    func mark(liked: Bool? = nil, score: Int? = nil) {
        if let liked { self.liked = liked }
        if let score { self.score = score }
        markedAt = .now
    }

    /// HOT 기준 레시피(★) → ICED ★ → 가장 최근 기록. ★가 여럿이면 드리퍼 목록 순·기본 변형 먼저 —
    /// brews는 순서 없는 관계라 `first { ★ }`는 열 때마다 다른 ★('연하게' 포함)를 집었다
    var favoriteBrew: Brew? {
        favoriteBrews(iced: false).first(where: \.isFavorite) ?? favoriteBrews(iced: true).first(where: \.isFavorite) ?? brews.max { $0.date < $1.date }
    }

    /// 해당 서빙(HOT/ICED)의 기준 레시피들 — 드리퍼(method)마다 하나씩, 드리퍼 목록 순. ★가 하나도 없으면 그 서빙의 가장 최근 기록 하나
    func favoriteBrews(iced: Bool) -> [Brew] {
        let same = brews.filter { $0.isIced == iced }
        let stars = same.filter(\.isFavorite).sorted { ($0.methodRank, $0.variant) < ($1.methodRank, $1.variant) }   // 드리퍼 목록 순, 같은 드리퍼면 기본("") 먼저
        return stars.isEmpty ? same.max { $0.date < $1.date }.map { [$0] } ?? [] : stars
    }

    /// 레시피 목록 카드용: 변형마다 하나(드리퍼 목록 순 첫 번째). 다른 드리퍼는 추출 카드에서 고른다
    func recipeCards(iced: Bool) -> [Brew] {
        var seen = Set<String>()
        return favoriteBrews(iced: iced).filter { seen.insert($0.variant).inserted }
    }

    /// 카드의 같은 서빙·변형 ★ 레시피들 (드리퍼 목록 순) — 추출 카드의 드리퍼 선택지
    func dripperSiblings(of brew: Brew) -> [Brew] {
        let list = favoriteBrews(iced: brew.isIced).filter { $0.variant == brew.variant }
        return list.contains(brew) ? list : [brew]
    }

    /// 해당 서빙의 첫 기준 레시피 (드리퍼 목록 순). 없으면 그 서빙의 가장 최근 기록
    func favoriteBrew(iced: Bool) -> Brew? { favoriteBrews(iced: iced).first }

    /// 해당 서빙 · 드리퍼 · 변형의 ★, 없으면 그 조합의 가장 최근 기록
    func favoriteBrew(iced: Bool, method: String, variant: String = "") -> Brew? {
        let same = brews.filter { $0.isIced == iced && $0.method == method && $0.variant == variant }
        return same.first { $0.isFavorite } ?? same.max { $0.date < $1.date }
    }

    /// brew를 ★로. 같은 서빙·드리퍼·변형의 다른 기록만 ★ 해제 (HOT/ICED × V60/칼리타 101 × 기본/연하게 … 조합마다 기준 레시피가 따로 있다)
    func setFavorite(_ brew: Brew) {
        for other in brews where other.isIced == brew.isIced && other.method == brew.method && other.variant == brew.variant && other !== brew && other.isFavorite {
            other.isFavorite = false; other.updatedAt = .now
        }
        if !brew.isFavorite { brew.isFavorite = true; brew.updatedAt = .now }
    }

    /// "fritz.co.kr/..."처럼 스킴이 없어도 열 수 있게 https를 붙인다. http(s)만 연다(다른 스킴은 다른 앱을 여는 링크가 될 수 있음 — 2026-12-03 보안 점검)
    var pageURL: URL? {
        let s = url.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, let u = URL(string: s.contains("://") ? s : "https://" + s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host() != nil else { return nil }
        return u
    }

    /// 사진을 긴 변 maxPixel 이하의 JPEG로 줄인다(EXIF 방향 반영). 이미지가 아니면 nil.
    static func compressedPhoto(_ data: Data, maxPixel: Int = 1200) -> Data? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixel] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}

/// 푸어 한 단계. atSeconds = 타이머 기준 시작 시각, grams = 저울의 누적 목표
struct PourStep: Codable, Hashable {
    var atSeconds: Int
    var grams: Double
    var note: String

    /// "45", "1:15", "01:15", " 2:45 " → 초. 그 외 nil
    static func seconds(from text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 1: return Int(parts[0]).flatMap { $0 >= 0 ? $0 : nil }
        case 2:
            guard let m = Int(parts[0]), let s = Int(parts[1]), m >= 0, (0..<60).contains(s) else { return nil }
            return m * 60 + s
        default: return nil
        }
    }

    /// 45 → "0:45"
    static func timeString(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    var timeText: String { Self.timeString(atSeconds) }

    /// 메모 속 유속 목표를 칩으로 뺀다: "4~5 g/s · 가는 나선형" → ("4~5 g/s", "가는 나선형"). 없으면 (nil, 메모)
    var flowSplit: (flow: String?, rest: String) {
        guard let r = note.range(of: #"\d+(\.\d+)?(\s*[~–-]\s*\d+(\.\d+)?)?\s*g/s"#, options: .regularExpression) else { return (nil, note) }
        let flow = note[r].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "g/s", with: " g/s")
        let rest = (note[..<r.lowerBound] + note[r.upperBound...])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ·,—-()"))
        return (flow, rest)
    }
}

/// 마실 양·원두·농도를 바꿔 보는 값 (저장되지 않음, 사용자 요청 2026-12-16 "용량이랑 그램수만 입력하면 계산되게"). 웹 model.ts applyPortion과 같은 규칙.
/// 용량만 → 레시피 비율대로 전부, 원두만 → 그 원두에 맞춰 전부, 둘 다 → 물·얼음은 용량, 원두는 적은 값(비율이 바뀜). 농도는 비율을 바꾼다
struct Portion: Equatable {
    var ml = "", dose = ""              // 입력 칸 글자 그대로. 비우면 레시피대로
    var ice = IceFill.recipeOnly        // 직접 적은 용량 = 완성 음료. 컵 프리셋을 고르면 '보통'(컵에 얼음이 차지하는 만큼 뺀다)
    var strength = Strength.normal

    /// "17,5" → 17.5. 빈칸·0 이하·숫자가 아니거나 5,000 초과(잘못 친 값)면 nil
    static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 && $0 <= 5000 ? $0 : nil }
    }
    var mlValue: Double? { Self.number(ml) }
    var doseValue: Double? { Self.number(dose) }
    /// 용량·원두를 둘 다 적으면 비율은 그 둘이 정한다 → 농도 버튼은 쉰다
    var fixesRatio: Bool { mlValue != nil && doseValue != nil }
    var isOriginal: Bool { mlValue == nil && doseValue == nil && strength == .normal }

    func applied(to brew: Brew) -> Brew {
        let strength = fixesRatio ? .normal : self.strength
        var plan = brew
        if let mlValue {
            plan = brew.scaled(toTotal: mlValue * (brew.isIced ? ice.factor : 1))
        } else if let doseValue, let dose = brew.doseGrams, dose > 0 {
            plan = brew.scaled(by: doseValue / dose / strength.factor)   // 연하게면 같은 원두에 물을 더
        }
        if let doseValue { return plan.withDose(grams: doseValue, variant: strength == .normal ? brew.variant : strength.variant) }
        return strength == .normal ? plan : plan.withDose(factor: strength.factor, variant: strength.variant)
    }

    /// 비율이 레시피와 달라졌을 때 한 줄. 3% 안쪽(반올림)이면 nil. ×0.6 이하·×1.4 이상은 원두·물만 바꿔서는 맛이 안 맞는다
    func ratioNote(brew: Brew, plan: Brew) -> String? {
        guard let d0 = brew.doseGrams, let d = plan.doseGrams, let w0 = brew.waterGrams, let w = plan.waterGrams, d0 > 0, w0 > 0, w > 0,
              let from = brew.finalRatioText ?? brew.ratioText, let to = plan.finalRatioText ?? plan.ratioText else { return nil }
        let k = (d / w) / (d0 / w0)
        guard abs(k - 1) > 0.03 else { return nil }
        let head = "비율 \(to) — 레시피(\(from))보다 \(k < 1 ? "연해요" : "진해요"). "
        if k <= 0.6 || k >= 1.4 { return head + "차이가 커서 분쇄도·온도도 다시 맞추는 게 좋아요" }
        return head + (k < 1 ? "떫으면 한 눈금 굵게" : "텁텁하면 한 눈금 가늘게")
    }
}

/// 레시피 + 테이스팅 기록. isFavorite = 이 원두의 서빙(HOT/ICED)별 기준 레시피
@Model
final class Brew {
    var date = Date.now
    var method = brewMethods[0]
    var isIced = false        // ICED = 브루잉 워터를 줄이고 서버에 얼음
    var doseGrams: Double?
    var waterGrams: Double?   // 브루잉 워터 총량. steps가 있으면 마지막 단계의 grams와 같다
    var iceGrams: Double?     // ICED만. 서버 얼음. 최종 음료 = waterGrams + iceGrams
    var waterTempC: Int?
    var grind = ""
    var time = ""         // 총 추출 시간 "2:45" 자유 텍스트
    var steps: [PourStep] = []
    var rating = 3        // 0 = 아직 안 마셔봄
    var notes = ""
    var isFavorite = false
    var variant = ""      // 변형 이름 (예: "연하게", "여자친구용"). 비면 기본. ★는 서빙 × 드리퍼 × 변형마다 하나
    var bean: Bean?
    var uuid = UUID()             // 기기 간 동일성 (동기화)
    var updatedAt = Date.now      // 마지막 수정 시각. LWW 병합 기준 — 필드를 바꾸면 갱신할 것

    /// 레시피 값만 복사. uuid·updatedAt은 새 기록의 것 (새 identity)
    init(template: Brew? = nil) {
        if let template { copyRecipe(from: template) }
    }

    /// 레시피 값만 복사 (날짜·평가·★·노트 제외)
    func copyRecipe(from t: Brew) {
        method = t.method; isIced = t.isIced; variant = t.variant
        doseGrams = t.doseGrams; waterGrams = t.waterGrams; iceGrams = t.iceGrams; waterTempC = t.waterTempC
        grind = t.grind; time = t.time; steps = t.steps
    }

    var servingLabel: String { isIced ? "ICED" : "HOT" }
    /// 드리퍼 목록 순서 (없는 드리퍼는 뒤)
    var methodRank: Int { brewMethods.firstIndex(of: method) ?? brewMethods.count }
    /// "V60 · 연하게" (변형이 없으면 "V60")
    var methodVariantLabel: String { variant.isEmpty ? method : "\(method) · \(variant)" }
    /// 드리퍼별 실사용 원두량 상한 (컵 스케일 경고용). 칼리타 101은 1~2인용이라 18g, 나머지는 V60 02 기준 30g
    var doseCap: Double { method == "칼리타 101" ? 18 : method.contains("스위치") ? 25 : 30 }

    /// 브루 비율 "1:16" (원두 : 브루잉 워터)
    var ratioText: String? { ratioText(water: waterGrams) }

    /// 최종 음료 비율. ICED는 (물+얼음)/원두, HOT은 ratioText와 같다. ICED인데 얼음이 없으면 nil
    var finalRatioText: String? {
        guard isIced else { return ratioText }
        guard let waterGrams, let iceGrams else { return nil }
        return ratioText(water: waterGrams + iceGrams)
    }

    private func ratioText(water: Double?) -> String? {
        guard let doseGrams, let water, doseGrams > 0 else { return nil }
        return "1:" + (water / doseGrams).formatted(.number.precision(.fractionLength(0...1)))
    }

    /// 최종 음료량(HOT = 물 + 바이패스 온수, ICED = 물 + 얼음). 물이 없거나 ICED인데 얼음 g가 없으면 nil — 얼음을 0으로 치면 농축액을 컵 크기로 늘려 버린다
    var totalGrams: Double? {
        guard let waterGrams else { return nil }
        guard isIced else { return waterGrams + (bypassGrams ?? 0) }
        guard let iceGrams else { return nil }
        return waterGrams + iceGrams
    }

    /// 바이패스 온수 g — 프롬프트가 steps의 grams에 넣지 않고 단계 설명에만 적는다("드리퍼 제거 후 온수 45g 바이패스").
    /// ponytail: "온수 N g" 표기만 읽는다. 다른 표기가 나오면 waterGrams처럼 필드로 올릴 것
    var bypassGrams: Double? {
        steps.lazy.compactMap { $0.note.firstMatch(of: /온수\s*(\d+(?:\.\d+)?)\s*g/).flatMap { Double($0.1) } }.first
    }

    /// 컵 용량에 맞춰 **비율은 그대로 두고 양만 곱한** 사본. 스케일할 수 없으면(총량 모름, 0 이하) 자기 자신을 돌려준다.
    func scaled(toTotal target: Double) -> Brew {
        guard let total = totalGrams, total > 0 else { return self }
        return scaled(by: target / total)
    }

    /// 모든 양을 k배 한 사본. 저장되지 않고, 시각·온도·분쇄도는 그대로다.
    /// 반올림: 단계 g는 정수, 얼음 정수, 원두 0.5g. 물은 마지막 단계 g로 다시 맞춰 `waterGrams == steps.last.grams`를 지킨다.
    /// 단계 설명 속 "온수 45g"·"얼음 120g"도 같이 곱한다 — 추출하면서 그대로 따라 붓는 숫자라 옛 양이 남으면 안 된다.
    func scaled(by k: Double) -> Brew {
        guard k > 0, k != 1 else { return self }
        let copy = Brew(template: self)
        copy.steps = steps.map {
            let note = $0.note.replacing(/(온수|얼음)(\s*)(\d+(?:\.\d+)?)(\s*g)/) { m in "\(m.1)\(m.2)\(Int(((Double(m.3) ?? 0) * k).rounded()))\(m.4)" }
            return PourStep(atSeconds: $0.atSeconds, grams: ($0.grams * k).rounded(), note: note)
        }
        copy.waterGrams = copy.steps.last?.grams ?? waterGrams.map { ($0 * k).rounded() }
        copy.iceGrams = isIced ? iceGrams.map { ($0 * k).rounded() } : nil
        copy.doseGrams = doseGrams.map { ($0 * k * 2).rounded() / 2 }
        return copy
    }

    /// 농도 프리셋: **원두만** 곱하고 물·얼음·시각·온도·분쇄는 그대로 둔 사본 (저장되지 않음).
    /// GPT가 "연하게" 버전을 만들 때 쓴 규칙과 같다: 20g·180g(1:9) → 15g·180g(1:12), 분쇄·온도 유지.
    /// 비율을 바꾸면 추출률도 바뀌므로 큰 폭(×0.6 이하, ×1.4 이상)은 분쇄·온도를 다시 맞추는 편이 맞다 — 그건 GPT 모드 B.
    func withDose(factor: Double, variant: String) -> Brew {
        guard let dose = doseGrams, dose > 0, factor > 0, factor != 1 else { return self }
        return withDose(grams: (dose * factor * 2).rounded() / 2, variant: variant)
    }

    /// 원두를 grams로 바꾼 사본. 물·얼음은 그대로.
    /// 블룸은 원두 대비 같은 비율로 다시 잡고, 중간 푸어는 블룸~최종 사이 간격을 유지해 재배치한다. 마지막 단계 g = 물.
    func withDose(grams: Double, variant: String) -> Brew {
        guard grams > 0, grams != doseGrams || variant != self.variant else { return self }
        let copy = Brew(template: self)
        copy.doseGrams = grams
        copy.variant = variant
        // 0.5g 미만 차이(원두 반올림)로는 푸어를 다시 나누지 않는다
        guard let dose = doseGrams, dose > 0, abs(grams - dose) >= 0.5,
              steps.count >= 2, let bloom = steps.first?.grams, let final = steps.last?.grams, final > bloom else { return copy }
        let newBloom = min(final, (bloom * grams / dose).rounded())
        let scale = (final - newBloom) / (final - bloom)
        copy.steps = steps.enumerated().map { i, s in
            let grams = i == 0 ? newBloom : i == steps.count - 1 ? s.grams : (newBloom + (s.grams - bloom) * scale).rounded()
            return PourStep(atSeconds: s.atSeconds, grams: grams, note: s.note)
        }
        return copy
    }

    /// 자유 텍스트에서 첫 "얼음 110g" / "얼음 120 g" → 110. 없으면 nil
    static func iceGrams(in texts: [String]) -> Double? {
        for text in texts {
            if let m = text.firstMatch(of: /얼음\s*(\d+(?:\.\d+)?)\s*g/), let g = Double(m.1), g > 0 { return g }
        }
        return nil
    }

    /// "5단계 · 0:00 45g → 2:45 240g"
    var stepsSummary: String? {
        guard let first = steps.first, let last = steps.last else { return nil }
        let g = { ($0 as Double).formatted(.number.precision(.fractionLength(0...1))) + "g" }
        var text = "\(steps.count)단계 · \(first.timeText) \(g(first.grams))"
        if steps.count > 1 { text += " → \(last.timeText) \(g(last.grams))" }
        return text
    }

    var stars: String {
        String(repeating: "★", count: max(0, min(5, rating))) + String(repeating: "☆", count: max(0, 5 - rating))
    }
}

/// 삭제 기록. 다른 기기에서 같은 항목을 되살리지 않도록 uuid를 남긴다 (90일 후 정리)
@Model
final class Tombstone {
    var uuid: UUID
    var kind: String          // "bean" | "brew"
    var deletedAt = Date.now

    init(uuid: UUID, kind: String) { self.uuid = uuid; self.kind = kind }
}

let brewMethods = ["V60", "V60 NEO", "V60 NEO 스위치", "하리오 스위치", "칼리타 101", "칼리타 웨이브", "오리가미", "클레버", "에어로프레스", "프렌치프레스", "모카포트", "에스프레소", "콜드브루", "기타"]   // 웹 model.ts BREW_METHODS와 같게

/// 드리퍼 정렬 순서: 목록에 있는 것 먼저(목록 순), 없는 것은 이름순으로 뒤에
func methodOrder(_ method: String) -> (Int, String) { (brewMethods.firstIndex(of: method) ?? brewMethods.count, method) }

/// 드리퍼 표기 통일: "칼리타"·"Kalita 101"·"하리오 V60" 같은 변형을 목록 이름으로. 모르는 값은 그대로
func canonicalMethod(_ raw: String) -> String {
    let key = matchKey(raw)
    let aliases: [String: String] = [
        "칼리타": "칼리타 101", "kalita": "칼리타 101", "칼리타101": "칼리타 101", "kalita101": "칼리타 101",
        "칼리타웨이브": "칼리타 웨이브", "kalitawave": "칼리타 웨이브", "웨이브": "칼리타 웨이브",
        "v60": "V60", "하리오v60": "V60", "hariov60": "V60", "하리오": "V60",
        "v60네오": "V60 NEO", "네오": "V60 NEO", "하리오v60neo": "V60 NEO", "hariov60neo": "V60 NEO", "neo": "V60 NEO",
        "origami": "오리가미", "origamiair": "오리가미", "오리가미에어": "오리가미", "clever": "클레버", "클레버드리퍼": "클레버", "cleverdripper": "클레버",
        "switch": "V60 NEO 스위치", "스위치": "V60 NEO 스위치", "하리오스위치": "하리오 스위치", "harioswitch": "하리오 스위치", "neo스위치": "V60 NEO 스위치", "네오스위치": "V60 NEO 스위치", "v60neoswitch": "V60 NEO 스위치", "neoswitch": "V60 NEO 스위치", "aeropress": "에어로프레스",
    ]
    if let hit = aliases[key] { return hit }
    return brewMethods.first { matchKey($0) == key } ?? raw.trimmingCharacters(in: .whitespaces)
}

/// 그라인더 조각("S5 PRO 6.1", "매버릭 85클릭")이 장비 이름("타임모어 S5 PRO", "홀츠클로츠 매버릭 1.0")의 것인지 — 웹 splitGrind와 같은 규칙:
/// 끝의 눈금을 뗀 이름(grinderName, 모델명 C40·E80은 남음)을 띄어쓰기·대소문자 무시하고, 어느 쪽이 다른 쪽을 포함해도 같은 그라인더
func grindPart(_ part: String, isFor grinder: String) -> Bool {
    let key = { (s: String) in s.filter { !$0.isWhitespace }.lowercased() }
    let model = key(AIRecipe.grinderName(part)), name = key(grinder)
    return !model.isEmpty && (name.contains(model) || model.contains(name))   // 빈 키는 모든 이름에 포함돼 버린다
}

/// 내 장비 그라인더의 조각만. nil = 전부 보여 준다: 장비를 모름 · 5대 전부(기본) · 맞는 조각 없음 (웹 splitGrind와 같음)
func myGrindParts(_ parts: [String], grinders: [String]?) -> [String]? {
    guard let grinders, grinders.count < AIRecipe.grinders.count else { return nil }
    let mine = parts.filter { part in grinders.contains { grindPart(part, isFor: $0) } }
    return mine.isEmpty ? nil : mine
}

/// 봇을 막아 AI(Gemini 링크 읽기)가 못 여는 쇼핑몰 이름, 아니면 nil — 2026-12-11 실측: 스마트스토어 429, 쿠팡 403. 웹 model.ts blockedShop과 같은 규칙
func blockedShop(_ url: String) -> String? {
    guard let h = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines))?.host()?.lowercased() else { return nil }
    let under = { (d: String) in h == d || h.hasSuffix("." + d) }
    return under("smartstore.naver.com") || under("brand.naver.com") ? "네이버 스마트스토어" : under("coupang.com") ? "쿠팡" : nil
}

/// "레몬, 꿀,  " → ["레몬", "꿀"]. 공백 제거, 빈 항목과 중복(existing 포함) 제외.
func splitCupNotes(_ text: String, excluding existing: [String] = []) -> [String] {
    var seen = Set(existing)
    return text.split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && seen.insert($0).inserted }
}

// MARK: - ChatGPT JSON 가져오기 (스키마: ChatGPT_Prompt.md의 📦 섹션)

struct BeanImport: Decodable {
    struct BeanDTO: Decodable {
        var name: String
        var roaster, country, region, farm, altitude, variety, process, roastLevel, url, memo: String?
        var cupNotes: [String]?
        var blend: Bool?
    }
    struct StepDTO: Decodable {
        var at: String?       // "m:ss" 또는 초. 숫자로 와도 문자열로 받는다
        var grams: Double?
        var note: String?

        private enum CodingKeys: CodingKey { case at, grams, note }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            at = (try? c.decode(String.self, forKey: .at)) ?? (try? c.decode(Double.self, forKey: .at)).map { String(Int($0)) }
            grams = try? c.decode(Double.self, forKey: .grams)
            note = try? c.decode(String.self, forKey: .note)
        }
    }
    struct BrewDTO: Decodable {
        var method, grind, time, notes: String?
        var doseGrams, waterGrams, iceGrams, waterTempC: Double?
        var rating: Int?
        var isFavorite, iced: Bool?
        var steps: [StepDTO]?
        var variant: String?
    }
    var bean: BeanDTO
    var brews: [BrewDTO]?

    /// AI가 원두를 못 알아보고 지어낸 결과(2026-12-03 실측: `미지의 블렌드 (추정)` / 로스터 `미확인 (추정)`) — 웹 model.ts isUnidentified와 같은 기준
    var isUnidentified: Bool {
        [bean.name, bean.roaster ?? ""].contains { $0.contains("(추정)") || $0.contains("미확인") } || bean.name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 코드블록·설명이 섞여 있어도 첫 `{`부터 마지막 `}`까지만 파싱한다.
    static func parse(_ text: String) throws -> BeanImport {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "JSON 객체가 없습니다"))
        }
        var result = try JSONDecoder().decode(BeanImport.self, from: Data(text[start...end].utf8))
        // AI가 자주 내는 표기 정리(2026-11-27 평가, 웹 parseImport와 같음): 상품명 머리표, '확인되지 않음'. 미디움은 BeanOptions 별칭
        result.bean.name = stripTags(result.bean.name)
        for key in [\BeanDTO.roaster, \.country, \.region, \.farm, \.altitude, \.variety, \.process, \.roastLevel]
        where result.bean[keyPath: key]?.trimmingCharacters(in: .whitespaces) == "확인되지 않음" { result.bean[keyPath: key] = "" }
        guard !result.bean.name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bean.name이 비어 있습니다"))
        }
        return result
    }

    /// 상품명 앞 머리표([잔량 54kg]·[신규입고])를 뺀 이름. 머리표뿐이면 그대로
    static func stripTags(_ name: String) -> String {
        let s = name.replacingOccurrences(of: #"^(\s*\[[^\]]*\])+\s*"#, with: "", options: .regularExpression)
        return s.isEmpty ? name : s
    }

    /// 같은 이름의 원두가 있으면 그 원두에 기록 추가, 없으면 새 원두 생성. 반환: 대상 원두
    /// 이름·로스터리는 띄어쓰기·대소문자만 달라도 기존 표기로 맞춘다(웹 alignImport와 같음).
    /// `regenerate`(AI로 만들기·붙여넣기 — 웹 mergeImport와 같은 규칙, 2026-12-03부터 붙여넣기도): 기존 원두면 정보도 갱신하고,
    /// 같은 서빙 × 드리퍼 × 변형의 ★ 중 아직 마셔 보지 않은(평점 0) 레시피는 지운다. 평점을 준 기록은 남기고 ★만 옮긴다.
    /// false(기록만 쌓기)는 테스트에서만 쓴다.
    @discardableResult
    func apply(to context: ModelContext, existing: [Bean], regenerate: Bool = false) -> Bean {
        let loose = { (s: String) in Self.stripTags(s).filter { !$0.isWhitespace }.lowercased() }   // 머리표 붙은 채 저장된 원두도 같은 원두로
        let found = existing.first { loose($0.name) == loose(bean.name) }
        let roaster = existing.first { !$0.roaster.isEmpty && loose($0.roaster) == loose(bean.roaster ?? "") }?.roaster
        let target = found ?? makeBean(in: context, roaster: roaster)
        if let found, regenerate { fill(found, roaster: roaster) }
        for dto in brews ?? [] {
            let brew = Self.makeBrew(dto)
            if dto.isFavorite ?? false {
                let stale = regenerate ? target.brews.filter { $0.isFavorite && $0.rating == 0 && $0.isIced == brew.isIced && $0.method == brew.method && $0.variant == brew.variant } : []
                target.setFavorite(brew)
                stale.forEach(context.delete(brew:))
            }
            context.insert(brew)
            brew.bean = target
        }
        return target
    }

    /// JSON 기록 하나 → Brew (아직 컨텍스트 밖, ★·원두 연결 전). 가져오기와 AI 맛 보정 미리보기가 같이 쓴다
    static func makeBrew(_ dto: BrewDTO) -> Brew {
        let brew = Brew()
        // 구 스키마 호환: "V60 ICED" → ICED + "V60"
        let method = (dto.method ?? "").replacingOccurrences(of: "ICED", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces)
        brew.method = method.isEmpty ? brewMethods[0] : canonicalMethod(method)
        brew.isIced = dto.iced == true || dto.method?.localizedCaseInsensitiveContains("ICED") == true
        brew.iceGrams = brew.isIced ? dto.iceGrams : nil
        brew.doseGrams = dto.doseGrams
        brew.steps = (dto.steps ?? []).compactMap { s in
            s.grams.map { PourStep(atSeconds: PourStep.seconds(from: s.at ?? "") ?? 0, grams: $0, note: s.note ?? "") }
        }
        brew.waterGrams = dto.waterGrams ?? brew.steps.last?.grams
        brew.waterTempC = dto.waterTempC.map { Int($0.rounded()) }
        brew.grind = dto.grind ?? ""
        brew.time = dto.time ?? ""
        brew.notes = dto.notes ?? ""
        brew.rating = dto.rating ?? 0
        brew.variant = (dto.variant ?? "").trimmingCharacters(in: .whitespaces)
        return brew
    }

    private func makeBean(in context: ModelContext, roaster: String?) -> Bean {
        let b = Bean(name: bean.name)
        fill(b, roaster: roaster)
        context.insert(b)
        return b
    }

    /// 들어온 값 중 비어 있지 않은 것만 덮어쓴다 (새 원두는 전부)
    private func fill(_ b: Bean, roaster: String?) {
        func set(_ key: ReferenceWritableKeyPath<Bean, String>, _ value: String) { if !value.isEmpty { b[keyPath: key] = value } }
        set(\.roaster, roaster ?? bean.roaster ?? "")
        set(\.country, canonical(bean.country, in: BeanOptions.countries))
        set(\.region, bean.region ?? "")
        set(\.farm, bean.farm ?? "")
        set(\.altitude, bean.altitude ?? "")
        set(\.variety, canonical(bean.variety, in: BeanOptions.varieties))
        set(\.process, canonical(bean.process, in: BeanOptions.processes))
        set(\.roastLevel, canonical(bean.roastLevel, in: BeanOptions.roastLevels))
        set(\.url, bean.url ?? "")
        set(\.memo, bean.memo ?? "")
        if bean.blend == true { b.isBlend = true }
        var seen = Set<String>()
        let notes = (bean.cupNotes ?? []).map { FlavorWheel.canonicalName($0) ?? $0 }.filter { seen.insert($0).inserted }
        if !notes.isEmpty { b.cupNotes = Array(notes.prefix(5)) }   // 프롬프트 규칙 5개 이내(원문은 memo)
        b.updatedAt = .now
    }

    /// 로스터 표기("Washed", "약배전")를 목록 표준 이름으로. 목록에 없으면 원문 유지.
    private func canonical(_ raw: String?, in groups: [BeanOptionGroup]) -> String {
        raw.map { BeanOptions.canonicalName($0, in: groups) ?? $0 } ?? ""
    }
}
