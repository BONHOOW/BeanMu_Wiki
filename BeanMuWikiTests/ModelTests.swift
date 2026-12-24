import Testing
import SwiftData
import UIKit
@testable import BeanMuWiki

@MainActor
struct ModelTests {
    @Test func conditionStripBalancesRows() {
        // 7칸(ICED)은 4+3, 5칸(HOT)은 3+2, 4칸은 한 줄, 3열 한도면 7칸은 3+3+1, 빈 목록은 0
        #expect(ConditionStrip.balanced(count: 7, maxColumns: 4) == (2, 4))
        #expect(ConditionStrip.balanced(count: 5, maxColumns: 4) == (2, 3))
        #expect(ConditionStrip.balanced(count: 6, maxColumns: 4) == (2, 3))
        #expect(ConditionStrip.balanced(count: 4, maxColumns: 4) == (1, 4))
        #expect(ConditionStrip.balanced(count: 7, maxColumns: 3) == (3, 3))
        #expect(ConditionStrip.balanced(count: 0, maxColumns: 4) == (0, 0))
    }

    /// 구조화된 공지(소제목·항목·어디서·안내)를 읽고, 예전 형식(body만)도 그대로 읽는다 — web/public/notices.json과 같은 모양
    @Test func noticeStructuredParse() {
        let json = #"{"notices":[{"id":"n2","date":"2026-12-10","title":"제목","summary":"요약","sections":[{"title":"새로 생긴 것","items":[{"title":"피드백 탭","text":"남겨 주세요","path":"웹 › 피드백"},{"title":"공지 탭"}]}],"note":"안내","body":"예전 앱용","minBuild":27},{"id":"n1","title":"예전","body":"**굵게**"}]}"#
        let feed = Notices.parse(Data(json.utf8))
        #expect(feed.count == 2)
        #expect(feed[0].sections?.first?.items.map(\.title) == ["피드백 탭", "공지 탭"] && feed[0].sections?.first?.items.first?.path == "웹 › 피드백")
        #expect(feed[0].summary == "요약" && feed[0].note == "안내" && feed[0].dateLabel == "12월 10일" && feed[0].minBuild == 27)
        #expect(feed[1].sections == nil && feed[1].body == "**굵게**" && feed[1].dateLabel == nil)
    }

    /// 업데이트 공지 '봤음' 규칙(웹 noticesToShow와 같음) + 앱 전용 minBuild
    @Test func noticeSeenRules() {
        let n = { (id: String, min: Int?) in Notice(id: id, title: id, minBuild: min) }
        let feed = [n("5", 99), n("4", nil), n("3", 27), n("2", nil), n("1", nil), n("0", nil)]   // 최신이 앞
        #expect(Notices.unseen(feed, seen: nil, build: 27).map(\.id) == ["4"])                  // 새 설치: 최신 하나만(5는 minBuild 99라 빠짐)
        #expect(Notices.unseen(feed, seen: ["4"], build: 27).map(\.id) == ["3", "2", "1"])     // 안 본 것만 최대 3개
        #expect(Notices.unseen(feed, seen: ["4", "2"], build: 26).map(\.id) == ["1", "0"])     // minBuild 27은 26에서 안 보임
        #expect(Notices.unseen([], seen: nil, build: 27).isEmpty)
        let seen = Notices.dismissed(feed, seen: ["x", "4"], build: 27)
        #expect(seen == ["x", "4", "3", "2", "1", "0"])                                          // 닫으면 보일 공지 전부(5는 아직 아님)
        #expect(Notices.unseen(feed, seen: seen, build: 27).isEmpty)
        #expect(Notices.unseen(feed, seen: seen, build: 99).map(\.id) == ["5"])                // 그 빌드로 올리면 뜸

        // notices.json 모양(웹과 같은 파일): 전체 필드 · id·title만 · 빈 목록 · 배포 전 HTML(빈 목록)
        let json = #"{"notices": [{"id": "2026-12-10-equipment", "date": "2026-12-10", "title": "T", "body": "**굵게**\n• 항목", "minBuild": 27}, {"id": "b", "title": "B"}]}"#
        let parsed = Notices.parse(Data(json.utf8))
        #expect(parsed.map(\.id) == ["2026-12-10-equipment", "b"] && parsed[0].minBuild == 27 && parsed[0].body == "**굵게**\n• 항목" && parsed[1].date == nil)
        #expect(Notices.parse(Data(#"{"notices": []}"#.utf8)).isEmpty)
        #expect(Notices.parse(Data("<!doctype html><html></html>".utf8)).isEmpty)
    }

    @Test func ratioText() {
        let brew = Brew()
        brew.doseGrams = 15; brew.waterGrams = 240
        #expect(brew.ratioText == "1:16")
        brew.doseGrams = 14; brew.waterGrams = 200
        #expect(brew.ratioText == "1:14.3")
        brew.doseGrams = 0
        #expect(brew.ratioText == nil)
        brew.doseGrams = nil
        #expect(brew.ratioText == nil)
    }

    @Test func stars() {
        let brew = Brew()
        brew.rating = 0; #expect(brew.stars == "☆☆☆☆☆")
        brew.rating = 3; #expect(brew.stars == "★★★☆☆")
        brew.rating = 5; #expect(brew.stars == "★★★★★")
    }

    /// 레시피 카드의 내 그라인더: 눈금만 떼고 띄어쓰기 무시·양방향 포함으로 장비 이름과 맞춘다. 5대 전부·모름·맞는 것 없음이면 nil(전부 보임)
    @Test func blockedShops() {
        #expect(blockedShop("https://smartstore.naver.com/jeunggaro/products/13789118019?NaPm=ct%3D1") == "네이버 스마트스토어")
        #expect(blockedShop(" https://m.smartstore.naver.com/a/products/1 ") == "네이버 스마트스토어")
        #expect(blockedShop("https://www.coupang.com/vp/products/1") == "쿠팡")
        #expect(blockedShop("https://momos.co.kr/product/1") == nil)
        #expect(blockedShop("https://notsmartstore.naver.com.evil.com/") == nil)
        #expect(blockedShop("스마트스토어") == nil)
    }

