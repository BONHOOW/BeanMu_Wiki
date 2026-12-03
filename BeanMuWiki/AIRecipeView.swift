import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

extension View {
    /// AI로 만들기 시트 + 진행 표시(오른쪽 아래). 앱 루트에 한 번만 붙인다
    func aiRecipeHost() -> some View {
        @Bindable var job = AIJob.shared
        return sheet(isPresented: $job.open) { AIRecipeSheet() }
            .overlay(alignment: .bottomTrailing) {
                AIPill()
                    #if os(iOS)
                    .padding(.bottom, 56)   // 탭 막대 위
                    #endif
            }
    }
}

/// 판매 페이지 링크·사진 → AI 레시피 6개 → 미리 보고 저장 (웹 'AI로 만들기' 창과 같은 흐름)
struct AIRecipeSheet: View {
    @Environment(\.syncEngine) private var engine
    @Environment(\.modelContext) private var context
    @Query private var beans: [Bean]
    @Bindable private var job = AIJob.shared
    @State private var picked: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var choosingFiles = false

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle("AI로 만들기")
                #if os(iOS)
                .toolbarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { close() } } }
        }
        .formSheet()
        .task {
            await job.refreshUsage(engine?.auth)
            await job.loadEquipment(engine?.auth)
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items { if let d = try? await item.loadTransferable(type: Data.self) { add([d]) } }
                picked = []
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $camera) { CameraPicker { add([$0]) }.ignoresSafeArea() }
        #endif
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            add((try? result.get())?.compactMap { url in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            } ?? [])
        }
    }

    @ViewBuilder private var content: some View {
        switch job.phase {
        case .draft(let imp, let model, let pageRead): draft(imp, model: model, pageRead: pageRead)
        case .running(let started, let chars):
            Section {
                AIProgress(started: started, chars: chars)
            } footer: {
                #if os(iOS)
                Text("보통 30초 안팎, AI가 붐비면 몇 분 걸립니다. **창을 닫고 다른 원두를 봐도 계속 만들고**, 아래에 진행 상황이 보입니다. 다른 앱으로 가거나 화면을 잠그면 끊기니 빈무위키 안에 있어 주세요.")
                #else
                Text("보통 30초 안팎, AI가 붐비면 몇 분 걸립니다. **창을 닫고 다른 원두를 봐도 계속 만들고**, 오른쪽 아래에 진행 상황이 보입니다. 앱만 종료하지 마세요.")
                #endif
            }
        default: form
        }
    }

    @ViewBuilder private var form: some View {
        Section {
            TextField("판매 페이지 링크 (https://…)", text: $job.url).urlField()
            if !job.photos.isEmpty { thumbnails }
            HStack {
                #if os(iOS)
                PhotosPicker(selection: $picked, maxSelectionCount: max(1, 6 - job.photos.count), matching: .images) {
                    Label("사진", systemImage: "photo.on.rectangle")
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("카메라", systemImage: "camera") { camera = true }
                }
                #else
                Button("파일…", systemImage: "folder") { choosingFiles = true }
                #endif
                Button("붙여넣기", systemImage: "doc.on.clipboard") { add(pasteboardImages) }
            }
            .buttonStyle(.bordered)   // Form 한 줄에 버튼이 여럿이면 각자 눌리게
            .disabled(job.photos.count >= 6)
            TextField("요청 (선택) — 예: 아이스만", text: $job.note)
        } footer: {
            Text("판매 페이지 링크나 원두 봉투·상세페이지 사진(최대 6장)을 넣으면 AI가 원두를 조사해 **내 장비**의 드리퍼마다 ICED·HOT 레시피를 만듭니다. **둘 다 넣으면 가장 정확합니다.**")
        }
        Section { equipment }
        Section {
            Button("레시피 만들기", systemImage: "sparkles") { if let auth = engine?.auth { job.start(auth) } }
                .disabled(job.url.trimmingCharacters(in: .whitespaces).isEmpty && job.photos.isEmpty || (job.left ?? 0) == 0 || job.usageError != nil || job.equipment == nil)
        } footer: {
            VStack(alignment: .leading, spacing: Theme.s8) {
                usageLine
                if case .failed(let message) = job.phase { Text("실패했습니다: \(message)").foregroundStyle(.red) }
            }
        }
    }

    /// 내 장비 — 웹 AI 창과 같은 값(계정에 저장)·같은 규칙. 펼쳐서 칩으로 고름
    @ViewBuilder private var equipment: some View {
        if let e = job.equipment {
            DisclosureGroup {
                EquipmentChips(title: "드리퍼", hint: "\(e.drippers.count)/\(AIRecipe.maxDrippers) · 드리퍼마다 ICED·HOT 1개씩",
                               all: AIRecipe.drippers, selected: e.drippers, max: AIRecipe.maxDrippers) {
                    job.setEquipment(.init(drippers: $0, grinders: e.grinders), engine?.auth)
                }
                EquipmentChips(title: "그라인더", hint: "레시피에 고른 것만 적힘", all: AIRecipe.grinders, selected: e.grinders, max: AIRecipe.grinders.count) {
                    job.setEquipment(.init(drippers: e.drippers, grinders: $0), engine?.auth)
                }
            } label: {
                HStack {
                    Text("내 장비")
                    Spacer()
                    Text("\(e.drippers.joined(separator: " · ")) · 그라인더 \(e.grinders.count)대").foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .accessibilityIdentifier("equipment")
        } else {
            HStack(spacing: Theme.s8) {
                ProgressView().controlSize(.small)
                Text("내 장비 불러오는 중…").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var usageLine: some View {
        if let error = job.usageError {
            Text(error).foregroundStyle(.red)
        } else if let left = job.left {
            if left == 0 {
                Text("**오늘 횟수를 다 썼습니다.** \(AIRecipe.resetText)에 다시 채워집니다. 그동안은 ChatGPT로 만들어 가져오기 해 주세요.")
            } else {
                Text("오늘 남은 횟수 **\(left)** / \(AIRecipe.daily) · 팀 공용, 레시피가 만들어질 때 1회 차감 · 매일 \(AIRecipe.resetText) 초기화")
            }
        } else {
            Text("남은 횟수 확인 중…")
        }
    }

    private var thumbnails: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(job.photos.indices, id: \.self) { i in
                    (Image(data: job.photos[i]) ?? Image(systemName: "photo"))
                        .resizable().scaledToFill().frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 8))
                        .overlay(alignment: .topTrailing) {
                            Button("사진 \(i + 1) 빼기", systemImage: "xmark.circle.fill") { job.photos.remove(at: i) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.white, .black.opacity(0.6))
                        }
                }
            }
        }
    }

    @ViewBuilder private func draft(_ imp: BeanImport, model: String, pageRead: Bool?) -> some View {
        let b = imp.bean
        Section {
            VStack(alignment: .leading, spacing: Theme.s4) {
                Text(b.name).font(.headline) + Text(b.blend == true ? "  블렌드" : "").font(.caption).foregroundStyle(.secondary)
                Text([b.roaster, b.country, b.process, b.roastLevel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let notes = b.cupNotes, !notes.isEmpty { Text(notes.joined(separator: ", ")).font(.subheadline) }
                Text("레시피 \(imp.brews?.count ?? 0)개 · \(model)").font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            VStack(alignment: .leading, spacing: Theme.s8) {
                if pageRead == false {
                    Text("판매 페이지를 읽지 못해 사진·이름으로만 조사했습니다. 정보가 틀리면 상세페이지 캡처를 올려 다시 만들어 주세요.").foregroundStyle(.red)
                } else if (b.country ?? "").isEmpty || b.country?.contains("(추정)") == true || b.memo?.contains("페이지 글에 원두 정보가 없어") == true {
                    // 링크만 넣은 이미지 전용 페이지(2026-11-27 평가): Flash-Lite는 산지·노트를 지어내고 ai-rules의 표시도 거의 안 남김 → 산지가 비었거나 (추정)이면 경고
                    Text("산지를 판매 페이지·사진에서 찾지 못해 원두 이름으로 추정했습니다. 산지·컵노트·배전도가 틀릴 수 있으니 상세페이지 캡처나 봉투 사진을 함께 넣어 다시 만들어 주세요.").foregroundStyle(.red)
                }
                Text("원두 이름·로스터리·배전도가 맞는지 확인하고 저장하세요. 같은 이름 원두가 있으면 정보를 새로 고치고, 아직 마셔 보지 않은(평점 없는) ★ 레시피는 새 레시피로 바뀝니다.")
            }
        }
        Section {
            Button("저장", systemImage: "square.and.arrow.down") { _ = job.save(into: context, existing: beans) }
            Button("다시 만들기", systemImage: "arrow.counterclockwise") { job.phase = .idle }
        }
    }

    private func add(_ images: [Data]) {
        job.photos = Array((job.photos + images).prefix(6))
    }

    private func close() {
        if case .failed = job.phase { job.phase = .idle }
        job.open = false
    }
}

/// 장비 칩 — 웹 AI 창 '내 장비'와 같은 규칙: 마지막 하나는 못 끄고, max개를 고르면 나머지는 흐리게. 고른 칩은 옅은 초록 + ✓
private struct EquipmentChips: View {
    let title: String, hint: String, all: [String], selected: [String], max: Int
    let onChange: ([String]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s8) {
            HStack(spacing: 6) {
                Text(title).bold()
                Text(hint).foregroundStyle(.secondary)
            }
            .font(.caption)
            FlowLayout(spacing: 8) {
                ForEach(all, id: \.self) { x in
                    let on = selected.contains(x)
                    Button { onChange(all.filter { $0 == x ? !on : selected.contains($0) }) } label: {
                        Text(on ? "✓ \(x)" : x).font(.subheadline.weight(on ? .semibold : .regular))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(on ? Color.brand.opacity(0.14) : Color.clear, in: .capsule)
                            .overlay(Capsule().strokeBorder(on ? Color.brand.opacity(0.55) : Color.hairline))
                            .foregroundStyle(on ? Color.brand : Color.ink)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(on ? selected.count == 1 : selected.count >= max)
                    .opacity(!on && selected.count >= max ? 0.4 : 1)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, Theme.s4)
    }
}

/// 진행 상황: 첫 글자 전엔 조사·설계 중, 글이 나오면 받은 글자 수 기준 %
struct AIProgress: View {
    let started: Date
    let chars: Int

    var body: some View {
        TimelineView(.periodic(from: started, by: 1)) { ctx in
            let sec = max(0, Int(ctx.date.timeIntervalSince(started)))
            let pct = min(99, chars * 100 / AIJob.shared.expectedChars)
            VStack(alignment: .leading, spacing: Theme.s8) {
                HStack(spacing: Theme.s8) {
                    if chars == 0 { ProgressView().controlSize(.small) }
                    Text(chars > 0 ? "레시피 쓰는 중 \(pct)% · \(sec)초" : "원두 조사·설계 중 · \(sec)초").font(.subheadline).monospacedDigit()
                }
                if chars > 0 { ProgressView(value: Double(pct), total: 100) }
            }
        }
    }
}

/// 시트를 닫아도 보이는 진행 표시. 누르면 시트를 다시 연다. 완성·실패 뒤엔 ✕로 치움(완성본은 버릴지 확인)
struct AIPill: View {
    @State private var confirmDiscard = false
    private var job: AIJob { .shared }

    var body: some View {
        if !job.open, let tint {
            HStack(spacing: Theme.s8) {
                Button { job.open = true } label: { label.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                    .buttonStyle(.plain)
                if !job.isRunning {
                    Button("닫기", systemImage: "xmark") {
                        if case .draft = job.phase { confirmDiscard = true } else { job.phase = .idle }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .padding(Theme.s12)
            .frame(width: 300)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint, lineWidth: 1))
            .padding()
            .confirmationDialog("저장하지 않은 레시피를 버릴까요?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("버리기", role: .destructive) { job.reset() }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var tint: Color? {
        switch job.phase {
        case .idle: nil
        case .running: .secondary.opacity(0.4)
        case .draft: .green
        case .failed: .red
        }
    }

    @ViewBuilder private var label: some View {
        switch job.phase {
        case .running(let started, let chars): AIProgress(started: started, chars: chars)
        case .draft(let imp, _, _):
            VStack(alignment: .leading) {
                Text("레시피 완성").font(.subheadline.bold())
                Text("\(imp.bean.name) · 눌러서 저장").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        case .failed:
            VStack(alignment: .leading) {
                Text("레시피를 만들지 못했습니다").font(.subheadline.bold())
                Text("눌러서 보기").font(.caption).foregroundStyle(.secondary)
            }
        case .idle: EmptyView()
        }
    }
}

#if os(iOS)
/// 봉투를 바로 찍어 올리기
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_: UIImagePickerController, context _: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) { parent.onImage(data) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}
#endif
