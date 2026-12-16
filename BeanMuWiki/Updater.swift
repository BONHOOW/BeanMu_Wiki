#if os(macOS)
import SwiftUI
import Combine
import Sparkle

/// 맥 앱 자동 업데이트(Sparkle 2). 피드는 웹 사이트의 /mac/appcast.xml(Info.plist SUFeedURL), 업데이트 파일은 EdDSA 서명(SUPublicEDKey)이 맞아야 설치된다.
/// 하루 한 번 자동 확인(SUEnableAutomaticChecks) + 앱 메뉴 '업데이트 확인…'. 샌드박스라 설치는 Sparkle 설치 도우미(SUEnableInstallerLauncherService + entitlement mach-lookup -spks·-spki).
/// 올리는 법: scripts/release-mac.sh. 앱 진입 코드가 self를 붙잡지 않게 전역 하나로 둔다(BeanMuWikiApp 주의 참고)
enum AppUpdater {
    static let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
}

/// 앱 메뉴·설정 창 — 확인 중엔 비활성 (Sparkle 문서 SwiftUI 예제)
struct CheckForUpdatesView: View {
    @StateObject private var model = CheckForUpdatesModel(updater: AppUpdater.controller.updater)

    var body: some View {
        Button("업데이트 확인…", systemImage: "arrow.down.circle") { AppUpdater.controller.updater.checkForUpdates() }
            .disabled(!model.canCheckForUpdates)
    }
}

final class CheckForUpdatesModel: ObservableObject {
    @Published var canCheckForUpdates = false
    init(updater: SPUUpdater) { updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates) }
}
#endif