    @Test func myGrinderParts() {
        let parts = ["타임모어 C3S 13클릭", "S5 PRO 6.1", "코만단테 C40 23클릭", "홀츠클로츠 E80 33 Step", "매버릭 85클릭"]
        #expect(grindPart("S5 PRO 6.1", isFor: "타임모어 S5 PRO") && !grindPart("S5 PRO 6.1", isFor: "타임모어 C3S"))
        #expect(grindPart("매버릭 85클릭", isFor: "홀츠클로츠 매버릭 1.0") && !grindPart("매버릭 85클릭", isFor: "홀츠클로츠 E80"))
        #expect(grindPart("홀츠클로츠 E80 33 Step", isFor: "홀츠클로츠 E80") && !grindPart("홀츠클로츠 E80 33 Step", isFor: "홀츠클로츠 매버릭 1.0"))
        #expect(grindPart("코만단테 24클릭", isFor: "코만단테 C40") && grindPart("S5 PRO 4.0~4.5", isFor: "타임모어 S5 PRO"))
        #expect(!grindPart("타임모어 C3S 13클릭", isFor: "타임모어 S5 PRO") && !grindPart("24클릭", isFor: "코만단테 C40"))
        #expect(myGrindParts(parts, grinders: ["코만단테 C40", "홀츠클로츠 매버릭 1.0"]) == ["코만단테 C40 23클릭", "매버릭 85클릭"])
        #expect(myGrindParts(parts, grinders: AIRecipe.grinders) == nil)   // 기본(5대 전부)
        #expect(myGrindParts(parts, grinders: nil) == nil)                 // 모름
        #expect(myGrindParts(["V60 전용 중간"], grinders: ["코만단테 C40"]) == nil)   // 맞는 것 없음
    }

