# BeanWiki (빈위키)

**내가 마신 원두를 문서처럼 쌓아 두는 개인용 커피 위키.** iPhone·iPad·Mac에서 같은 코드로 돌아갑니다. 이름은 Bean + 나무위키에서 왔습니다. 원두 한 봉지가 백과사전 항목 하나가 되고, 그 아래에 추출 기록이 편집 이력처럼 쌓입니다.

## 무엇을 하는 앱인가

홈카페에서 원두를 바꿀 때마다 같은 질문을 반복하게 됩니다. 이 원두는 어디 농장 것이었지, 지난번에 몇 도로 몇 그램 내렸더니 괜찮았지, 컵노트에 뭐라고 적혀 있었지. BeanWiki는 그 답을 원두별 문서 한 장에 모읍니다.

- **원두 문서** — 로스터리, 원산지, 산지/재배지, 농장, 고도, 품종, 가공 방식, 로스팅 포인트, 판매 페이지, 패키지 사진, 메모. 사진이 없는 원두는 목록에서 앱 로고 마크 타일로 보입니다. 메모·노트의 `**굵게**`는 굵은 글씨로 렌더링됩니다. 원산지(43개국, 국기), 품종(61종, 계통별), 가공 방식(37종), 로스팅 포인트(7단계, 원두색)는 카테고리 피커에서 고르고, 목록에 없으면 직접 입력해 추가합니다.
- **컵노트** — SCA 커피 플레이버 휠 97개에 한국 로스터리 통용 노트(유자, 청포도, 리치, 라벤더, 밀크초콜릿 …) 32개를 더한 129개 향미를 9개 카테고리(과일, 신맛/발효, 녹색/채소, 기타, 구운, 향신료, 견과/코코아, 단맛, 꽃)와 색으로 고릅니다. 목록에서는 색 점으로 보여 원두를 한눈에 구분할 수 있습니다.
- **추출 기록** — 추출 중 바뀌지 않는 조건(원두 g, 물 온도, 분쇄도)과 **푸어 단계 슬롯**(몇 초에 누적 몇 g을 어떤 방식으로)을 나눠 적습니다. 단계를 추가하면 물 총량과 비율이 따라 계산됩니다. 레시피 카드의 **기록하기**는 날짜·실제 시간·평점·맛 메모를 남기고(레시피 숫자는 '내린 레시피'로 접혀 있다가 다르게 내렸을 때만 고침), **레시피 편집**은 ★ 기준 레시피의 숫자·메모만 고칩니다. 원두 화면의 추출 기록에는 ★가 아닌 기록만 모이고, 잘 나온 기록은 **★ 기준 레시피로** 올리면 카드의 레시피가 됩니다(원래 ★는 기록으로). 새 기록은 저절로 ★가 되지 않습니다.
- **HOT / ICED × 드리퍼** — 기록마다 서빙과 드리퍼(V60, V60 NEO, V60 NEO 스위치, 칼리타 101 …)를 고르고, ICED는 서버 얼음 g을 따로 적어 브루 비율과 최종 비율(물+얼음)이 함께 계산됩니다. ★ 기준 레시피는 **서빙 × 드리퍼** 조합마다 하나씩 둘 수 있어, 같은 원두의 V60 · V60 NEO · NEO 스위치 레시피가 나란히 남습니다. 새 기록 폼에서 드리퍼를 바꾸면 그 드리퍼의 기준 레시피로 미리 채워집니다. 기록에 **변형 이름**(예: "연하게", "여자친구용")을 붙이면 같은 서빙·드리퍼 아래에서도 별도 ★로 남고, 레시피 카드와 추출 카드에 배지로 보입니다. 양을 바꾸는 건 변형이 아니라 추출 카드의 **컵 피커**(355 / 473 / 591 ml)가 비율 그대로 늘려 주고, 농도는 **농도 버튼**(기본 / 연하게 / 진하게)이 원두량만 바꿔(연하게 ×0.75, 물·얼음·분쇄·온도 유지) 즉시 만들어 줍니다. 그 상태로 **기록하기**를 누르면 변형 이름이 붙은 별도 기록으로 남습니다.
- **싱글 오리진 / 블렌드** — 원두 유형을 구분합니다. 블렌드는 구성 산지를 "콜롬비아 · 브라질"처럼 이어 적고 목록·문서에 블렌드 배지가 붙으며, Mac 사이드바에서 유형별로 걸러 볼 수 있습니다.
- **레시피 탭과 추출 카드** — 원두마다 서빙별 ★ 기준 레시피가 카드 하나로 모이고(드리퍼가 여럿이면 카드를 연 뒤 위쪽 **드리퍼 선택**으로 V60 / V60 NEO / V60 NEO 스위치를 바꿔 봅니다) 전체 / HOT / ICED로 걸러 볼 수 있습니다. 목록의 각 카드는 `원두 20g  물 180g  얼음 120g  온도 94℃ …`처럼 라벨 붙은 숫자와 그라인더별 칩(타임모어 C3S · S5 PRO · 코만단테 C40 · 홀츠클로츠 E80 · 매버릭)을 보여 줍니다. 카드를 열면 원두·물·얼음·온도·비율·최종 비율이 라벨 위·값 아래 칸으로, 분쇄도가 그라인더별 칩으로, 푸어 단계가 큰 글씨로 나오며 단계마다 목표 유속(예: `3~4 g/s`)이 칩으로 붙고, **타이머 시작**을 누르면 경과 시간에 맞춰 지금 부어야 할 누적 g과 기법이 안내되고, 다음 푸어까지 남은 초가 큰 숫자와 진행 바로 보입니다(단계 전환 햅틱, 추출 중 화면 켜짐 유지). **추출 끝**을 누르면 실제 시간이 들어간 새 기록이 만들어져 별점만 매기면 됩니다.
- **ChatGPT 연동 (앱 안에 AI 없음)** — 함께 들어 있는 프롬프트(`ChatGPT_Prompt.md`)에 원두를 알려주면 ChatGPT가 산지·품종·가공·컵노트를 조사하고 ICED·HOT 레시피를 둘 다 설계한 뒤 마지막에 JSON을 출력합니다. 그 JSON을 복사해 앱의 **가져오기** 버튼을 누르면 원두 문서와 기준 레시피가 한 번에 만들어집니다. 로스터리 표기(Heirloom, Washed, 플로럴, 레몬캔디 …)는 가져올 때 앱 목록의 표준 이름으로 자동 정규화됩니다. 맛 피드백을 주고 받은 보정 레시피도 같은 방법으로 붙여넣으면 기존 원두로 들어가고, 같은 서빙·드리퍼의 ★가 새 레시피로 바뀝니다(평점 준 이전 ★는 기록으로 남음 — 웹 가져오기·AI로 만들기와 같은 규칙).

