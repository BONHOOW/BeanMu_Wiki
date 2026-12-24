# BeanWiki 개인정보처리방침 / Privacy Policy

최종 수정: 2026-12-03

BeanWiki(빈위키, 옛 이름 BeanMuWiki)는 개인이 만든 오픈소스(MIT) 커피 원두·추출 기록 앱(맥·iPhone)과, 초대받은 팀이 레시피를 나눠 보는 웹(https://beanwiki.web.app, 예전 주소 https://beanmuwiki-bf8c7.web.app도 같음)입니다. 광고·분석 도구·크래시 리포터는 넣지 않았습니다.

## 저장되는 곳

- **기기**: 앱에 입력한 원두 정보·추출 기록·컵노트·메모·사진은 기기 안(SwiftData)에 저장됩니다.
- **본인 Google Drive (선택)**: 설정에서 Google 계정으로 로그인하면 iPhone과 Mac 사이 동기화를 위해 아래 권한으로 스냅샷(`beanmuwiki.json`)과 사진을 **본인 Drive의 앱 전용 숨김 폴더**(appDataFolder)에 저장합니다. Drive의 다른 파일에는 접근하지 않습니다.

  | 범위 | 용도 |
  |---|---|
  | `https://www.googleapis.com/auth/drive.appdata` | 동기화 스냅샷과 사진 저장·읽기 |
  | `https://www.googleapis.com/auth/userinfo.email` | 설정 화면에 로그인 계정 표시 |

- **웹 빈위키 (초대된 계정만)**: 웹을 쓰거나, 초대된 계정으로 앱에 로그인하면 원두·레시피(사진 제외)가 Google Firebase(Firestore, 프로젝트 `beanmuwiki-bf8c7`)에 저장되고 앱과 동기화됩니다.
  - **초대된 팀원 모두**가 서로의 이름·이메일·Google 프로필 사진·원두와 레시피·추출 기록(평점·노트 포함), 원두 별점·즐겨찾기를 볼 수 있습니다(쓰기는 본인 것만).
  - 관리자(개발자)는 Firebase 콘솔에서 이 데이터에 접근할 수 있습니다.
  - 무료(Spark) 요금제라 Firestore 자동 백업은 없습니다. 앱의 설정 › JSON 백업으로 본인 데이터를 내보내 둘 수 있습니다.

## AI로 만들기 · AI 맛 보정

- 넣은 **판매 페이지 링크·원두 봉투/상세페이지 사진·요청 문구·레시피와 맛 피드백**이 Google Gemini API(Firebase AI Logic, **무료 등급**)로 전송됩니다.
- Google의 무료 등급 약관상 전송된 내용이 Google 서비스 개선에 쓰이거나 검토될 수 있습니다. 개인 정보가 담긴 사진은 올리지 마세요.
- 하루 사용 횟수는 팀 공용 카운터(Firestore `usage`)에 날짜별로 기록됩니다.
- 앱에서 AI로 만든 원두는 올린 사진 첫 장을 원두 사진으로 저장합니다(기기·본인 Drive, 웹에는 올라가지 않음). 링크만 넣었으면 앱이 그 판매 페이지에 직접 접속해 대표 상품 이미지를 받아 원두 사진으로 씁니다.

## 맥 앱 업데이트

맥 앱은 하루 한 번 https://beanmuwiki-bf8c7.web.app/mac/appcast.xml 을 확인하고, 새 버전은 GitHub Releases(BONHOOW/BeanMu_Wiki)에서 받습니다(Sparkle). 이 과정에서 개인 데이터는 보내지 않습니다.

## 토큰·삭제

- 로그인 토큰은 기기 Keychain에 저장되고 로그아웃하면 폐기됩니다.
- Drive 앱 데이터는 Google Drive → 설정 → **앱 관리**에서, 계정 권한은 https://myaccount.google.com/permissions 에서 지울 수 있습니다.
- 웹에 올린 원두는 원두 화면의 **이 원두 삭제**로 지웁니다. 회원 정보 삭제나 초대 해제는 관리자에게 요청하세요.

## 문의

GitHub 이슈: https://github.com/BONHOOW/BeanMu_Wiki/issues

---

## English summary

- Beans, brews, notes and photos live on device. Optional Google sign-in syncs a snapshot and photos to the user's own hidden Drive app-data folder (`drive.appdata`, `userinfo.email`).
- Invited users of the web app share beans/recipes (not photos), names, emails and Google profile photos with all other invited members via Google Firebase (Firestore). The admin can access this data in the Firebase console. No automated Firestore backups (free plan).
- "AI" features send product links, bag photos, notes, recipes and taste feedback to Google's Gemini API free tier, whose terms allow Google to use submitted content to improve its services.
- In the apps, an AI-created bean keeps the first uploaded photo as its bean photo (device and own Drive only); with a link only, the app fetches the shop page directly to use its product image (og:image).
- The Mac app checks an appcast once a day and downloads updates from GitHub Releases (Sparkle); no personal data is sent.

Contact: https://github.com/BONHOOW/BeanMu_Wiki/issues
