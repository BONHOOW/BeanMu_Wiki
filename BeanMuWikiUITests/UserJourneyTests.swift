import XCTest

final class UserJourneyTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-inMemory"]   // 매번 빈 상태
    }

    /// 라벨 또는 값에 text가 포함된 첫 요소 (SwiftUI가 행·버튼·LabeledContent의 텍스트를 하나로 합치므로 CONTAINS로 찾는다)
    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    /// 합성 탭으로 클립보드를 읽으면 iOS가 붙여넣기 허용 알림을 띄울 수 있다 → 허용.
    /// 알림이 떠 있는 동안 UIPasteboard.general.string이 앱 메인 스레드를 막으므로 앱보다 SpringBoard를 먼저 조회한다 (앱 스냅샷은 타임아웃).
    private func allowPasteIfAsked() {
        let predicate = NSPredicate(format: "(label CONTAINS '허용' AND NOT label CONTAINS '안 함') OR label CONTAINS[c] 'Allow Paste'")
        for host in [XCUIApplication(bundleIdentifier: "com.apple.springboard"), app!] {
            let allow = host.buttons.matching(predicate).firstMatch
            if allow.waitForExistence(timeout: 2) { allow.tap(); return }
        }
    }

    /// 값이 이미 들어 있는 숫자 필드를 새 값으로 교체 (typeText는 커서 뒤에 덧붙이므로).
    /// 포맷 필드는 값이 바뀔 때마다 다시 렌더되어 백스페이스가 씹힌다 → 숫자(한 단어)를 더블탭으로 통째로 선택한 뒤 덮어쓴다.
    /// 좁은 우측 정렬 필드는 가운데가 빈 공간이므로 오른쪽 끝의 텍스트 위를 더블탭.
    private func replaceText(in field: XCUIElement, with text: String) {
        field.tap()   // 화면 밖이면 스크롤해서 포커스 (좌표 탭은 스크롤하지 않아 키보드를 누를 수 있다)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).doubleTap()
        for key in text { field.typeText(String(key)) }   // 한 키씩 (typeText는 호출마다 앱이 idle할 때까지 기다린다)
    }

    /// List가 아직 만들지 않은 화면 밖 행은 존재하지 않는다 → 보일 때까지 아래로, 그래도 없으면 위로 스크롤
    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<3 where !element.exists { app.swipeUp() }
        for _ in 0..<6 where !element.exists { app.swipeDown() }
        XCTAssertTrue(element.waitForExistence(timeout: 3))
    }

    /// 단일 선택 피커: "\(id)PickerButton" 행을 열고 "\(id)Search"에 검색한 뒤 row를 탭 → 시트가 닫히고 행 값이 바뀐다
    private func pick(_ id: String, search text: String? = nil, row: XCUIElement) {
        let button = app.buttons["\(id)PickerButton"]
        scrollTo(button); button.tap()
        let search = app.textFields["\(id)Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        if let text { search.tap(); search.typeText(text) }
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 3))
    }

    /// 확인 대화상자 닫기(취소). iOS 26은 취소 버튼 없이 바깥을 눌러 닫는 모양이라 버튼이 없으면 `outside`(눌러도 아무 일 없는 자리)를 누른다
    private func cancel(_ dialog: XCUIElement, outside: CGVector) {
        let button = dialog.buttons.matching(NSPredicate(format: "label == '취소' OR label == 'Cancel'")).firstMatch
        if button.exists { button.tap() } else { app.coordinate(withNormalizedOffset: outside).tap() }
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
    }

    /// 왼쪽 가장자리에서 오른쪽으로 끌기(뒤로 제스처)
    private func edgeSwipeBack() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
    }

    /// 결과 묶음에 화면을 남긴다(눈으로 확인용)
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    private func value(of id: String) -> String { (app.buttons[id].value as? String) ?? "" }

    /// 루트 TabView의 탭 ("원두" / "레시피")
    private func tab(_ name: String) -> XCUIElement {
        app.tabBars.buttons[name].exists ? app.tabBars.buttons[name] : app.buttons[name]
    }

    /// 세그먼트 피커의 "HOT"/"ICED" 세그먼트 (버튼으로 노출된다). 화면에 세그먼트 피커는 하나뿐이다
    private func segment(_ label: String) -> XCUIElement {
        let inControl = app.segmentedControls.buttons[label]
        return inControl.exists ? inControl : app.buttons[label]
    }

    /// 레시피 카드 / 기록 행처럼 라벨에 서빙(HOT/ICED)과 다른 텍스트가 함께 합쳐진 요소들
    private func elements(containing texts: String...) -> XCUIElementQuery {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: texts.map { NSPredicate(format: "label CONTAINS %@", $0) })
        return app.descendants(matching: .any).matching(predicate)
    }

    /// 빈 상태 → 원두 추가(플레이버 시트) → 목록 → 상세 → 기록 추가(푸어 단계·물 총량 동기화·비율) → 상세에 기록 표시
    func testUserJourney() {
        app.launch()
        XCTAssertTrue(element(containing: "원두를 추가해보세요").waitForExistence(timeout: 5))

        app.buttons["추가"].tap()
        let name = app.textFields["nameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Kenya AA")
        app.textFields["roasterField"].tap(); app.textFields["roasterField"].typeText("Fritz")

        let pickFlavor = app.buttons["flavorPickerButton"]
        scrollTo(pickFlavor)
        pickFlavor.tap()
        let search = app.textFields["flavorSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap(); search.typeText("레몬")
        let lemon = app.buttons["레몬"]
        XCTAssertTrue(lemon.waitForExistence(timeout: 3))
        lemon.tap()
        app.buttons["완료"].tap()

        pick("country", search: "케냐", row: app.buttons["케냐"])
        XCTAssertTrue(value(of: "countryPickerButton").contains("케냐"))
        pick("roast", row: app.buttons["라이트"])
        XCTAssertTrue(value(of: "roastPickerButton").contains("라이트"))
        app.buttons["저장"].tap()

        let row = element(containing: "Kenya AA")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "레몬").exists)
        XCTAssertTrue(element(containing: "🇰🇪").exists)   // 목록 행에 국기
        row.tap()

        let addBrew = app.buttons["기록 추가"]
        XCTAssertTrue(addBrew.waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "케냐").exists)   // 상세 원산지 행
        addBrew.tap()
        app.buttons["recipeToggle"].tap()   // 기록 폼은 레시피 숫자를 '내린 레시피'로 접어 둔다
        let dose = app.textFields["doseField"]
        XCTAssertTrue(dose.waitForExistence(timeout: 3))
        dose.tap(); dose.typeText("15")
        let addStep = app.buttons["addStepButton"]
        addStep.tap(); addStep.tap()
        let grams1 = app.textFields["stepGrams1"]
        XCTAssertTrue(grams1.waitForExistence(timeout: 3))
        replaceText(in: grams1, with: "240")
        app.textFields["stepNote1"].tap()   // 숫자 필드는 포커스가 떠날 때 값이 반영된다
        let water = app.textFields["waterField"]
        XCTAssertTrue(water.waitForExistence(timeout: 3))
        XCTAssertEqual(water.value as? String, "240")   // 물 총량은 마지막 단계를 따라간다
        XCTAssertTrue(element(containing: "1:16").waitForExistence(timeout: 3))   // 비율 계산 표시
        app.buttons["저장"].tap()

        XCTAssertTrue(element(containing: "V60").waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "1:16").exists)
        XCTAssertTrue(element(containing: "2단계").exists)
    }

    /// 원두 목록 스와이프 삭제도 확인을 거친다(원두·기록 전부가 다른 기기·웹에서까지 지워짐): 취소하면 남고, 확인하면 지워진다
    func testSwipeDeleteBeanAsksFirst() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS 'BLACK 블렌드'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label == '삭제' OR label == 'Delete'")).firstMatch.tap()
        let dialog = app.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        XCTAssertTrue(row.exists)   // 묻는 동안 아직 지워지지 않았다 (대화상자 제목에도 이름이 있어 행으로 본다)
        cancel(dialog, outside: CGVector(dx: 0.8, dy: 0.18))   // 큰 제목 '원두' 오른쪽 빈자리
        XCTAssertTrue(row.exists)
        row.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label == '삭제' OR label == 'Delete'")).firstMatch.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        dialog.buttons["삭제"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
    }

    /// 목록에 없는 품종을 검색 → "직접 추가" 행으로 입력값 그대로 선택
    func testCustomVarietyEntry() {
        app.launch()
        app.buttons["추가"].tap()
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 3))
        pick("variety", search: "루비", row: app.buttons.matching(NSPredicate(format: "label CONTAINS '직접 추가'")).firstMatch)
        XCTAssertTrue(value(of: "varietyPickerButton").contains("루비"))
    }

    /// ChatGPT JSON을 클립보드에 넣고 가져오기 버튼으로 가져오기 → 새 원두 상세로 이동 (steps 포함)
    func testImportFromClipboard() {
        UIPasteboard.general.string = """
        ```json
        {"bean":{"name":"Ethiopia Yirgacheffe","roaster":"Fritz","country":"Ethiopia","cupNotes":["자스민","레몬"]},
         "brews":[{"method":"V60","doseGrams":15,"waterGrams":250,"waterTempC":94,"grind":"E80 32 Step","time":"2:40","notes":"블룸 45g 45초","isFavorite":true,
                   "steps":[{"at":"0:00","grams":45,"note":"블룸"},{"at":"0:45","grams":250}]},
                  {"method":"V60","iced":true,"iceGrams":120,"doseGrams":20,"waterGrams":180,"waterTempC":94,"grind":"E80 32 Step","time":"2:15","isFavorite":true,
                   "steps":[{"at":"0:00","grams":50},{"at":"1:20","grams":180}]}]}
        ```
        """
        app.launch()   // 클립보드를 채운 뒤 실행해야 한다
        let paste = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '가져오기' OR label CONTAINS[c] 'paste' OR label CONTAINS '붙여넣기' OR label CONTAINS '붙이기'")).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        allowPasteIfAsked()
        // 시뮬레이터에서 허용 알림이 15초쯤 뒤 저절로 닫히며 빈 문자열이 오면 앱이 "가져오기 실패"를 띄운다 → 닫고 한 번 더
        let dismissError = app.alerts.buttons.firstMatch
        if dismissError.waitForExistence(timeout: 2) { dismissError.tap(); paste.tap(); allowPasteIfAsked() }

        XCTAssertTrue(element(containing: "Ethiopia Yirgacheffe").waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "Ethiopia").exists)
        XCTAssertTrue(element(containing: "V60").exists)
        XCTAssertTrue(element(containing: "1:16.7").exists)
        XCTAssertTrue(element(containing: "2단계").exists)
        XCTAssertTrue(element(containing: "ICED").exists)   // 두 번째 brew(iced:true) → ★ ICED 기준 레시피 행
    }

    /// 시드 데이터의 HOT 기준 레시피(4단계)를 템플릿으로 새 기록 → 첫 단계 스와이프 삭제 → 다음 단계가 0번으로 올라온다
    func testDeletePourStep() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let hot = app.buttons["servingHOT"]   // 기록 추가는 지금 보이는 서빙 탭의 ★로 채운다 — 문서는 ICED(3단계)로 열린다
        XCTAssertTrue(hot.waitForExistence(timeout: 3))
        hot.tap()
        let addBrew = app.buttons["기록 추가"]
        scrollTo(addBrew)   // 원산지 행이 많은 원두는 "추출 카드 열기" 아래의 이 행이 화면 밖일 수 있다
        addBrew.tap()
        app.buttons["recipeToggle"].tap()
        scrollTo(app.textFields["stepTime3"])   // 단계는 맛 메모·내린 레시피·추출 조건 아래

        let time0 = app.textFields["stepTime0"]
        XCTAssertTrue(time0.waitForExistence(timeout: 3))
        XCTAssertEqual(time0.value as? String, "0:00")

        app.cells.containing(.textField, identifier: "stepTime0").firstMatch.swipeLeft()
        let delete = app.buttons.matching(NSPredicate(format: "label == '삭제' OR label == 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()

        XCTAssertTrue(app.textFields["stepTime3"].waitForNonExistence(timeout: 3))
        XCTAssertEqual(time0.value as? String, "0:45")
    }

    /// 레시피 탭 → 추출 카드 → 타이머 시작(경과 표시가 움직임)/일시정지(멈춤)/계속 → 추출 끝 → 실측 시간이 채워진 새 기록 저장
    /// → 원두 상세에 평점 없는('평점 없음') 기록이 추가된다
    func testRecipeTabAndTimer() {
        app.launchArguments.append("-seed")
        app.launch()
        tab("레시피").tap()
        let card = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        let elapsed = app.staticTexts["elapsedTime"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(identifier: "elapsedTime").matching(NSPredicate(format: "label != '0:00'"))
            .firstMatch.waitForExistence(timeout: 3))   // 경과 시간이 움직인다

        app.buttons["pauseTimer"].tap()
        let paused = elapsed.label
        sleep(2)
        XCTAssertEqual(elapsed.label, paused)   // 일시정지 중엔 멈춰 있다

        app.buttons["resumeTimer"].tap()

        // 재는 중 뒤로: 시스템 뒤로 대신 '나가기' → 기록하기 / 기록하지 않고 나가기 (바깥을 눌러 취소하면 그대로)
        let leave = app.buttons["leaveBrew"]
        XCTAssertTrue(leave.waitForExistence(timeout: 3))
        leave.tap()
        let leaveDialog = app.sheets.firstMatch
        XCTAssertTrue(leaveDialog.waitForExistence(timeout: 3))
        XCTAssertTrue(leaveDialog.buttons["기록하지 않고 나가기"].exists && leaveDialog.buttons["기록하기"].exists)
        cancel(leaveDialog, outside: CGVector(dx: 0.5, dy: 0.72))   // 단계표 자리(눌러도 아무 일 없음)
        XCTAssertTrue(app.buttons["pauseTimer"].waitForExistence(timeout: 3))
        edgeSwipeBack()   // 가장자리 스와이프로도 나가지지 않는다 (예전엔 측정이 말없이 사라짐)
        sleep(1)
        XCTAssertTrue(app.buttons["pauseTimer"].exists)

        // 기록하지 않고 나가기 → 레시피 목록으로(분할 보기 상세에서도 닫힌다). 카드에 남아 0:00이 된 게 아니어야 한다
        leave.tap()
        XCTAssertTrue(leaveDialog.waitForExistence(timeout: 3))
        leaveDialog.buttons["기록하지 않고 나가기"].tap()
        XCTAssertTrue(elapsed.waitForNonExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(app.buttons["startTimer"].exists)
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
        app.buttons["startTimer"].tap()

        // 초기화: 저장 없이 0:00으로 돌아가 '타이머 시작'이 다시 보인다 (확인 다이얼로그 거침)
        app.buttons["resetTimer"].tap()
        let dialog = app.sheets.firstMatch   // confirmationDialog는 Sheet로 노출된다
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        dialog.buttons["초기화"].tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))

        app.buttons["startTimer"].tap()
        sleep(1)
        leave.tap()   // 나가기 대화상자의 '기록하기' → 새 기록 폼 (아래 '기록하기' 버튼과 같은 길)
        XCTAssertTrue(leaveDialog.waitForExistence(timeout: 3))
        leaveDialog.buttons["기록하기"].tap()
        XCTAssertTrue(element(containing: "새 기록").waitForExistence(timeout: 3))
        // 추출 시간 필드(식별자 없음): 단계 시각 필드를 뺀 m:ss 값 필드
        let measured = app.textFields.matching(NSPredicate(format: "NOT identifier BEGINSWITH 'stepTime' AND value MATCHES '^[0-9]+:[0-9]{2}$'")).firstMatch
        scrollTo(measured)
        XCTAssertNotEqual(measured.value as? String, "0:00")
        app.buttons["저장"].tap()
        XCTAssertTrue(app.buttons["저장"].waitForNonExistence(timeout: 3))   // 시트 닫힘 → 카드로 복귀
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))   // 기록했으니 타이머는 처음으로 → 뒤로가 다시 보인다

        edgeSwipeBack()   // 재고 있지 않으면 가장자리 스와이프로 뒤로 간다 (위 '막힘' 검사의 대조). 카드에선 탭 바가 숨겨진다
        let beans = tab("원두")
        XCTAssertTrue(beans.waitForExistence(timeout: 3))
        beans.tap()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        scrollTo(element(containing: "평점 없음"))   // 평점 0으로 저장된 새 기록
    }

    /// 상세 화면 상단 "추출 카드 열기" 행 → 추출 카드
    /// 팀원 원두(보기 전용, -seedTeam): 팀원 → 원두 → 문서에 편집·기록 추가·AI 맛 보정이 없고, 타이머는 되지만 '기록하기'가 없다
    func testTeammateBeansReadOnly() {
        app.launchArguments.append("-seedTeam")
        app.launch()
        tab("팀원").tap()
        let member = element(containing: "테스트 팀원")
        XCTAssertTrue(member.waitForExistence(timeout: 5))
        member.tap()
        XCTAssertTrue(element(containing: "형식이 달라").waitForExistence(timeout: 5))   // 못 읽은 문서 안내
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(element(containing: "테스트 팀원의 원두 · 보기 전용").waitForExistence(timeout: 3))
        let open = app.descendants(matching: .any).matching(identifier: "openBrewCardIced").firstMatch
        scrollTo(open)
        XCTAssertFalse(app.buttons["편집"].exists)
        XCTAssertFalse(app.buttons["calibrate"].exists)
        XCTAssertFalse(element(containing: "기록 추가").exists)
        XCTAssertTrue(element(containing: "에어로프레스").exists)   // 추출 기록은 보인다
        open.tap()
        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        XCTAssertTrue(app.buttons["pauseTimer"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["finishBrew"].exists)
        // 재는 중 나가기: 기록할 수 없으니 '기록하지 않고 나가기'만 → 원두 문서로 (스택에 밀어 넣은 경로)
        app.buttons["leaveBrew"].tap()
        let dialog = app.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        XCTAssertFalse(dialog.buttons["기록하기"].exists)
        dialog.buttons["기록하지 않고 나가기"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["startTimer"].exists)
    }

    /// 원두 문서에서 별점·즐겨찾기 → 목록 행에 ♥ ★4 → 별점순 → 즐겨찾기만 보기(제목이 바뀌고 다른 원두는 빠짐)
    func testMarkBeanSortAndFilter() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1"), other = element(containing: "BLACK")
        XCTAssertTrue(row.waitForExistence(timeout: 5) && other.exists)
        func pickSort(_ name: String) {
            app.buttons["sortMenu"].firstMatch.tap()
            let item = app.buttons[name].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 3)); item.tap()
        }
        pickSort("즐겨찾기만")
        XCTAssertTrue(element(containing: "즐겨찾기한 원두가 없어요").waitForExistence(timeout: 3))
        pickSort("즐겨찾기만")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        let four = app.buttons["원두 별점 4점"], like = app.buttons["likeButton"]
        XCTAssertTrue(four.waitForExistence(timeout: 3))
        four.tap(); like.tap()
        XCTAssertTrue(four.isSelected && like.isSelected)
        shot("typed-mark-bean")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(elements(containing: "에티오피아 예가체프 G1", "즐겨찾기, 별점 4점").firstMatch.waitForExistence(timeout: 3))
        pickSort("별점순")
        shot("typed-mark-list")
        pickSort("즐겨찾기만")
        XCTAssertTrue(app.navigationBars["즐겨찾기"].waitForExistence(timeout: 3))
        XCTAssertTrue(row.exists && other.waitForNonExistence(timeout: 3))
        shot("typed-mark-liked")
        pickSort("최신순")   // 정렬은 기기에 남는다 → 다른 테스트를 위해 되돌림
    }

    func testOpenBrewCardFromDetail() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let hot = app.buttons["servingHOT"]   // 원두 문서는 ICED 탭이 먼저 열린다(2026-12-03 웹과 맞춤)
        XCTAssertTrue(hot.waitForExistence(timeout: 3))
        hot.tap()
        let open = app.descendants(matching: .any).matching(identifier: "openBrewCard").firstMatch
        scrollTo(open)
        XCTAssertTrue(app.buttons["편집"].exists && app.buttons["calibrate"].exists)   // 내 원두엔 있음(testTeammateBeansReadOnly의 대조)
        open.tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
    }

    /// 레시피 탭: 시드 원두는 HOT ★·ICED ★ 카드 두 장 → ICED 필터로 HOT 카드가 사라진다 → ICED 카드의 추출 카드에 얼음·최종 비율
    func testRecipeTabHotIcedFilter() {
        app.launchArguments.append("-seed")
        app.launch()
        tab("레시피").tap()
        let hotCard = elements(containing: "에티오피아", "HOT").firstMatch
        let icedCard = elements(containing: "에티오피아", "ICED").firstMatch
        XCTAssertTrue(hotCard.waitForExistence(timeout: 5))
        XCTAssertTrue(icedCard.exists)

        segment("ICED").tap()
        XCTAssertTrue(hotCard.waitForNonExistence(timeout: 3))
        XCTAssertTrue(icedCard.exists)
        icedCard.tap()

        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "얼음 120g").exists)
        XCTAssertTrue(element(containing: "최종 1:15").exists)
    }

    /// 추출 카드 컵 피커: 591ml 텀블러 + 얼음 가득 → 음료·원두가 비율대로 늘고 5:5 안내, 얼음 없이 채우면 30g 상한 경고, 타이머가 돌면 접힌다
    func testCupPickerScalesRecipe() {
        app.launchArguments.append("-seed")
        app.launch()
        tab("레시피").tap()
        let icedCard = elements(containing: "에티오피아", "ICED").firstMatch
        XCTAssertTrue(icedCard.waitForExistence(timeout: 5))
        icedCard.tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "얼음 120g").exists)          // 레시피 그대로

        app.segmentedControls.buttons["591ml"].tap()
        XCTAssertTrue(element(containing: "591ml → 음료").waitForExistence(timeout: 3))
        XCTAssertFalse(element(containing: "얼음 5:5").exists)            // 기본은 보통 — 경고 없음
        app.segmentedControls.buttons["가득"].tap()
        XCTAssertTrue(element(containing: "얼음 5:5").waitForExistence(timeout: 3))   // 가득 안내
        XCTAssertTrue(element(containing: "얼음 142g").exists)            // 120 × (591×0.6 ÷ 300) = 142 — 비율 유지
        XCTAssertFalse(element(containing: "얼음 120g").exists)

        app.segmentedControls.buttons["레시피 얼음만"].tap()
        XCTAssertTrue(element(containing: "두 번 나눠").waitForExistence(timeout: 3))   // 591g 음료 → 원두 39.5g > 30g

        app.buttons["startTimer"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["355ml"].waitForNonExistence(timeout: 3))   // 추출 중엔 컵·농도가 요약 한 줄로 접힌다
    }

    /// 원두 문서에서 용량·원두를 직접 입력 → 그 자리에서 양이 바뀌고 → 키패드 '완료'로 닫히고 → 추출 카드로 이어진다 → 되돌리기
    func testTypedPortionCarriesToBrewCard() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let ml = app.textFields["mlField"], dose = app.textFields["portionDoseField"]
        let toggle = app.buttons["portionToggle"]
        scrollTo(toggle)
        XCTAssertFalse(ml.exists)   // 평소엔 접혀 있고 농도만 보인다
        XCTAssertTrue(app.descendants(matching: .any)["strengthPicker"].exists)
        shot("typed-closed")
        toggle.tap()
        XCTAssertTrue(ml.waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "얼음 120g").exists)
        ml.tap(); ml.typeText("450")
        XCTAssertTrue(element(containing: "얼음 180g").waitForExistence(timeout: 3))   // 300 → 450, 비율 그대로
        XCTAssertTrue(element(containing: "원두 30g").exists)
        dose.tap(); dose.typeText("25")
        XCTAssertTrue(element(containing: "보다 연해요").waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "원두 25g").exists)
        shot("typed-keyboard")
        app.buttons["portionDone"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        shot("typed-card")

        let open = app.descendants(matching: .any).matching(identifier: "openBrewCardIced").firstMatch
        scrollTo(open)
        open.tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
        shot("typed-brewcard")
        XCTAssertTrue(element(containing: "450ml → 음료 450g · 원두 25g").exists)
        ml.tap()   // 추출 카드는 아래 '타이머 시작' 막대가 키패드 위로 올라온다 — 입력 칸·완료가 가리지 않아야 한다
        XCTAssertTrue(app.buttons["portionDone"].waitForExistence(timeout: 3))
        shot("typed-brewcard-keyboard")
        XCTAssertTrue(app.buttons["portionDone"].isHittable && dose.isHittable)
        dose.tap(); dose.typeText("5")   // 25 → 255: 원두 칸으로 바로 넘어가진다
        app.buttons["portionDone"].tap()
        app.buttons["resetPortion"].tap()
        XCTAssertTrue(element(containing: "얼음 120g").waitForExistence(timeout: 3))
    }

    /// 상세의 "★ ICED 기준 레시피" 행 → 추출 카드(얼음 표시) → 뒤로 → 기록 추가: 보고 있던 ICED 탭의 ★로 채워지고(원두 20g)
    /// HOT으로 바꾸면 HOT ★(15g), 다시 ICED면 ICED ★(원두 20g·얼음 120g) · 최종 비율 1:15 → 저장 → 상세에 ICED 기록이 늘어난다
    func testIcedRecordFromDetail() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let openIced = app.descendants(matching: .any).matching(identifier: "openBrewCardIced").firstMatch
        scrollTo(openIced)
        openIced.tap()
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "얼음 120g").exists)
        app.navigationBars.buttons.firstMatch.tap()   // 뒤로

        let addBrew = app.buttons["기록 추가"]
        scrollTo(addBrew)
        addBrew.tap()
        app.buttons["recipeToggle"].tap()
        let dose = app.textFields["doseField"]
        XCTAssertTrue(dose.waitForExistence(timeout: 3))
        XCTAssertEqual(dose.value as? String, "20")   // 보고 있던 ICED 탭의 ★로 채움
        segment("HOT").tap()
        XCTAssertTrue((dose.value as? String ?? "").contains("15"))   // HOT ★로 다시 채움

        segment("ICED").tap()
        let ice = app.textFields["iceField"]
        XCTAssertTrue(ice.waitForExistence(timeout: 3))
        XCTAssertTrue((ice.value as? String ?? "").contains("120"))   // ICED ★로 다시 채움
        XCTAssertTrue((dose.value as? String ?? "").contains("20"))
        let finalRatio = element(containing: "최종 비율")
        scrollTo(finalRatio)
        XCTAssertTrue(elements(containing: "최종 비율", "1:15").firstMatch.exists)   // (180+120)/20
        app.buttons["저장"].tap()
        XCTAssertTrue(app.buttons["저장"].waitForNonExistence(timeout: 3))

        // 행은 라벨이 합쳐진 버튼 하나("V60, ICED, 평점 4점, …"; 셀에는 라벨이 없다). 맨 아래 기록까지 스크롤하면 추출 기록 섹션이 다 보인다
        scrollTo(element(containing: "에어로프레스"))
        // ★ ICED 기준 레시피 행 + 시드 ICED 기록 + 새 ICED 기록 → 최소 2개
        XCTAssertGreaterThanOrEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'ICED'")).count, 2)
    }

    /// 레시피 카드의 '레시피 편집'은 레시피 숫자만(평점 없음), '기록하기'는 날짜·시간·평점·맛 메모 + 접힌 '내린 레시피' → 저장하면 추출 기록에 쌓인다(2026-12-24)
    func testRecipeEditVsRecord() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let edit = app.buttons["editRecipe"]
        scrollTo(edit)
        XCTAssertEqual(edit.label, "레시피 편집")
        edit.tap()
        XCTAssertTrue(app.textFields["doseField"].waitForExistence(timeout: 3))   // 펼칠 필요 없음
        XCTAssertFalse(app.buttons["1점"].exists)   // 평점 없음
        XCTAssertFalse(app.buttons["recipeToggle"].exists)
        // 카드가 뒤에 떠 있는 채로 레시피 단계를 지워도(살아 있는 기록을 고침) 앱이 죽지 않는다
        let step0 = app.cells.containing(.textField, identifier: "stepTime0").firstMatch
        scrollTo(step0)
        step0.swipeLeft()
        let del = app.buttons.matching(NSPredicate(format: "label == '삭제' OR label == 'Delete'")).firstMatch
        XCTAssertTrue(del.waitForExistence(timeout: 3))
        del.tap()
        app.buttons["완료"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 3))

        let log = app.buttons["logBrew"]
        scrollTo(log)
        log.tap()
        XCTAssertTrue(app.buttons["recipeToggle"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.textFields["doseField"].exists)   // 레시피 숫자는 접혀 있다
        app.buttons["1점"].tap()   // 시드 평점(5·4·3)과 겹치지 않게
        app.buttons["저장"].tap()
        XCTAssertTrue(app.buttons["저장"].waitForNonExistence(timeout: 3))
        let newRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '평점 1점'")).firstMatch
        scrollTo(newRow)   // 추출 기록에 새 행

        // ★ 기준 레시피로 → 목록에서 빠지고 카드가 된다
        newRow.tap()
        let promote = app.buttons["promoteButton"]
        XCTAssertTrue(promote.waitForExistence(timeout: 3))
        promote.tap()
        XCTAssertTrue(newRow.waitForNonExistence(timeout: 3))

        // 기록 삭제(확인 후) → 행이 사라진다
        let aero = app.buttons.matching(NSPredicate(format: "label CONTAINS '에어로프레스'")).firstMatch
        scrollTo(aero)
        aero.tap()
        let delete = app.buttons["이 기록 삭제"]
        scrollTo(delete)
        delete.tap()
        let dialog = app.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        dialog.buttons["삭제"].tap()
        XCTAssertTrue(aero.waitForNonExistence(timeout: 3))

        // 레시피 삭제 — 시트를 띄운 카드가 함께 사라져도 문제없이 원두 화면으로
        scrollTo(edit)
        edit.tap()
        let deleteRecipe = app.buttons["이 레시피 삭제"]
        scrollTo(deleteRecipe)
        deleteRecipe.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        dialog.buttons["삭제"].tap()
        XCTAssertTrue(deleteRecipe.waitForNonExistence(timeout: 3))
        scrollTo(app.buttons["기록 추가"])
    }

    /// 업데이트 공지: -debugNotice면 켤 때 '새로워진 점'이 뜨고 확인으로 닫힌다. 설정 '업데이트 소식'으로 다시 볼 수 있다.
    /// (-debugNotice 없는 -inMemory 실행에선 공지가 아예 꺼진다 — 다른 UI 테스트가 다 그 확인)
    func testUpdateNoticeSheet() {
        app.launchArguments += ["-seed", "-debugNotice"]
        app.launch()
        let ok = app.buttons["noticeOK"]
        XCTAssertTrue(ok.waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "새로워진 점").exists)
        XCTAssertTrue(element(containing: "내 장비는 이제 설정에서").exists)
        ok.tap()
        XCTAssertTrue(ok.waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(containing: "에티오피아 예가체프 G1").waitForExistence(timeout: 3))

        app.buttons["settingsButton"].tap()
        XCTAssertTrue(element(containing: "Google 로그인하면 설정할 수 있어요").waitForExistence(timeout: 3))   // 로그인 전 내 장비
        let again = app.buttons["showNotices"]
        scrollTo(again)
        again.tap()
        XCTAssertTrue(ok.waitForExistence(timeout: 5))
        // 모아 보기: 가장 새 것만 펼쳐지고 지난 공지는 제목만 → 누르면 펼쳐진다
        XCTAssertTrue(element(containing: "12월 10일 업데이트 소식이에요").exists)
        XCTAssertFalse(app.staticTexts["지난 공지 내용"].exists)
        shot("typed-notice")
        let old = app.buttons.matching(NSPredicate(format: "label CONTAINS '지난 공지'")).firstMatch
        scrollTo(old)
        old.tap()
        XCTAssertTrue(app.staticTexts["지난 공지 내용"].waitForExistence(timeout: 3))
        ok.tap()
        XCTAssertTrue(ok.waitForNonExistence(timeout: 3))
        XCTAssertTrue(again.exists)   // 설정으로 돌아옴
    }

    /// AI로 만들기 '이번 요청 장비': 계정 내 장비(-debugGrinders로 주입)로 시작하고, 칩을 고치면 이번 요청에만 남는다(닫았다 열어도 유지, 계정 값은 그대로)
    /// AI 창: 붙여 넣은 사진을 빼서 사진이 0장이 되어도 앱이 죽지 않는다(2026-12-24 사용자 "생성 다되면 튕김" — 저장·버리기가 사진을 비울 때와 같은 길:
    /// 썸네일 ForEach가 인덱스로 job.photos[i]를 읽어, 지워진 뒤 남은 행이 범위 밖을 읽었다)
    func testAIPhotoRemovalDoesNotCrash() {
        app.launchArguments += ["-seed", "-debugAIPhoto"]
        app.launch()
        let remove = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '빼기'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["붙여넣기"].exists)   // 앱이 살아 있다
    }

    func testAIRequestEquipmentSeedsFromAccount() {
        app.launchArguments += ["-seed", "-debugGrinders", "코만단테 C40"]
        app.launch()
        XCTAssertTrue(element(containing: "에티오피아 예가체프 G1").waitForExistence(timeout: 5))
        tab("레시피").tap()   // 레시피 목록이 계정 장비를 채운다(loadEquipmentIfNeeded)
        XCTAssertTrue(element(containing: "에티오피아 예가체프 G1").waitForExistence(timeout: 5))
        tab("원두").tap()

        let open = app.buttons["AI로 만들기"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 3))
        open.tap()
        let row = app.descendants(matching: .any)["equipment"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "그라인더 1대").waitForExistence(timeout: 3))   // 계정 값으로 시작
        XCTAssertTrue(element(containing: "기본값은 설정의").exists)
        row.tap()   // 펼치기
        let chip = app.buttons["타임모어 C3S"]
        XCTAssertTrue(chip.waitForExistence(timeout: 3))
        chip.tap()
        XCTAssertTrue(element(containing: "그라인더 2대").waitForExistence(timeout: 3))

        app.buttons["닫기"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        open.tap()
        XCTAssertTrue(element(containing: "그라인더 2대").waitForExistence(timeout: 5))   // 이번 요청 사본은 닫아도 남음
    }

    /// 설정 시트: "JSON 백업" 섹션에 내보내기·AirDrop 공유·가져오기 → 내보내기는 시스템 문서 피커(취소로 닫음) → 완료로 목록 복귀
    func testSettingsBackupSheet() {
        app.launchArguments.append("-seed")
        app.launch()
        let row = element(containing: "에티오피아 예가체프 G1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.buttons["settingsButton"].tap()

        let export = app.buttons["exportBackup"]
        XCTAssertTrue(export.waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "JSON 백업").exists)
        XCTAssertTrue(app.buttons["importBackup"].exists)
        XCTAssertTrue(element(containing: "AirDrop / 공유").waitForExistence(timeout: 3))   // 임시 파일 준비 뒤 나타나는 ShareLink

        XCTAssertTrue(export.isHittable)
        export.tap()
        // fileExporter = 시스템 문서 피커(별도 프로세스). XCUITest는 원격 뷰 트리를 앱 하위로 본다 ('Browse View (Picker)', '저장')
        let picker = app.otherElements["Browse View (Picker)"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == '저장' OR label == 'Save'")).firstMatch.exists)
        // 닫기: 폴더 안이면 뒤로(둘러보기 루트) → 취소. 취소가 없으면 시트를 끌어내려 닫는다
        let back = app.buttons["BackButton"]
        if back.exists { back.tap() }
        let cancel = app.buttons.matching(NSPredicate(format: "label == '취소' OR label == 'Cancel'")).firstMatch
        if cancel.waitForExistence(timeout: 3) { cancel.tap() } else { picker.swipeDown() }
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        XCTAssertFalse(element(containing: "내보내기 실패").exists)

        let done = app.buttons["완료"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(export.waitForNonExistence(timeout: 3))
        XCTAssertTrue(row.waitForExistence(timeout: 3))
    }
}
