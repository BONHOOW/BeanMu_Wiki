// 가이드 — ChatGPT 프로젝트 설정(지침·파일)과 레시피 받기·올리기·보정 순서. 지침·프롬프트·예시는 저장소 원본을 그대로 씀.
import { useState } from 'react'
import { useTitle } from './App'
import instructions from '../../docs/ChatGPT_Project_Instructions.md?raw'
import promptUrl from '../../ChatGPT_Prompt.md?url'
import exampleUrl from '../../docs/import-example.json?url'

export function Guide() {
  useTitle('가이드')
  return (
    <section className="guide">
      <h2>레시피 만드는 법</h2>
      <p className="muted lead">두 가지 방법이 있습니다. 보통은 <b>AI로 바로 만들기</b>로 충분하고, 더 꼼꼼한 조사나 맛 보정이 필요하면 ChatGPT를 씁니다.</p>

      <div className="card step">
        <h3><span className="num">AI</span>AI로 바로 만들기<span className="pill">무료 · 설정 없음</span></h3>
        <ol className="steps-guide">
          <li><a href="#/">내 원두</a> › <b>AI로 만들기</b></li>
          <li><b>판매 페이지 링크</b>와 <b>봉투·상세페이지 사진</b>을 넣습니다. 둘 다 넣을수록 정확합니다.</li>
          <li>처음 한 번 오른쪽 위 계정 버튼(<a href="#/settings">설정</a>) › <b>내 장비</b>에서 내 드리퍼(최대 3개)와 그라인더를 고릅니다. 레시피 카드는 내 그라인더 값을 먼저 크게 보여 주고, AI로 만들기는 이 값으로 시작합니다. 요청마다 <b>이번 요청 장비</b>에서 바꿀 수 있고(저장 안 됨), 드리퍼마다 ICED·HOT 레시피가 하나씩, 분쇄도는 그 요청에서 고른 그라인더 값이 모두 적힙니다.</li>
          <li><b>레시피 만들기</b> → 보통 30초 안팎(붐비면 몇 분) 뒤 원두 이름·로스터리·배전도를 확인하고 <b>저장</b>. 만드는 동안 창을 닫고 다른 레시피를 봐도 되고, 오른쪽 아래에 진행률이 보입니다.</li>
          <li>내려 마셔 본 뒤 레시피 카드의 <b>✨ AI 맛 보정</b>에서 느낌(쓰다·시다·밋밋하다…)을 고르면 한두 가지만 고친 레시피가 나옵니다. 저장하면 그게 새 ★가 되고 이전 레시피는 카드 아래 <b>레시피 기록</b>에 1차·2차…로 남습니다. 기록을 눌러 보고 <b>이 레시피로 되돌리기</b>로 전 레시피를 다시 ★로 할 수 있습니다(새 버전도 지우지 않아 다시 돌아갈 수 있음).</li>
          <li>내려 마신 뒤 레시피 카드의 <b>기록하기</b>로 날짜·실제 시간·평점·맛 메모를 남기면 원두 화면 아래 <b>추출 기록</b>에 쌓입니다(앱과 같은 기록). 레시피와 다르게 내렸으면 기록 창의 <b>내린 레시피</b>를 펼쳐 고치세요. 마음에 드는 기록은 <b>★ 기준 레시피로</b> 올리면 카드의 레시피가 됩니다. 카드의 숫자 자체를 고치려면 <b>레시피 편집</b>을 누르세요. 추출 기록(평점·메모 포함)도 팀원이 볼 수 있습니다.</li>
          <li>팀원 원두도 <b>내 원두로 가져오기</b>로 내 목록에 복사할 수 있습니다(레시피만, 팀원 평점·기록은 빼고). 팀원 원두에서 AI 맛 보정을 하면 결과를 미리 보고, 마음에 들 때 내 원두로 가져갑니다 — 팀원 원두는 바뀌지 않습니다.</li>
          <li>내 원두 화면에서 <b>별점</b>과 <b>♡ 즐겨찾기</b>를 남길 수 있습니다. 목록은 <b>별점순</b>으로 정렬하고 분류의 <b>즐겨찾기</b>로 모아 봅니다. 팀원도 내 별점과 즐겨찾기를 볼 수 있습니다.</li>
        </ol>
        <p className="muted small">
          무료 AI라 웹 검색은 못 하고 넣어 준 링크·사진만 읽습니다(이름만으로는 조사 불가). 하루 500회가 팀 전체 합산이고(AI로 만들기 창에 남은 횟수 표시, 레시피가 만들어질 때만 차감) 매일 오후 5시(여름엔 4시)에 다시 채워집니다. 막히면 아래 ChatGPT 방법을 쓰세요.
          한국 판매 페이지는 배전도·산지가 <b>상세 이미지</b>에만 있는 경우가 많으니 그 부분을 캡처해 올리면 좋습니다.
        </p>
      </div>

      <h3 className="section">ChatGPT로 받기 — 더 꼼꼼한 조사·맛 보정</h3>
      <p className="muted small">
        원두를 알려 주면 ChatGPT가 웹에서 산지·가공·배전도를 조사해 레시피를 설계하고, 답변 맨 끝에 📦 JSON을 붙여 줍니다. 그 JSON을 <b>+ 가져오기 › ChatGPT</b>에 붙여넣습니다.
      </p>

      <Step n={1} title="ChatGPT 프로젝트 만들기" note="처음 한 번">
        <ol className="steps-guide">
          <li>ChatGPT 사이드바에서 <b>새 프로젝트</b>를 만듭니다. 이름은 "커피 레시피"처럼 아무거나.</li>
          <li>프로젝트 설정의 <b>지침</b> 칸에 아래 지침을 그대로 붙여넣습니다.</li>
          <li>프로젝트 <b>파일</b>에 아래 파일 두 개를 올립니다.</li>
        </ol>
        <Copyable label="프로젝트 지침" text={instructions} />
        <div className="files">
          <a className="button" href={promptUrl} download="ChatGPT_Prompt.md">⬇ ChatGPT_Prompt.md</a>
          <a className="button" href={exampleUrl} download="import-example.json">⬇ import-example.json</a>
        </div>
        <p className="muted small">
          <b>ChatGPT_Prompt.md</b>는 레시피 설계 규칙 전체(장비·분쇄도 환산·유속·푸어 구조·보정법·JSON 형식)라 지침 칸(8,000자)에 다 들어가지 않아 파일로 올립니다.
          <b> import-example.json</b>은 JSON 형식 예시입니다.
        </p>
        <PromptPreview />
      </Step>

      <Step n={2} title="원두 알려 주기">
        <p>프로젝트 안에서 <b>새 대화</b>를 열고 원두를 알려 주세요. 판매 페이지 링크나 원두 봉투 사진이 가장 정확합니다.</p>
        <div className="examples">
          <code>프릳츠 올드독 레시피</code>
          <code>(봉투 사진 첨부) 이 원두 레시피 짜줘</code>
          <code>(판매 링크) 아이스만, 350ml 텀블러</code>
        </div>
        <p className="muted small">따로 말하지 않으면 ICED·HOT × V60 · V60 NEO · NEO 스위치 <b>6개 레시피</b>가 나옵니다(ChatGPT는 장비 선택이 없어 다른 드리퍼는 대화에서 말해 주세요). 마실 양을 말하면 원두량을 맞춰 줍니다.</p>
      </Step>

      <Step n={3} title="빈위키에 올리기">
        <ol className="steps-guide">
          <li>답변 맨 끝 <b>📦 BeanWiki Import JSON</b> 코드블록의 복사 버튼을 누릅니다.</li>
          <li><a href="#/">내 원두</a> › <b>+ 가져오기</b> › ChatGPT 탭에 붙여넣고 가져오기.</li>
        </ol>
        <p className="muted small">이미 있는 이름의 원두면 원두 정보와 ★ 기준 레시피가 새것으로 바뀝니다(중복으로 쌓이지 않음).</p>
      </Step>

      <Step n={4} title="마셔 보고 보정하기">
        <p>같은 대화에 맛을 적어 보내세요. <b>어느 레시피인지</b>(아이스/핫, 드리퍼)와 실제 분쇄도·끝난 시간을 같이 쓰면 정확합니다.</p>
        <div className="examples">
          <code>아이스 V60, C3S 13클릭, 2:40에 끝남. 신맛이 날카롭고 단맛이 부족해</code>
          <code>핫 스위치 쓴맛이 남아</code>
        </div>
        <p className="muted small">그 레시피 하나만 고친 보정 레시피와 JSON이 다시 나옵니다. 3번처럼 가져오기에 붙여넣으면 그 레시피만 바뀝니다.</p>
      </Step>

      <div className="card">
        <h3 className="cardtitle">레시피 보는 법</h3>
        <dl className="glossary">
          <div><dt>분쇄도</dt><dd>
            그라인더 5대(타임모어 C3S · S5 PRO · 코만단테 C40 · 홀츠클로츠 E80 · 매버릭 1.0) 값을 함께 적습니다(AI로 만들기는 그 요청에서 고른 그라인더만). 같은 맛이 나게 환산한 값이라 <b>내 그라인더 값만</b> 보면 됩니다.
            한 눈금 = C3S 1클릭 · S5 PRO 0.4 · C40 1~2클릭 · E80 2 Step · 매버릭 5클릭.
          </dd></div>
          <div><dt>단계의 g</dt><dd>그 시각까지 부은 <b>누적</b> 무게예요. 저울에 보이는 숫자 그대로입니다.</dd></div>
          <div><dt>g/s</dt><dd>붓는 속도. 유속 표시가 있는 저울이면 그 숫자를 맞추고, 없으면 3~5 g/s ≈ 가는 물줄기, 5~7 g/s ≈ 보통, 8~10 g/s ≈ 굵은 물줄기로 보세요.</dd></div>
          <div><dt>★ 기준</dt><dd>서빙 × 드리퍼마다 지금 기준으로 쓰는 레시피. 보정하면 이게 바뀝니다.</dd></div>
          <div><dt>첫 레시피</dt><dd>최적값이 아니라 출발점입니다. 맛을 보고 한 번에 한 눈금씩 옮기세요.</dd></div>
        </dl>
      </div>

      <div className="card">
        <h3 className="cardtitle">장비가 다르면</h3>
        <p className="small" style={{ margin: 0 }}>
          프롬프트는 드리퍼 V60 02 · V60 NEO · NEO 스위치와 위 그라인더 5대 기준입니다. 다른 그라인더나 드리퍼를 쓰면
          대화 첫 메시지에 <code>내 장비: 바라짜 엔코어(평소 V60 16), 칼리타 웨이브</code>처럼 적어 주세요.
          드리퍼만 다르면 "칼리타로", "V60만"처럼 말하면 그 조합만 설계합니다.
        </p>
      </div>

      <div className="card">
        <h3 className="cardtitle">맥 앱 (선택)</h3>
        <p className="small" style={{ margin: '0 0 8px' }}>
          타이머·추출 기록·사진이 있는 맥 앱입니다. 같은 Google 계정으로 로그인하면 이 웹과 원두·레시피가 맞춰집니다. macOS 26 이상.
        </p>
        <ol className="small steps-guide" style={{ margin: '0 0 12px' }}>
          <li>아래에서 DMG를 받아 열고, BeanWiki를 <b>응용 프로그램</b> 폴더로 끌어 놓습니다(다운로드 폴더에서 바로 열면 자동 업데이트가 안 될 수 있음).</li>
          <li>처음 한 번은 "확인되지 않은 개발자" 경고가 뜹니다 → <b>시스템 설정 › 개인정보 보호 및 보안</b> 아래쪽의 <b>그래도 열기</b>.</li>
          <li>그 뒤로는 새 버전이 나오면 앱이 알려 주고 스스로 바꿉니다(메뉴 <b>BeanWiki › 업데이트 확인…</b>).</li>
        </ol>
        <a className="button" href="https://github.com/BONHOOW/BeanMu_Wiki/releases/latest/download/BeanMuWiki.dmg">맥 앱 받기 (DMG)</a>
      </div>
    </section>
  )
}

