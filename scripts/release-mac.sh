#!/bin/zsh
# 맥 앱 업데이트 배포 — ./scripts/release-mac.sh 0.9.6 "이번 버전에서 바뀐 것"
# 버전 올림 → 인증서 OCSP 확인 → Release 빌드(유니버설) → DMG → Sparkle 서명 → appcast → 커밋·푸시 → GitHub Release에 DMG → 웹 배포.
# 팀원 앱은 하루 한 번(또는 메뉴 '업데이트 확인…') web.app/mac/appcast.xml을 보고 새 DMG를 받아 스스로 교체한다.
# DMG는 GitHub Releases(공개 저장소 BONHOOW/BeanMu_Wiki)에 — Firebase 무료 요금제는 실행 파일(.dmg) 업로드를 거부한다(2026-12-03 실측).
# 처음 설치 링크는 늘 같은 주소: https://github.com/BONHOOW/BeanMu_Wiki/releases/latest/download/BeanMuWiki.dmg
# gh 기본 계정이 회사 계정이라 개인 계정(BONHOOW) 토큰을 명시해 쓴다.
set -euo pipefail
VERSION=${1:?버전을 주세요 (예: 0.9.6)}
NOTES=${2:-}
ROOT=${0:A:h:h}; cd $ROOT
CERT=BE8B7FA2EED628C5B18B92FFF157B84E2A0D439C            # Apple Development (gkh30878) — 새로 만들지 않는다
WORK=${TMPDIR:-/tmp}/beanmuwiki-release; mkdir -p $WORK
MAC=$ROOT/web/public/mac; mkdir -p $MAC
REPO=BONHOOW/BeanMu_Wiki
PBX=BeanMuWiki.xcodeproj/project.pbxproj

# 0. 개인 계정인지 (회사 계정에 영향 금지)
[[ "$(git config --local user.email)" == gkh30878@gmail.com ]] || { echo "git 계정이 개인 계정이 아님 — 중단"; exit 1; }
(cd web && npx firebase login:list 2>/dev/null | grep -q "gkh30878@gmail.com") || { echo "Firebase 로그인이 개인 계정이 아님 — 중단"; exit 1; }
export GH_TOKEN=$(gh auth token --user BONHOOW 2>/dev/null)
[[ "$(gh api user -q .login)" == BONHOOW ]] || { echo "GitHub 개인 계정(BONHOOW) 토큰이 없음 — 중단"; exit 1; }

# 1. 서명 인증서 OCSP — good이 아니면 멈춤(새 인증서를 만들지 않음)
security find-certificate -a -Z -p -c "Apple Development" > $WORK/all.pem
awk -v h=$CERT '/SHA-1 hash:/{keep=($3==h)} keep&&/BEGIN CERT/{p=1} p{print} p&&/END CERT/{p=0;keep=0}' $WORK/all.pem > $WORK/dev.pem
security find-certificate -a -p -c "Apple Worldwide Developer Relations Certification Authority" /Library/Keychains/System.keychain ~/Library/Keychains/login.keychain-db > $WORK/wwdr.pem
W=$WORK awk 'BEGIN{n=0} /BEGIN CERT/{n++} {print > (ENVIRON["W"] "/wwdr-" n ".pem")}' $WORK/wwdr.pem
G3=$(for f in $WORK/wwdr-*.pem; do openssl x509 -noout -subject -in $f 2>/dev/null | grep -q G3 && echo $f && break; done)
openssl ocsp -issuer $G3 -cert $WORK/dev.pem -url http://ocsp.apple.com/ocsp03-wwdrg304 -no_nonce -noverify 2>/dev/null | grep -q "dev.pem: good" \
  || { echo "인증서 OCSP가 good이 아님 — 멈춤(새로 만들지 말 것)"; exit 1; }

# 2. 버전: 표시 버전 = 인자, 빌드 번호(Sparkle이 비교) = +1. 같은 버전을 다시 돌리면(중간 실패) 빌드 번호 그대로
CUR=$(grep -m1 -o 'CURRENT_PROJECT_VERSION = [0-9]*' $PBX | grep -o '[0-9]*$')
[[ "$(grep -m1 -o 'MARKETING_VERSION = [0-9.]*' $PBX | grep -o '[0-9.]*$')" == $VERSION ]] && BUILD=$CUR || BUILD=$(( CUR + 1 ))
sed -i '' -e "s/MARKETING_VERSION = [0-9.]*;/MARKETING_VERSION = $VERSION;/g" -e "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $BUILD;/g" $PBX
echo "버전 $VERSION ($BUILD)"