    @Test func favoriteBrewPrefersStarThenLatest() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = Bean(name: "A"); context.insert(bean)
        let old = Brew(); old.date = .now.addingTimeInterval(-3600); context.insert(old); old.bean = bean
        let new = Brew(); context.insert(new); new.bean = bean
        #expect(bean.favoriteBrew === new)
        old.isFavorite = true
        #expect(bean.favoriteBrew === old)
    }

    /// ICED ★를 지정해도 HOT ★는 남는다. 같은 서빙의 ★만 교체된다
    @Test func favoritePerServing() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = Bean(name: "A"); context.insert(bean)
        let hot = Brew(); context.insert(hot); hot.bean = bean
        let hot2 = Brew(); context.insert(hot2); hot2.bean = bean
        let iced = Brew(); iced.isIced = true; context.insert(iced); iced.bean = bean
        bean.setFavorite(hot)
        bean.setFavorite(iced)
        #expect(hot.isFavorite && iced.isFavorite)
        #expect(bean.favoriteBrew(iced: true) === iced && bean.favoriteBrew(iced: false) === hot && bean.favoriteBrew === hot)
        bean.setFavorite(hot2)
        #expect(!hot.isFavorite && hot2.isFavorite && iced.isFavorite)
        #expect(bean.favoriteBrew === hot2)
    }

    /// 같은 서빙이라도 드리퍼가 다르면 ★가 각각 남는다. 같은 서빙·같은 드리퍼의 ★만 교체된다
    @Test func favoritePerDripper() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = Bean(name: "A"); context.insert(bean)
        let v60 = Brew(); context.insert(v60); v60.bean = bean
        let kalita = Brew(); kalita.method = "칼리타 101"; context.insert(kalita); kalita.bean = bean
        let v60b = Brew(); v60b.date = .now.addingTimeInterval(60); context.insert(v60b); v60b.bean = bean
        bean.setFavorite(v60); bean.setFavorite(kalita)
        #expect(v60.isFavorite && kalita.isFavorite)
        #expect(bean.favoriteBrews(iced: false).map(\.method) == ["V60", "칼리타 101"])   // 드리퍼 목록 순
        #expect(bean.favoriteBrew(iced: false) === v60 && bean.favoriteBrew(iced: false, method: "칼리타 101") === kalita)
        bean.setFavorite(v60b)
        #expect(!v60.isFavorite && v60b.isFavorite && kalita.isFavorite)
        #expect(bean.favoriteBrews(iced: true).isEmpty && bean.favoriteBrew(iced: true, method: "V60") == nil)
    }

    /// 같은 서빙·드리퍼라도 변형 이름이 다르면 ★가 각각 남는다 (기본 + "연하게")
    @Test func favoritePerVariant() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = Bean(name: "만추"); context.insert(bean)
        let base = Brew(); base.isIced = true; base.doseGrams = 20; context.insert(base); base.bean = bean
        let light = Brew(); light.isIced = true; light.doseGrams = 15; light.variant = "연하게"; context.insert(light); light.bean = bean
        bean.setFavorite(base); bean.setFavorite(light)
        #expect(base.isFavorite && light.isFavorite)
        #expect(bean.favoriteBrews(iced: true).map(\.variant) == ["", "연하게"])   // 기본 먼저
        #expect(bean.favoriteBrew(iced: true, method: "V60", variant: "연하게") === light && bean.favoriteBrew(iced: true, method: "V60") === base)
        let light2 = Brew(); light2.isIced = true; light2.variant = "연하게"; context.insert(light2); light2.bean = bean
        bean.setFavorite(light2)
        #expect(!light.isFavorite && light2.isFavorite && base.isFavorite)
        #expect(Brew(template: light2).variant == "연하게")   // 템플릿 복사에 변형 포함
    }

    @Test func importVariant() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(#"{"bean": {"name": "만추"}, "brews": [{"method": "칼리타 101", "iced": true, "doseGrams": 15, "waterGrams": 180, "iceGrams": 120, "variant": " 여자친구용 ", "isFavorite": true}, {"method": "칼리타 101", "iced": true, "doseGrams": 20, "waterGrams": 180, "iceGrams": 120, "isFavorite": true}]}"#).apply(to: context, existing: [])
        #expect(bean.brews.filter(\.isFavorite).count == 2)   // 변형이 달라 둘 다 ★
        #expect(bean.brews.contains { $0.variant == "여자친구용" && $0.doseGrams == 15 })
    }

    /// 띄어쓰기·대소문자만 다른 이름·로스터리는 기존 표기로. 붙여넣기(모드 B)는 기록을 쌓고, AI 다시 만들기는 안 마셔 본 ★만 교체
    @Test func importAlignsNamesAndRegenerateReplacesUntastedStars() throws {
        let container = try makeContainer(); let context = container.mainContext
        let first = try BeanImport.parse(#"{"bean": {"name": "할로 베리티", "roaster": "니토 로스터스", "memo": "옛 메모"}, "brews": [{"method": "V60", "iced": true, "doseGrams": 20, "waterGrams": 180, "isFavorite": true}, {"method": "V60", "doseGrams": 15, "waterGrams": 240, "isFavorite": true}]}"#).apply(to: context, existing: [])
        first.brews.first { !$0.isIced }!.rating = 4   // HOT은 마셔 보고 평점을 줌

        let other = try BeanImport.parse(#"{"bean": {"name": "다른 원두", "roaster": "니토로스터스"}}"#).apply(to: context, existing: [first])
        #expect(other.roaster == "니토 로스터스")

        let calibrated = try BeanImport.parse(#"{"bean": {"name": "할로베리티"}, "brews": [{"method": "V60", "iced": true, "doseGrams": 20, "waterGrams": 175, "isFavorite": true}]}"#).apply(to: context, existing: [first, other])
        #expect(calibrated === first && first.brews.count == 3)   // 붙여넣기: 예전 ★는 기록으로 남는다

        let json = #"{"bean": {"name": "할로 베리티 ", "memo": "새 메모"}, "brews": [{"method": "V60", "iced": true, "doseGrams": 20, "waterGrams": 170, "isFavorite": true}, {"method": "V60", "doseGrams": 15, "waterGrams": 250, "isFavorite": true}]}"#
        let again = try BeanImport.parse(json).apply(to: context, existing: [first, other], regenerate: true)
        try context.save()
        #expect(again === first && first.name == "할로 베리티" && first.memo == "새 메모" && first.roaster == "니토 로스터스")
        let iced = first.brews.filter(\.isIced), hot = first.brews.filter { !$0.isIced }
        #expect(iced.map(\.waterGrams) .sorted { ($0 ?? 0) < ($1 ?? 0) } == [170, 180])   // 안 마셔 본 ★(175)는 지워지고, 이미 ★가 아니던 180 기록은 남음
        #expect(iced.filter(\.isFavorite).map(\.waterGrams) == [170])
        #expect(hot.count == 2 && hot.filter(\.isFavorite).map(\.waterGrams) == [250])   // 평점 준 HOT은 기록으로 남음
        #expect(try context.fetch(FetchDescriptor<Tombstone>()).count == 1)   // 지운 것은 다른 기기에도 전파
    }

    /// 판매 링크는 http(s)만 연다 (2026-12-03 보안 점검)
    @Test func pageURLOnlyWeb() {
        let b = Bean(name: "x")
        b.url = "fritz.co.kr/shop"; #expect(b.pageURL?.absoluteString == "https://fritz.co.kr/shop")
        b.url = "javascript://alert(1)"; #expect(b.pageURL == nil)
        b.url = "file:///etc/passwd"; #expect(b.pageURL == nil)
        b.url = "https://"; #expect(b.pageURL == nil)
    }

    /// AI 맛 보정 (웹 model.test.ts 'AI 맛 보정'과 같은 규칙): 요청문 · 자리·그라인더 고정 · 이전 ★는 기록으로 · 원두 정보 그대로
    @Test func calibrationKeepsBrewedStarAndSlot() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(#"{"bean": {"name": "보정", "roaster": "R"}, "brews": [{"method": "V60", "iced": true, "doseGrams": 20, "waterGrams": 180, "iceGrams": 120, "waterTempC": 94, "grind": "타임모어 C3S 13클릭 · S5 PRO 6.1", "isFavorite": true}]}"#).apply(to: context, existing: [])
        let old = try #require(bean.brews.first)
        let text = AIRecipe.calibrationText(bean: bean, brew: old, picks: ["쓴맛이 난다"], memo: " 텁텁 ", time: "")
        #expect(text.contains("피드백: 쓴맛이 난다") && text.contains("메모: 텁텁") && !text.contains("실제 추출 시간"))
        #expect(text.contains(#""grind":"타임모어 C3S 13클릭 · S5 PRO 6.1""#) && text.contains(#""iced":true"#))
        #expect(text.contains("쓸 그라인더: 타임모어 C3S, S5 PRO (이전 표기 그대로"))
        // AI가 드리퍼를 바꾸고 iced를 빠뜨리고 매버릭을 끼워 넣어도 이전 자리·얼음·그라인더로
        let dto = try #require(BeanImport.parse(#"{"bean": {"name": "보정", "country": "엉뚱"}, "brews": [{"method": "V60 NEO", "doseGrams": 20, "waterGrams": 180, "iceGrams": 120, "waterTempC": 93, "grind": "타임모어 C3S 14클릭 · S5 PRO 6.5 · 매버릭 90클릭", "isFavorite": true}]}"#).brews?.first)
        let next = AIRecipe.fitCalibration(BeanImport.makeBrew(dto), to: old)
        #expect(next.method == "V60" && next.isIced && next.iceGrams == 120 && next.grind == "타임모어 C3S 14클릭 · S5 PRO 6.5")
        #expect(AIRecipe.changes(from: old, to: next).map(\.label) == ["온도", "분쇄", "분쇄"])
        let legacy = BeanImport.makeBrew(dto); let short = Brew(); short.grind = "코만단테 22클릭"; short.isIced = true
        legacy.grind = "타임모어 C3S 13클릭 · 코만단테 C40 23클릭 · 매버릭 85클릭"
        #expect(AIRecipe.fitCalibration(legacy, to: short).grind == "코만단테 C40 23클릭")   // 짧게 적힌 옛 이름도 같은 그라인더
        AIRecipe.applyCalibration(next, replacing: old, rating: 4, in: context)
        try context.save()
        #expect(bean.brews.count == 2 && bean.country.isEmpty)
        #expect(!old.isFavorite && old.rating == 4)
        #expect(bean.brews.filter(\.isFavorite) == [next] && next.rating == 0)
        #expect(AIRecipe.calibrationNote("**보정 2차**\n• 변경: 온도\n\n**준비**\n• 린싱") == "**보정 2차**\n• 변경: 온도")
    }

    /// AI가 자주 내는 표기(상품명 머리표·'확인되지 않음'·미디움·노트 6개)를 정리하고, 머리표 붙은 채 저장된 원두와도 합쳐지는지 (웹과 같음)
    @Test func importCleansAIHabits() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(#"{"bean": {"name": "[잔량 54kg] 할로 베리티", "country": "확인되지 않음", "roastLevel": "미디움 라이트", "cupNotes": ["꽃향", "레몬", "유자", "라벤더", "복숭아", "청포도"]}}"#).apply(to: context, existing: [])
        #expect(bean.name == "할로 베리티" && bean.country == "" && bean.roastLevel == "미디엄 라이트" && bean.cupNotes.count == 5)
        #expect(try BeanImport.parse(#"{"bean": {"name": "[드립백]"}}"#).bean.name == "[드립백]")   // 머리표뿐이면 그대로
        let tagged = Bean(name: "[신규입고] 케냐 미샤디"); context.insert(tagged)
        #expect(try BeanImport.parse(#"{"bean": {"name": "케냐 미샤디"}}"#).apply(to: context, existing: [tagged]) === tagged)
    }

    /// ChatGPT 프로젝트에 올리는 예시 JSON이 실제 가져오기를 통과하는지 (예시를 바꿀 때마다 깨지지 않게)
    @Test func importExampleFileImports() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs/import-example.json")
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(String(contentsOf: url, encoding: .utf8)).apply(to: context, existing: [])
        #expect(bean.brews.count == 6 && bean.brews.allSatisfy(\.isFavorite))
        #expect(Set(bean.brews.map(\.method)) == ["V60", "V60 NEO", "V60 NEO 스위치"])
        for b in bean.brews {
            #expect(b.waterGrams == b.steps.last?.grams)
            #expect(b.grindParts.count == 5)   // C3S · S5 PRO · C40 · E80 · 매버릭
            #expect(b.steps.dropLast().allSatisfy { $0.flowSplit.flow != nil || $0.note.contains("밸브") })   // 마지막(드리퍼 제거)·밸브 단계 외 모든 푸어에 g/s
        }
    }

    /// 드리퍼 3종이 한 번에 들어와도 레시피 목록은 서빙·변형마다 카드 하나, 드리퍼는 추출 카드에서 고른다
    @Test func recipeCardsGroupDrippers() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = #"{"bean": {"name": "D"}, "brews": [{"method": "V60 NEO 스위치", "iced": true, "isFavorite": true}, {"method": "V60", "iced": true, "isFavorite": true}, {"method": "네오", "iced": true, "isFavorite": true}, {"method": "V60", "iced": true, "variant": "연하게", "isFavorite": true}, {"method": "V60", "iced": false, "isFavorite": true}]}"#
        let bean = try BeanImport.parse(json).apply(to: context, existing: [])
        let cards = bean.recipeCards(iced: true)
        #expect(cards.map(\.method) == ["V60", "V60"] && cards.map(\.variant) == ["", "연하게"])
        #expect(bean.dripperSiblings(of: cards[0]).map(\.method) == ["V60", "V60 NEO", "V60 NEO 스위치"])
        #expect(bean.dripperSiblings(of: cards[1]).count == 1)
        #expect(bean.recipeCards(iced: false).count == 1)
    }

    @Test func canonicalMethodAliases() {
        #expect(canonicalMethod("칼리타") == "칼리타 101" && canonicalMethod("Kalita 101") == "칼리타 101" && canonicalMethod("칼리타 101") == "칼리타 101")
        #expect(canonicalMethod("하리오 V60") == "V60" && canonicalMethod("v60") == "V60" && canonicalMethod("Kalita Wave") == "칼리타 웨이브")
        #expect(canonicalMethod("클레버") == "클레버")   // 모르는 값은 그대로
    }

    @Test func importCanonicalizesMethod() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(#"{"bean": {"name": "K"}, "brews": [{"method": "칼리타", "doseGrams": 15, "waterGrams": 225}]}"#).apply(to: context, existing: [])
        #expect(bean.brews.first?.method == "칼리타 101")
    }

    @Test func countryPartsSplitsSeparators() {
        let b = Bean(name: "x"); b.country = "에티오피아, 케냐, 코스타리카"
        #expect(b.countryParts == ["에티오피아", "케냐", "코스타리카"])
        b.country = "콜롬비아 · 브라질"; #expect(b.countryParts == ["콜롬비아", "브라질"])
        b.country = "에티오피아"; #expect(b.countryParts == ["에티오피아"])
    }

    @Test func legacyMultiCountryBecomesBlend() throws {
        let container = try makeContainer(); let context = container.mainContext
        let blend = Bean(name: "만추"); blend.country = "에티오피아, 케냐, 코스타리카"; context.insert(blend)
        let single = Bean(name: "예가체프"); single.country = "에티오피아"; context.insert(single)
        context.migrateLegacyIced()
        #expect(blend.isBlend && !single.isBlend)
    }

    @Test func importBlendFlag() throws {
        let container = try makeContainer(); let context = container.mainContext
        let blend = try BeanImport.parse(#"{"bean": {"name": "BLACK", "country": "콜롬비아 · 브라질", "blend": true}}"#).apply(to: context, existing: [])
        #expect(blend.isBlend && blend.country == "콜롬비아 · 브라질")
        let single = try BeanImport.parse(#"{"bean": {"name": "예가체프"}}"#).apply(to: context, existing: [])
        #expect(!single.isBlend)
    }

    @Test func templateCopiesRecipeButNotEvaluation() {
        let src = Brew()
        src.method = "칼리타"; src.doseGrams = 20; src.waterGrams = 300; src.waterTempC = 90
        src.grind = "22"; src.time = "3:00"; src.rating = 5; src.notes = "x"; src.isFavorite = true
        src.isIced = true; src.iceGrams = 100
        src.steps = [PourStep(atSeconds: 0, grams: 60, note: "블룸")]
        let copy = Brew(template: src)
        #expect(copy.method == "칼리타" && copy.doseGrams == 20 && copy.waterGrams == 300)
        #expect(copy.waterTempC == 90 && copy.grind == "22" && copy.time == "3:00" && copy.steps == src.steps)
        #expect(copy.isIced && copy.iceGrams == 100)
        #expect(copy.rating == 3 && copy.notes == "" && copy.isFavorite == false)
    }

    /// 컵 스케일: 비율 유지, 마지막 단계 g = 물, 시각·온도는 그대로, 원본은 안 건드린다
    @Test func scaledKeepsRatioAndStepInvariant() {
        let brew = Brew()
        brew.isIced = true; brew.doseGrams = 20; brew.waterGrams = 180; brew.iceGrams = 120; brew.waterTempC = 94; brew.time = "2:15"
        brew.steps = [.init(atSeconds: 0, grams: 50, note: "블룸"), .init(atSeconds: 40, grams: 115, note: ""), .init(atSeconds: 80, grams: 180, note: "")]

        let big = brew.scaled(toTotal: 591 * 0.6)          // 591 텀블러, 얼음 가득 → 음료 355g
        #expect(big !== brew)
        #expect(big.doseGrams == 23.5)                       // 23.67 → 0.5g 단위
        #expect(big.steps.map(\.grams) == [59, 136, 213])
        #expect(big.waterGrams == 213)                       // 마지막 단계와 같아야 한다
        #expect(big.iceGrams == 142)
        #expect(big.finalRatioText == "1:15.1")              // 반올림 오차만
        #expect(big.steps.map(\.atSeconds) == [0, 40, 80])
        #expect(big.time == "2:15" && big.waterTempC == 94)
        #expect(brew.doseGrams == 20 && brew.waterGrams == 180)   // 원본 불변

        let hot = Brew(); hot.doseGrams = 15; hot.waterGrams = 240
        hot.steps = [.init(atSeconds: 0, grams: 45, note: ""), .init(atSeconds: 45, grams: 240, note: "")]
        let hotBig = hot.scaled(toTotal: 355)
        #expect(hotBig.doseGrams == 22)
        #expect(hotBig.waterGrams == 355 && hotBig.steps.last?.grams == 355)
        #expect(hotBig.iceGrams == nil)

        let empty = Brew()
        #expect(empty.scaled(toTotal: 355) === empty)        // 스케일 불가면 자기 자신

        // ICED인데 얼음 g가 없으면 총량을 모른다 → 농축액을 컵 크기로 늘리지 않고 그대로 둔다 (37.5g 버그)
        let noIce = Brew(); noIce.isIced = true; noIce.doseGrams = 20; noIce.waterGrams = 190
        #expect(noIce.totalGrams == nil)
        #expect(noIce.scaled(toTotal: 355) === noIce)
    }

    /// 농도 프리셋: 원두만 ×0.75, 물·얼음·시각 유지, 블룸은 원두 비율대로, 중간 푸어는 간격 유지, 변형 이름 부여
    @Test func withDoseLightKeepsWaterAndRespacesPours() {
        let brew = Brew()
        brew.isIced = true; brew.doseGrams = 20; brew.waterGrams = 180; brew.iceGrams = 120; brew.waterTempC = 93; brew.grind = "E80 35"
        brew.steps = [.init(atSeconds: 0, grams: 50, note: "블룸"), .init(atSeconds: 40, grams: 115, note: ""), .init(atSeconds: 80, grams: 180, note: "")]
        let light = brew.withDose(factor: 0.75, variant: "연하게")
        #expect(light !== brew && light.doseGrams == 15 && light.waterGrams == 180 && light.iceGrams == 120)
        #expect(light.steps.map(\.grams) == [38, 109, 180] && light.steps.map(\.atSeconds) == [0, 40, 80])
        #expect(light.ratioText == "1:12" && light.finalRatioText == "1:20" && light.variant == "연하게")
        #expect(light.waterTempC == 93 && light.grind == "E80 35")
        #expect(brew.doseGrams == 20 && brew.steps[0].grams == 50)   // 원본 불변
        #expect(brew.withDose(factor: 1, variant: "x") === brew)      // 배율 1은 자기 자신
        let strong = brew.withDose(factor: 1.2, variant: "진하게")
        #expect(strong.doseGrams == 24 && strong.steps.map(\.grams) == [60, 120, 180])   // 블룸 60, 중간은 60 + 65×(120/130)
    }

    /// 용량·원두 직접 입력. 웹 model.test.ts 'applyPortion'과 같은 값 — 한쪽만 고치면 앱과 웹이 다른 양을 보여 준다
    @Test func portionAppliesTypedAmounts() throws {
        let brew = Brew()
        brew.isIced = true; brew.doseGrams = 20; brew.waterGrams = 180; brew.iceGrams = 120
        brew.steps = [.init(atSeconds: 0, grams: 50, note: "3~4 g/s · 블룸"), .init(atSeconds: 40, grams: 115, note: ""), .init(atSeconds: 80, grams: 180, note: "서버 얼음 120g 위에")]
        func nums(_ p: Portion) -> [Double?] { let b = p.applied(to: brew); return [b.doseGrams, b.waterGrams, b.iceGrams] + b.steps.map(\.grams) }

        #expect(Portion().applied(to: brew) === brew && Portion(ml: "0", dose: "-3").applied(to: brew) === brew && Portion(ml: "99999999999999999999").applied(to: brew) === brew)
        #expect(nums(Portion(ml: "450")) == [30, 270, 180, 75, 173, 270])          // 용량만: 비율 그대로 ×1.5
        #expect(nums(Portion(dose: "15")) == [15, 135, 90, 38, 86, 135])            // 원두만: 전부 ×0.75
        #expect(nums(Portion(dose: "17,3")) == [17.3, 156, 104, 43, 99, 156])       // 적은 원두는 0.5g으로 반올림하지 않는다
        #expect(nums(Portion(ml: "300", dose: "15")) == [15, 180, 120, 38, 109, 180])   // 둘 다: 물·얼음은 용량, 블룸은 원두 비율
        #expect(nums(Portion(ml: "300", dose: "15", strength: .strong)) == [15, 180, 120, 38, 109, 180])   // 둘 다면 농도는 쉰다
        #expect(nums(Portion(dose: "15", strength: .light)) == [15, 180, 120, 38, 109, 180])   // 원두 고정 + 연하게 = 물을 더
        #expect(nums(Portion(ml: "591", ice: .full)) == [23.5, 213, 142, 59, 136, 213])        // 컵 프리셋(얼음 가득) — scaled와 같은 값
        #expect(Portion(ml: "450").applied(to: brew).steps.map(\.note) == ["3~4 g/s · 블룸", "", "서버 얼음 180g 위에"])   // 유속은 그대로, 얼음 g만
        #expect(Portion(ml: "450").applied(to: brew).variant == "" && Portion(dose: "15", strength: .light).applied(to: brew).variant == "연하게")
        #expect(brew.doseGrams == 20 && brew.steps[0].grams == 50)                  // 원본 불변

        #expect(Portion(ml: "450").ratioNote(brew: brew, plan: Portion(ml: "450").applied(to: brew)) == nil)
        let thin = Portion(ml: "300", dose: "12")
        #expect(try #require(thin.ratioNote(brew: brew, plan: thin.applied(to: brew))).contains("1:25 — 레시피(1:15)보다 연해요. 차이가 커서"))

        // HOT 바이패스: 온수는 단계 설명에만 있다 → 완성 양에 넣고, 설명의 g도 같이 늘린다
        let hot = Brew(); hot.doseGrams = 15; hot.waterGrams = 180
        hot.steps = [.init(atSeconds: 0, grams: 40, note: ""), .init(atSeconds: 100, grams: 180, note: ""), .init(atSeconds: 155, grams: 180, note: "드리퍼 제거 후 온수 45g 바이패스, 스월링")]
        #expect(hot.totalGrams == 225)
        let big = Portion(ml: "300").applied(to: hot)
        #expect(big.waterGrams == 240 && big.doseGrams == 20 && big.totalGrams == 300 && big.steps[2].note == "드리퍼 제거 후 온수 60g 바이패스, 스월링")

        // 얼음 g를 모르는 ICED: 용량은 계산 못 하지만 원두만 바꾸는 건 된다
        let noIce = Brew(); noIce.isIced = true; noIce.doseGrams = 20; noIce.waterGrams = 190
        #expect(Portion(ml: "355").applied(to: noIce) === noIce && Portion(dose: "10").applied(to: noIce).waterGrams == 95)
    }

    /// 메모·단계에 글자로만 있는 얼음 g를 필드로 옮긴다. 이미 있으면 안 건드리고, HOT은 대상이 아니다
    @Test func fillIceGramsFromNotes() throws {
        #expect(Brew.iceGrams(in: ["센터 푸어 · 컵 얼음 110g 준비"]) == 110)
        #expect(Brew.iceGrams(in: ["블룸", "얼음 120 g 위에 부어 칠링"]) == 120)
        #expect(Brew.iceGrams(in: ["얼음 없이", "물 180g"]) == nil)

        let container = try makeContainer(); let context = container.mainContext
        let bean = Bean(name: "페루"); context.insert(bean)
        let legacy = Brew(); legacy.isIced = true; legacy.waterGrams = 190
        legacy.steps = [.init(atSeconds: 105, grams: 190, note: "센터 푸어 · 컵 얼음 110g 준비")]; legacy.bean = bean
        let already = Brew(); already.isIced = true; already.waterGrams = 180; already.iceGrams = 120; already.notes = "얼음 999g"; already.bean = bean
        let hot = Brew(); hot.waterGrams = 240; hot.notes = "얼음 50g"; hot.bean = bean
        context.fillIceGramsFromNotes()
        #expect(legacy.iceGrams == 110)
        #expect(already.iceGrams == 120)
        #expect(hot.iceGrams == nil)
    }

    @Test func finalRatioText() {
        let brew = Brew()
        brew.doseGrams = 20; brew.waterGrams = 180
        #expect(brew.finalRatioText == "1:9" && brew.servingLabel == "HOT")   // HOT은 ratioText와 같다
        brew.isIced = true
        #expect(brew.finalRatioText == nil && brew.servingLabel == "ICED")     // 얼음 없는 ICED
        brew.iceGrams = 120
        #expect(brew.ratioText == "1:9" && brew.finalRatioText == "1:15")
    }

    @Test func pourStepTimeParsing() {
        #expect(PourStep.seconds(from: "45") == 45)
        #expect(PourStep.seconds(from: "1:15") == 75)
        #expect(PourStep.seconds(from: "01:15") == 75)
        #expect(PourStep.seconds(from: " 2:45 ") == 165)
        #expect(PourStep.seconds(from: "1:") == nil && PourStep.seconds(from: "1:75") == nil && PourStep.seconds(from: "") == nil)
        #expect(PourStep.timeString(45) == "0:45" && PourStep.timeString(165) == "2:45")
    }

    @Test func stepsSummary() {
        let brew = Brew()
        #expect(brew.stepsSummary == nil)
        brew.steps = [PourStep(atSeconds: 0, grams: 45, note: "블룸"), PourStep(atSeconds: 165, grams: 240, note: "")]
        #expect(brew.stepsSummary == "2단계 · 0:00 45g → 2:45 240g")
        brew.steps = [PourStep(atSeconds: 0, grams: 45.5, note: "")]
        #expect(brew.stepsSummary == "1단계 · 0:00 45.5g")   // 한 단계면 화살표 없음
    }

    @Test func memoAttributedKeepsLayoutAndBold() {
        let memo = "**🧭 설계 의도**\n• 목표\n  • 하위 항목".memoAttributed
        #expect(String(memo.characters) == "🧭 설계 의도\n• 목표\n  • 하위 항목")   // 줄바꿈·들여쓰기·불릿 유지, ** 제거
        #expect(memo.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        #expect(String("물 *많이*".memoAttributed.characters) == "물 많이")
        #expect(String("a\n\nb".memoAttributed.characters) == "a\n\nb")   // 섹션 사이 빈 줄 유지
        let legacy = "🧭 설계 의도: 1:16, C3S 15클릭 · E80 36 Step, 93°C\n[준비] 필터 린싱 — 떫으면 한 눈금 굵게"
        #expect(String(legacy.memoAttributed.characters) == legacy)   // 옛 메모는 그대로
        let flow = "• 0:00 누적 40g — 4~5 g/s 블룸\n• 0:30 누적 90g — 4~5 g/s 나선형".memoAttributed
        #expect(flow.runs.allSatisfy { $0.inlinePresentationIntent?.contains(.strikethrough) != true })   // 범위 ~는 취소선 아님
        #expect(String(flow.characters).contains("4~5 g/s"))
    }

    @Test func pageURLAddsScheme() {
        let bean = Bean()
        #expect(bean.pageURL == nil)
        bean.url = " fritz.co.kr/kenya "
        #expect(bean.pageURL?.absoluteString == "https://fritz.co.kr/kenya")
        bean.url = "http://example.com"
        #expect(bean.pageURL?.absoluteString == "http://example.com")
    }

    @Test func splitCupNotesTrimsAndDedupes() {
        #expect(splitCupNotes(" 레몬, 꿀 ,, 레몬 ", excluding: ["꿀"]) == ["레몬"])
        #expect(splitCupNotes("") == [])
    }

    @Test func compressedPhotoShrinksToMax1200KeepingAspect() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600), format: format)
            .jpegData(withCompressionQuality: 0.9) { ctx in
                UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
            }
        let small = try #require(Bean.compressedPhoto(big))
        let image = try #require(UIImage(data: small))
        #expect(image.size.width <= 1200 && image.size.height <= 1200)
        #expect(abs(image.size.width / image.size.height - 1.5) < 0.01)
        #expect(Bean.compressedPhoto(Data("not an image".utf8)) == nil)
    }
}