- **용량·원두 직접 입력** — 레시피 카드(앱 원두 문서·추출 카드, 웹)의 **용량·원두 직접 입력**을 눌러 마실 양(ml)이나 원두(g)를 적으면 물·얼음·단계별 누적 g이 그 자리에서 다시 계산됩니다. 하나만 적으면 레시피 비율 그대로, 둘 다 적으면 그 값에 맞추고 비율이 얼마나 달라졌는지 알려 줍니다. **농도**(기본·연하게·진하게)도 같은 자리에 있고, 앱 추출 카드에는 자주 쓰는 컵(355·473·591ml)과 얼음 정도가 더 있습니다. 레시피 자체는 바뀌지 않습니다.
- **즐겨찾기·별점** — 원두 문서(앱·웹)에서 원두마다 별점(1~5)과 ♡ 즐겨찾기를 남깁니다. 목록은 최신순·이름순·**별점순**으로 정렬하고(별점 없는 원두는 뒤), 즐겨찾기만 모아 볼 수 있습니다(Mac·웹은 사이드바·분류의 **즐겨찾기**, iPhone은 정렬 메뉴의 **즐겨찾기만**). 기록마다 주는 평점·★ 기준 레시피와는 별개이고, 팀원 원두에서는 그 팀원이 남긴 표시가 보입니다. 웹에서는 원두 문서가 아니라 회원 문서(`members/{uid}.marks`)에 저장합니다 — 0.9.15 이하 앱이 원두 문서를 통째로 다시 쓰며 새 칸을 지우기 때문입니다.
- **Mac 앱** — 같은 소스가 macOS 26에서 Mac다운 3열 창으로 열립니다. 왼쪽 사이드바는 색인(전체 원두 · 즐겨찾기 · 레시피 · HOT/ICED · 로스터리별 · 원산지별, 개수 배지), 가운데는 목록과 검색, 오른쪽은 원두 문서 또는 추출 카드. 추출 기록은 정렬 가능한 표로, 설정은 ⌘, 창으로 열립니다. ⌘N 새 원두, ⇧⌘V 클립보드 가져오기, ⌫·우클릭 삭제(확인 후), 툴바와 사이드바 아래에 동기화 상태 표시.
- **디자인** — `Theme.swift` 한 파일의 토큰(크림 캔버스·카드·헤어라인, 숲색 브랜드, 체리 ★, HOT 앰버 / ICED 틸, 반지름 8·12·16, 간격 4~32)을 iPhone·Mac이 함께 씁니다. 원두 문서는 위키 인포박스 형태, 기록 폼은 맨 위에 `1:16 · 92℃ · 2:45` 숫자 헤더, 플레이버 피커는 카테고리 탭. 라이트·다크 모두 지원. 방향 문서는 `docs/DESIGN_DIRECTION.md`.
- **JSON 백업** — 설정(톱니)에서 원두·기록 전체를 JSON 파일로 내보내고(AirDrop·공유 가능) 다시 가져옵니다. 가져오기는 항목별로 더 최근에 수정된 쪽을 남기고, 삭제도 기기 간에 전파됩니다(사진 제외).
- **Google Drive 자동 동기화 (iPhone ↔ Mac)** — 설정에서 Google 계정으로 로그인하면 원두·기록·사진이 그 계정의 Drive 앱 데이터 영역(사용자에게 보이지 않는 공간)에 저장되고, 다른 기기에서 같은 계정으로 로그인하면 자동으로 맞춰집니다. 저장 후 5초, 앱을 앞으로 가져올 때, 지금 동기화 버튼에서 실행되며 항목별로 더 최근 수정본이 남습니다. 외부 SDK 없이 OAuth PKCE + Drive REST만 씁니다.
- **웹 빈위키와 연동** — 같은 Google 계정이 웹 빈위키에 초대돼 있으면 원두·기록이 웹(Firestore `members/{uid}/beans`)과도 맞춰집니다. 동기화 때마다 웹 변경을 받아 같은 규칙(항목별 최근 수정본, 삭제 표시)으로 합친 뒤, 웹과 다른 원두만 올립니다. 웹에서 바꾼 내용은 앱을 앞으로 가져오거나 저장·수동 동기화할 때 들어오고, 앱에서 바꾼 내용은 웹에 바로 보입니다. 사진은 웹에 올리지 않습니다(Drive만).