function Step({ n, title, note, children }: { n: number; title: string; note?: string; children: React.ReactNode }) {
  return (
    <div className="card step">
      <h3><span className="num">{n}</span>{title}{note && <span className="pill">{note}</span>}</h3>
      {children}
    </div>
  )
}

function Copyable({ label, text }: { label: string; text: string }) {
  const [copied, setCopied] = useState(false)
  const copy = async () => {
    try { await navigator.clipboard.writeText(text); setCopied(true); setTimeout(() => setCopied(false), 1500) } catch { /* 권한 없음 — 직접 선택해 복사 */ }
  }
  return (
    <div className="copyable">
      <div className="titlebar"><span className="small muted">{label}</span><button type="button" onClick={copy}>{copied ? '복사됨 ✓' : '복사'}</button></div>
      <pre>{text.trim()}</pre>
    </div>
  )
}

/** 프롬프트 전문은 펼칠 때만 받아 옴(53KB라 번들에 넣지 않음) */
function PromptPreview() {
  const [text, setText] = useState<string>()
  return (
    <details className="preview" onToggle={(e) => {
      if ((e.target as HTMLDetailsElement).open && text === undefined) fetch(promptUrl).then((r) => r.text()).then(setText, () => setText('불러오지 못했습니다'))
    }}>
      <summary>프롬프트 전문 미리 보기</summary>
      <pre>{text ?? '불러오는 중…'}</pre>
    </details>
  )
}