@MainActor
struct ImportTests {
    /// ChatGPT가 코드블록 안에 출력한 형태 그대로
    let json = """
    ```json
    {
      "bean": { "name": "Kenya AA", "roaster": "Fritz", "url": "fritz.co.kr/kenya", "roastLevel": "약배전", "cupNotes": ["자몽", "흑설탕"] },
      "brews": [ { "method": "V60", "doseGrams": 15, "waterGrams": 240, "waterTempC": 93.4,
                   "grind": "홀츠클로츠 E80 33 Step (약 743 μm)", "time": "2:30", "notes": "블룸 45g", "isFavorite": true } ]
    }
    ```
    """

    @Test func parseIgnoresSurroundingText() throws {
        let imported = try BeanImport.parse("설명 텍스트\n" + json + "\n끝")
        #expect(imported.bean.name == "Kenya AA")
        #expect(imported.brews?.count == 1)
    }

    @Test func parseRejectsGarbageAndEmptyName() {
        #expect(throws: DecodingError.self) { _ = try BeanImport.parse("no json here") }
        #expect(throws: DecodingError.self) { _ = try BeanImport.parse("{\"bean\":{\"name\":\"\"}}") }
    }

    @Test func applyCreatesBeanAndBrew() throws {
        let container = try makeContainer(); let context = container.mainContext
        let bean = try BeanImport.parse(json).apply(to: context, existing: [])
        #expect(bean.roaster == "Fritz" && bean.roastLevel == "라이트" && bean.cupNotes == ["자몽", "흑설탕"])   // 약배전 → 라이트
        #expect(bean.pageURL?.absoluteString == "https://fritz.co.kr/kenya")
        let brew = try #require(bean.brews.first)
        #expect(brew.waterTempC == 93 && brew.ratioText == "1:16" && brew.rating == 0 && brew.isFavorite)
        #expect(try context.fetchCount(FetchDescriptor<Bean>()) == 1)
    }