데이터는 기기 안(SwiftData)에 저장되고, Google 동기화는 선택입니다. 로그인하지 않으면 네트워크를 쓰지 않습니다.

## 화면

<table>
<tr><th>원두 목록</th><th>원두 문서</th><th>추출 기록 (푸어 단계)</th><th>플레이버 피커</th></tr>
<tr><td><img src="docs/screenshots/01-list.png" width="200" alt="원두 목록"></td><td><img src="docs/screenshots/02-detail.png" width="200" alt="원두 문서"></td><td><img src="docs/screenshots/03-brew-steps.png" width="200" alt="추출 기록 (푸어 단계)"></td><td><img src="docs/screenshots/04-flavor-picker.png" width="200" alt="플레이버 피커"></td></tr>
</table>

<table>
<tr><th>레시피 탭 (HOT / ICED)</th><th>추출 카드 (ICED)</th><th>기록 폼 (ICED)</th><th>원산지 피커 (국기)</th></tr>
<tr><td><img src="docs/screenshots/07-recipes.png" width="200" alt="레시피 탭 (HOT / ICED)"></td><td><img src="docs/screenshots/08-brew-card.png" width="200" alt="추출 카드 (ICED)"></td><td><img src="docs/screenshots/09-brew-form-iced.png" width="200" alt="기록 폼 (ICED)"></td><td><img src="docs/screenshots/06-country-picker.png" width="200" alt="원산지 피커 (국기)"></td></tr>
</table>