# 3. Release 빌드 — 인텔·애플 실리콘 둘 다(generic)
xcodebuild build -scheme BeanMuWiki -configuration Release -destination 'generic/platform=macOS' -derivedDataPath $WORK/dd \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=$CERT PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO -quiet
APP=$WORK/dd/Build/Products/Release/BeanMuWiki.app
# Sparkle 안의 XPC 서비스·도우미는 xcodebuild build로는 ad-hoc 서명으로 남는다(Archive·Export만 다시 서명) →
# Sparkle 문서 'custom workflow' 순서대로 같은 인증서로 다시 서명하고, 바뀐 프레임워크를 품은 앱도 권한 그대로 다시 서명
SP=$APP/Contents/Frameworks/Sparkle.framework/Versions/B
codesign -f -s $CERT -o runtime $SP/XPCServices/Installer.xpc
codesign -f -s $CERT -o runtime --preserve-metadata=entitlements $SP/XPCServices/Downloader.xpc
codesign -f -s $CERT -o runtime $SP/Autoupdate
codesign -f -s $CERT -o runtime $SP/Updater.app
codesign -f -s $CERT -o runtime $APP/Contents/Frameworks/Sparkle.framework
codesign -f -s $CERT -o runtime --preserve-metadata=entitlements,requirements,flags $APP
codesign --verify --deep --strict $APP
# 디버그 권한(get-task-allow)이 남으면 다른 프로세스가 앱 메모리(토큰)를 읽을 수 있음 — 0.9.7까지 들어가 있었음(2026-12-03 보안 점검)
if codesign -d --entitlements :- $APP 2>/dev/null | grep -q "get-task-allow"; then echo "배포 앱에 get-task-allow가 있음 — 중단"; exit 1; fi

# 4. DMG (앱 + 응용 프로그램 바로가기). 지난 버전 DMG는 지우고 최신 하나만
rm -rf $WORK/dmg && mkdir $WORK/dmg && ditto $APP $WORK/dmg/BeanMuWiki.app && ln -s /Applications $WORK/dmg/Applications
DMG=$WORK/BeanWiki-$VERSION.dmg
hdiutil create -volname "BeanWiki $VERSION" -srcfolder $WORK/dmg -ov -format UDZO -quiet $DMG
cp $DMG $WORK/BeanWiki.dmg && cp $DMG $WORK/BeanMuWiki.dmg

# 5. Sparkle 서명(EdDSA, 개인 키는 로그인 키체인) → sparkle:edSignature="…" length="…"
SIG=$($WORK/dd/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update $DMG)

# 6. appcast — 최신 항목 하나
cat > $MAC/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BeanWiki</title>
    <item>
      <title>버전 $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<p>${NOTES:-버전 $VERSION}</p>]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/BeanWiki-$VERSION.dmg" $SIG type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML

# 7. 버전·appcast 커밋 → 푸시 → 그 커밋에 GitHub Release(DMG 세 개: 버전 이름 = Sparkle용, BeanWiki.dmg·BeanMuWiki.dmg = 처음 설치용 고정 링크 — 옛 이름 링크도 살려 둠)
git add $PBX web/public/mac/appcast.xml
git commit -q -m "맥 앱 $VERSION ($BUILD) 배포 — ${NOTES:-업데이트}" && git push -q
gh release create v$VERSION $DMG $WORK/BeanWiki.dmg $WORK/BeanMuWiki.dmg --repo $REPO --target "$(git rev-parse HEAD)" --title "BeanWiki $VERSION" \
  --notes "${NOTES:-버전 $VERSION}

처음 설치: BeanWiki.dmg를 받아 열고 BeanWiki를 응용 프로그램 폴더로 끌어 놓은 뒤 실행하세요. 처음 한 번은 시스템 설정 › 개인정보 보호 및 보안 › '그래도 열기'가 필요합니다(macOS 26 이상). 그 뒤로는 앱이 스스로 업데이트합니다."

# 8. 웹 배포(appcast.xml 포함) — 이게 올라가야 설치된 앱들이 새 버전을 본다
(cd web && npm run build && npx firebase deploy --only hosting --project beanmuwiki-bf8c7 && npx firebase hosting:clone beanmuwiki-bf8c7:live beanwiki:live --project beanmuwiki-bf8c7)
echo "배포 완료: $VERSION ($BUILD)"