    /// steps의 at은 "m:ss"·숫자 모두 허용, grams 없는 항목은 제외, waterGrams가 없으면 마지막 단계에서 채운다
    @Test func applyMapsStepsAndFillsWaterFromLastStep() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = """
        {"bean": {"name": "B"}, "brews": [{"method": "V60", "doseGrams": 15, "steps": [
          {"at": "0:00", "grams": 45, "note": "블룸"}, {"at": 45, "grams": 120}, {"at": "1:15", "note": "no grams"}, {"at": "2:45", "grams": 240, "note": "드리퍼 제거"} ]}]}
        """
        let brew = try #require(BeanImport.parse(json).apply(to: context, existing: []).brews.first)
        #expect(brew.steps == [PourStep(atSeconds: 0, grams: 45, note: "블룸"), PourStep(atSeconds: 45, grams: 120, note: ""),
                               PourStep(atSeconds: 165, grams: 240, note: "드리퍼 제거")])
        #expect(brew.waterGrams == 240 && brew.ratioText == "1:16")
    }

    @Test func applyAppendsToExistingBeanAndSwapsFavorite() throws {
        let container = try makeContainer(); let context = container.mainContext
        let existing = Bean(name: "Kenya AA"); existing.roaster = "원래 로스터리"; context.insert(existing)
        let old = Brew(); old.isFavorite = true; context.insert(old); old.bean = existing

        let target = try BeanImport.parse(json).apply(to: context, existing: [existing])
        #expect(target === existing)
        #expect(existing.roaster == "원래 로스터리")   // 기존 원두 정보는 덮어쓰지 않음
        #expect(existing.brews.count == 2)
        #expect(old.isFavorite == false)
        #expect(existing.brews.filter(\.isFavorite).count == 1)
        #expect(try context.fetchCount(FetchDescriptor<Bean>()) == 1)
    }

    /// 구 스키마 "V60 ICED"는 ICED + method "V60"으로, 새 스키마는 iced/iceGrams로. HOT의 iceGrams는 버린다
    @Test func importIcedLegacyMethodAndNewFlag() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = """
        {"bean": {"name": "I"}, "brews": [
          {"method": "V60 ICED", "doseGrams": 20, "waterGrams": 180, "isFavorite": true},
          {"method": "V60", "iced": true, "iceGrams": 120, "doseGrams": 20, "waterGrams": 180, "isFavorite": true},
          {"method": "V60", "iced": false, "iceGrams": 120, "doseGrams": 15, "waterGrams": 240, "isFavorite": true} ]}
        """
        let bean = try BeanImport.parse(json).apply(to: context, existing: [])
        let legacy = try #require(bean.brews.first { $0.isIced && $0.iceGrams == nil })
        #expect(legacy.method == "V60" && legacy.finalRatioText == nil)
        let iced = try #require(bean.brews.first { $0.iceGrams == 120 })
        #expect(iced.isIced && iced.method == "V60" && iced.ratioText == "1:9" && iced.finalRatioText == "1:15")
        let hot = try #require(bean.brews.first { !$0.isIced })
        #expect(hot.iceGrams == nil && hot.finalRatioText == "1:16")
        // ★는 서빙별로 하나: ICED 둘 중 나중 것, HOT 하나
        #expect(!legacy.isFavorite && iced.isFavorite && hot.isFavorite)
        #expect(bean.favoriteBrew(iced: true) === iced && bean.favoriteBrew === hot)
    }

    /// 구 스키마 "V60 ICED"와 새 스키마 iced:false가 함께 오면 method 표기가 이긴다 (ICED, iceGrams 유지)
    @Test func importLegacyIcedMethodBeatsIcedFalse() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = #"{"bean": {"name": "L"}, "brews": [{"method": "V60 ICED", "iced": false, "iceGrams": 120, "doseGrams": 20, "waterGrams": 180}]}"#
        let brew = try #require(BeanImport.parse(json).apply(to: context, existing: []).brews.first)
        #expect(brew.isIced && brew.method == "V60" && brew.iceGrams == 120 && brew.finalRatioText == "1:15")
    }

    /// 로스터 표기(영문·약배전·플로럴)는 목록 표준 이름으로, 같은 이름으로 합쳐지는 컵노트는 하나만 남긴다
    @Test func applyNormalizesRoasterWording() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = """
        {"bean": {"name": "N", "country": "Ethiopia", "variety": "Heirloom", "process": "Washed", "roastLevel": "약배전",
                  "cupNotes": ["플로럴", "레몬캔디", "유자", "라벤더", "복숭아", "Floral"]}}
        """
        let bean = try BeanImport.parse(json).apply(to: context, existing: [])
        #expect(bean.country == "에티오피아" && bean.variety == "헤어룸" && bean.process == "워시드" && bean.roastLevel == "라이트")
        #expect(bean.cupNotes == ["꽃향", "레몬", "유자", "라벤더", "복숭아"])
    }

    /// AI로 만든 원두 사진: 링크만 줬을 때 판매 페이지의 대표 이미지(og:image) 주소를 찾는다
    @Test func pageImageFromMetaTags() {
        let base = URL(string: "https://shop.example.com/product/12")!
        #expect(AIRecipe.pageImageURL(html: #"<head><meta content="https://cdn.example.com/a.jpg?x=1&amp;y=2" property="og:image" /></head>"#, base: base)?.absoluteString
                == "https://cdn.example.com/a.jpg?x=1&y=2")   // 속성 순서가 반대, &amp;
        #expect(AIRecipe.pageImageURL(html: "<META PROPERTY='og:image' CONTENT='/web/upload/bean.png'>", base: base)?.absoluteString
                == "https://shop.example.com/web/upload/bean.png")   // 대문자·홑따옴표·상대 주소
        #expect(AIRecipe.pageImageURL(html: #"<meta name="twitter:image" content="https://t.example.com/b.jpg">"#, base: base)?.absoluteString == "https://t.example.com/b.jpg")
        #expect(AIRecipe.pageImageURL(html: #"<meta property="og:title" content="원두"><meta property="og:image" content="javascript:alert(1)">"#, base: base) == nil)
    }

    /// AI로 만든 원두 저장: 올린 사진 첫 장이 원두 사진이 된다. 이미 사진이 있는 원두는 그대로
    @Test func aiSaveUsesFirstPhoto() throws {
        let container = try makeContainer(); let context = container.mainContext
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        let job = AIJob()
        job.photos = [png]
        job.phase = .draft(try BeanImport.parse(#"{"bean": {"name": "사진 원두"}}"#), model: "t", pageRead: nil)
        let bean = try #require(job.save(into: context, existing: []))
        #expect(bean.photo != nil && bean.photoUpdatedAt != nil && job.photos.isEmpty)

        let mine = Data([1, 2, 3]); bean.photo = mine
        job.photos = [png]
        job.phase = .draft(try BeanImport.parse(#"{"bean": {"name": "사진 원두"}}"#), model: "t", pageRead: nil)
        _ = job.save(into: context, existing: [bean])
        #expect(bean.photo == mine)
    }

    /// 목록에 없는 값은 원문 그대로 남긴다 (회색 칩으로 표시)
    @Test func applyKeepsUnknownValues() throws {
        let container = try makeContainer(); let context = container.mainContext
        let json = #"{"bean": {"name": "U", "variety": "루비", "cupNotes": ["빈카이브맛"]}}"#
        let bean = try BeanImport.parse(json).apply(to: context, existing: [])
        #expect(bean.variety == "루비" && bean.cupNotes == ["빈카이브맛"])
    }
}

/// 인메모리 컨테이너. 반환값을 테스트가 끝날 때까지 변수로 잡아 두어야 한다 — 컨테이너가 해제되면 mainContext 사용 시 SIGTRAP.
@MainActor
private func makeContainer() throws -> ModelContainer {
    try ModelContainer(for: Bean.self, Tombstone.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}