<table>
<tr><th>Mac — 원두 문서 (3열)</th><th>Mac — 레시피 목록 / 추출 카드</th></tr>
<tr><td><img src="docs/screenshots/10-mac-beans.png" width="420" alt="Mac — 원두 문서 (3열)"></td><td><img src="docs/screenshots/11-mac-recipes.png" width="420" alt="Mac — 레시피 목록 / 추출 카드"></td></tr>
</table>

<table>
<tr><th>Mac — 기록 폼 (숫자 헤더)</th><th>Mac — 다크 모드</th></tr>
<tr><td><img src="docs/screenshots/12-mac-brew-form.png" width="420" alt="Mac — 기록 폼 (숫자 헤더)"></td><td><img src="docs/screenshots/13-mac-beans-dark.png" width="420" alt="Mac — 다크 모드"></td></tr>
</table>

원두 편집 화면(배지 피커): `docs/screenshots/05-bean-form.png`

앱 아이콘: **Bookmark Bean** — 원두에 꽂힌 책갈피(기록해 둔 항목으로서의 원두). 마스터 SVG·변형·가이드는 `docs/logo/`.

## 요구 사항

Xcode 26.6 이상, iOS 26.0 / macOS 26.0 이상. 외부 의존성 없음 (SwiftUI + SwiftData). 한 타깃이 iPhone·iPad·Mac을 모두 빌드합니다.

## 실행

```
open BeanMuWiki.xcodeproj      # 실행 대상에서 iPhone 시뮬레이터·연결된 iPhone·My Mac 중 선택 후 ⌘R
```

- `-seed` 런치 인자: 샘플 원두 1개와 기록 2개(푸어 단계 포함)를 넣고 시작 (DEBUG 전용)
- `-inMemory` 런치 인자: 저장하지 않는 빈 상태로 시작 (UI 테스트가 사용)
- 스크린샷 (DEBUG 전용): `-inMemory`에 환경 변수 `BEANMUWIKI_BACKUP`로 백업 JSON 본문을 넘기면 실제 저장소·동기화를 건드리지 않고 그 데이터로 화면을 채웁니다. `-debugBean 이름일부`(그 원두 / 그 원두의 ICED ★ 레시피 선택), Mac `-debugWindow 1400x880` · `-debugSidebar recipes` · `-debugAppearance light|dark`, iPhone `-debugTab recipes` · `-debugOpen`. README 스크린샷(01·02·07·08·10·11·13)은 이 방식으로 실제 데이터에서 찍었습니다.

실기기 설치는 타깃 → Signing & Capabilities에서 본인 Team을 고른 뒤 ⌘R. 무료 Apple ID는 7일마다 재설치가 필요합니다.

### Google 동기화 켜기 (직접 빌드하는 경우)

이 저장소에는 Google OAuth 클라이언트 ID가 들어 있지 않아 설정 화면에 "클라이언트 ID가 설정되지 않았습니다"라고 나옵니다. 본인 Google Cloud 프로젝트에서 무료로 만들면 됩니다(10분).

1. [console.cloud.google.com](https://console.cloud.google.com) → 새 프로젝트 → **API 및 서비스 → 라이브러리**에서 **Google Drive API** 사용 설정.
2. **Google Auth Platform**(OAuth 동의 화면) → 대상 **외부**, 본인 Gmail을 테스트 사용자로 추가 → 범위에 `drive.appdata`, `userinfo.email` 추가 → **앱 게시**(비민감 범위라 검증 없이 게시 가능, 테스트 모드의 7일 토큰 만료를 피합니다).
3. **클라이언트 만들기** → 유형 **iOS**, 번들 ID `com.bonho.BeanMuWiki`(바꿨다면 본인 것) → 생성된 클라이언트 ID를 `BeanMuWiki/Sync/GoogleAuth.swift`의 `GoogleConfig.clientID`에 붙입니다. Mac 앱도 같은 클라이언트를 씁니다.

## 테스트

```
xcodebuild test -project BeanMuWiki.xcodeproj -scheme BeanMuWiki \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

- `BeanMuWikiTests/` — Swift Testing 단위 테스트 (비율·별점·기준 레시피·URL 보정·사진 축소·푸어 단계 파싱·JSON 가져오기·플레이버 휠·원산지/품종/가공/로스팅 데이터·스냅샷 병합/삭제 전파·PKCE·Keychain)
- `BeanMuWikiUITests/UserJourneyTests` — XCTest 유저 저니 (원두 추가 → 피커 선택 → 기록 추가 → 저장, 클립보드 JSON 가져오기, 레시피 탭 → 타이머 → 추출 끝 → 기록 저장, 설정 → 백업)
- `BeanMuWikiUITests/LayoutTests` — 레이아웃·비율 검사 (요소가 화면 밖으로 나가지 않는지, 입력 필드 폭, 설정 시트·플레이버 피커 배치, 접근성 큰 글자, 가로 모드). iPad 시뮬레이터에서도 같은 검사를 돌릴 수 있습니다:

```
xcodebuild test -project BeanMuWiki.xcodeproj -scheme BeanMuWiki \
  -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' -only-testing:BeanMuWikiUITests/LayoutTests
```

## ChatGPT로 원두와 레시피 넣기

1. `ChatGPT_Prompt.md` 전체를 ChatGPT 대화의 첫 메시지(또는 프로젝트 지침)로 넣고 원두 이름·로스터리를 알려줍니다. 사이드바 대화 제목은 ChatGPT가 첫 대화로 자동 생성하고 프롬프트로 직접 정할 수 없습니다 — 프롬프트를 **프로젝트 지침**에 넣어 두고 첫 메시지를 "OO 원두 레시피"처럼 보내면 대체로 그 이름으로 잡히고, 아니면 사이드바에서 이름을 바꿉니다. 프로젝트 지침은 8,000자 제한이라 프롬프트 전체 대신 `docs/ChatGPT_Project_Instructions.md`(핵심 요약)를 지침에 넣고, 프롬프트 전체는 프로젝트 파일로 올립니다.
2. 답변 맨 끝의 ```json 코드블록을 복사합니다.
3. 앱 목록 화면 상단 **가져오기**(클립보드 아이콘)를 누릅니다. 처음 한 번 iOS가 붙여넣기 허용을 물어보면 허용합니다.

JSON의 `iced`/`iceGrams`로 HOT·ICED를, `method`로 드리퍼(`"V60"` / `"V60 NEO"` / `"V60 NEO 스위치"`)를, `blend`로 블렌드 여부를 구분합니다(옛 `"V60 ICED"` 표기도 인식). 한 원두에 여러 레시피를 함께 넣으면 서빙 × 드리퍼 조합별 기준 레시피가 각각 만들어집니다. 프롬프트에는 V60 · V60 NEO · NEO 스위치의 드리퍼 프로필(구조·물빠짐·분쇄도·푸어 구조·온도 규칙)과 유속(g/s) 표, 원두마다 고르는 푸어 구조(P1~P5, 스위치 S1~S3)가 들어 있습니다. JSON 스키마는 프롬프트의 📦 섹션이 기준이고, 파서는 `BeanMuWiki/Models.swift`의 `BeanImport`입니다. 실제 출력 예시는 `docs/import-example.json`에 있으며, 그대로 복사해 가져오기로 테스트할 수 있습니다. 프롬프트는 V60 · V60 NEO · V60 NEO 스위치 + 타임모어 C3S(기준 14클릭)·타임모어 S5 PRO(기준 6.5)·코만단테 C40(기준 24클릭)·홀츠클로츠 E80(기준 35 Step)·홀츠클로츠 매버릭 1.0(기준 90클릭) + 타임모어 베이직 3 저울(유속 표시) 기준이고, 말하지 않으면 ICED·HOT × 드리퍼 3종 = 6개 레시피를 설계하게 쓰여 있으니 장비가 다르면 "고정 장비 세팅" 부분만 고쳐 쓰면 됩니다.

## 구조

```
BeanMuWiki/
  Models.swift          Bean, Brew, PourStep 모델과 BeanImport(JSON 파서)
  FlavorWheel.swift     플레이버 휠 데이터 (9카테고리 129향미, 별칭·표준 이름 매핑)
  BeanOptions.swift     원산지·품종·가공·로스팅 목록 (148개, 별칭·표준 이름 매핑)
  FlavorViews.swift     범용 카테고리 피커 시트, 폼 행, 배지, 플레이버 칩·색 점
  BeanListView.swift    원두 목록, 가져오기
  BeanDetailView.swift  원두 문서, 추출 기록 목록
  BeanFormView.swift    원두 생성/편집 (사진, URL, 플레이버)
  BrewFormView.swift    추출 기록 생성/편집 (조건 + 푸어 단계 + 평가)
  RecipesView.swift     레시피 탭 (원두별·서빙별 ★ 기준 레시피 카드)
  BrewCardView.swift    추출 카드 + 단계 안내 타이머
  Theme.swift           디자인 토큰 (색 라이트/다크 쌍, 반지름, 간격, 카드·캔버스 헬퍼, Pill)
  MacRootView.swift     macOS 3열 루트 (사이드바 색인 · 목록 · 문서), 동기화 상태 표시
  Platform.swift        iOS/macOS 차이를 흡수하는 헬퍼 (클립보드, 이미지 디코딩, 키보드, 시트 크기, ⌫ 삭제)
  Sync/Snapshot.swift   전체 데이터 JSON 스냅샷·병합(LWW)·삭제 전파(Tombstone)
  Sync/SettingsView.swift  설정 시트 (Google 동기화 + JSON 백업)
  Sync/GoogleAuth.swift    Google OAuth PKCE 로그인·토큰 갱신 (ASWebAuthenticationSession, SDK 없음)
  Sync/DriveClient.swift   Drive appDataFolder REST (목록·다운로드·업로드)
  Sync/SyncEngine.swift    동기화 엔진 (저장 후 디바운스·포그라운드·수동, LWW 병합, 사진 파일)
  Sync/FirestoreSync.swift 웹(Firestore) 연동 — 웹 문서 ↔ 스냅샷 변환, 받아 병합·다른 원두만 올림(그사이 웹 변경 시 다시)
  Sync/Keychain.swift      토큰 저장
BeanMuWikiTests/        단위 테스트
BeanMuWikiUITests/      UI 테스트
ChatGPT_Prompt.md       레시피 설계 프롬프트 + Import JSON 스키마
docs/                   로드맵(ROADMAP.md), 디자인 방향(DESIGN_DIRECTION.md), 스크린샷
```

## 디자인 리뷰

UI 레퍼런스 MCP(Mobbin · Nicelydone · Refero · Lazyweb · InspoAI) 연결과 2차 리뷰 결과, 로고 리디자인 컨셉은 `docs/DESIGN_REVIEW_2026-10.md`와 `docs/logo/`에 있습니다.

## 로드맵

시장조사(`docs/ROADMAP.md`) 기준 다음 순서로 붙일 예정입니다: 로스팅 날짜와 신선도 배지 → 맛 5축 레이더 → 로스터리·산지별 색인 페이지 → 구매 정보 → 패키지 사진 텍스트 인식.

## 개인정보

앱은 서버가 없고 데이터는 기기와 사용자 본인의 Google Drive 사이에서만 이동합니다. 자세한 내용은 `PRIVACY.md`.

## 라이선스

MIT — `LICENSE` 참고.
