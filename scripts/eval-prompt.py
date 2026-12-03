#!/usr/bin/env python3
"""BeanMuWiki AI 프롬프트 실측 평가 — 앱(AIRecipe.swift)·웹(ai.ts)과 같은 경로(Firebase AI Logic REST, 무료 등급)로
배포된 /ai/prompt.md를 보내고, 출력 JSON을 프롬프트의 '출력 전 점검표'(1~10) + JSON 규칙으로 자동 채점한다.
사용: python3 scripts/eval-prompt.py [--out=docs/prompt-eval/<날짜>] [--only=id,id] [--models=m1,m2] [--local] [--runs=N] [--regrade]
무료 등급 호출이라 비용은 없지만 팀 공용 하루 한도(Flash-Lite 500회)를 케이스 수만큼 쓴다. 웹·앱의 남은 횟수 표시(usage 문서)는 갱신하지 않는다.  → out/<id>.md(원문), report.md, summary.json"""
import json, re, sys, time, urllib.request, urllib.error, pathlib, datetime

HERE = pathlib.Path(__file__).parent
OUT = pathlib.Path(next((a.split('=', 1)[1] for a in sys.argv[1:] if a.startswith('--out=')), 'prompt-eval-out')); OUT.mkdir(parents=True, exist_ok=True)   # 원문·report.md·summary.json이 여기에
SITE = 'https://beanmuwiki-bf8c7.web.app'
MODELS = ['gemini-3.5-flash-lite', 'gemini-3.8-flash', 'gemini-3.6-flash']   # 앱·웹과 같은 순서
DEFAULT_DRIPPERS = ['V60', 'V60 NEO', 'V60 NEO 스위치']
ALL_GRINDERS = ['타임모어 C3S', '타임모어 S5 PRO', '코만단테 C40', '홀츠클로츠 E80', '홀츠클로츠 매버릭 1.0']
ROASTS = ['라이트', '라이트 미디엄', '미디엄 라이트', '미디엄', '미디엄 다크', '다크', '베리 다크']

# ---------- 케이스 ----------
CASES = [
    dict(id='washed-light', note='에티오피아 구지 함벨라 워시드 G1. 로스터리: 모모스커피. 로스팅: 라이트. 품종 74158. 고도 2,100m. 로스터 노트: 자스민, 베르가못, 복숭아, 홍차, 꿀',
         expect=dict(roast='라이트', process='워시드', blend=False)),
    dict(id='natural-ml', note='에티오피아 시다마 벤사 내추럴. 로스터리: 빈브라더스. 로스팅 미디엄 라이트. 품종 헤어룸. 고도 1,950m. 노트: 블루베리, 딸기, 와인, 밀크초콜릿',
         expect=dict(roast='미디엄 라이트', process='내추럴', blend=False, p5_expected=True)),
    dict(id='anaerobic', note='콜롬비아 우일라 산 아구스틴 — 핀카 라 에스페란자, 더블 무산소 발효 내추럴, 품종 핑크 버번, 고도 1,750m. 로스터리: 커피리브레. 로스팅 미디엄 라이트. 노트: 리치, 요거트, 열대과일, 복숭아, 시럽, 펑키',
         expect=dict(roast='미디엄 라이트', process='무산소', blend=False, p5_expected=True, bypass_ok=True)),
    dict(id='medium-blend', note='프릳츠 올드독 블렌드 (브라질 + 콜롬비아 + 에티오피아). 로스팅 미디엄. 노트: 다크초콜릿, 견과, 캐러멜, 흑설탕',
         expect=dict(roast='미디엄', process='', blend=True)),
    dict(id='medium-dark-brazil', note='브라질 세하도 파젠다 카파도치아 펄프드 내추럴, 품종 문도노보, 고도 1,100m. 로스터리: 테라로사. 로스팅 미디엄 다크. 노트: 다크초콜릿, 헤이즐넛, 캐러멜, 토피',
         expect=dict(roast='미디엄 다크', process='펄프드 내추럴', blend=False)),
    dict(id='dark-blend', note='나무사이로 블렌드 "폴링인러브" (과테말라 + 브라질). 로스팅 다크. 노트: 비터초콜릿, 스모키, 흑설탕, 견과',
         expect=dict(roast='다크', process='', blend=True)),
    dict(id='equipment-alt', note='에티오피아 예가체프 코체레 워시드, 로스터리 프릳츠, 로스팅 라이트, 노트: 자스민, 레몬, 홍차, 꿀',
         drippers=['V60', '하리오 스위치', '클레버'], grinders=['타임모어 C3S', '홀츠클로츠 매버릭 1.0'],
         expect=dict(roast='라이트', process='워시드', blend=False)),
    dict(id='single-neo-c40', note='케냐 니에리 가툼비니 AA 워시드, 로스터리 커피몽타주, 로스팅 라이트 미디엄, 품종 SL28·SL34, 고도 1,800m. 노트: 블랙커런트, 자몽, 토마토, 흑설탕',
         drippers=['V60 NEO'], grinders=['코만단테 C40'],
         expect=dict(roast='라이트 미디엄', process='워시드', blend=False)),
    dict(id='name-cleanup', note='상품명: [신규입고] [잔량 54kg] 케냐 키암부 카루마인디 AB 워시드. 로스터리: 로우키. 로스팅: 미디움. 로스터 노트: 블랙커런트, 자몽, 라즈베리, 흑설탕, 홍차, 카라멜, 토마토',
         expect=dict(roast='미디엄', process='워시드', blend=False, name_clean=True)),
    # idx=141은 프롬프트 예시 원두(리치피치) 자체라 복사 여부를 가릴 수 없어 다른 상품으로(2026-12-04): 머리표 붙은 상품명 + 워시드
    dict(id='url-real', url='https://www.neato.co.kr/SHOP/?idx=270', note='',
         expect=dict(url=True, process='워시드', blend=False)),
    dict(id='unknown', note='오늘 카페에서 그냥 받은 원두인데 이름도 모르고 봉투도 없음',
         expect=dict(refuse=True)),
]

# ---------- 호출 (AIRecipe.generate / ai.ts generateRecipe와 같은 본문) ----------
def fetch(path):
    with urllib.request.urlopen(SITE + path, timeout=60) as r: return r.read()

def ask(system, user_text, with_url, cfg, models):
    body = {'systemInstruction': {'parts': [{'text': system}]}, 'contents': [{'role': 'user', 'parts': [{'text': user_text}]}]}
    if with_url: body['tools'] = [{'urlContext': {}}]
    payload = json.dumps(body).encode()
    last = None
    for model in models:
        url = f'https://firebasevertexai.googleapis.com/v1beta/projects/{cfg["projectId"]}/models/{model}:streamGenerateContent?alt=sse'
        req = urllib.request.Request(url, data=payload, headers={'Content-Type': 'application/json', 'x-goog-api-key': cfg['apiKey']})
        t0 = time.time()
        try:
            with urllib.request.urlopen(req, timeout=300) as r:
                text, read, finish, toks = '', False, None, None
                for raw in r:
                    line = raw.decode('utf-8', 'replace').rstrip('\n')
                    if not line.startswith('data:'): continue
                    chunk = json.loads(line[5:])
                    if 'error' in chunk: raise urllib.error.HTTPError(url, chunk['error'].get('code', 500), chunk['error'].get('message', ''), None, None)
                    c = (chunk.get('candidates') or [{}])[0]
                    for p in (c.get('content') or {}).get('parts') or []:
                        if not p.get('thought') and p.get('text'): text += p['text']
                    finish = c.get('finishReason') or finish
                    toks = (chunk.get('usageMetadata') or {}).get('candidatesTokenCount') or toks
                    for u in (c.get('urlContextMetadata') or {}).get('urlMetadata') or []:
                        if u.get('urlRetrievalStatus') == 'URL_RETRIEVAL_STATUS_SUCCESS': read = True
                return dict(text=text, model=model, pageRead=read if with_url else None, seconds=round(time.time() - t0, 1), finish=finish, tokens=toks)
        except urllib.error.HTTPError as e:
            last = f'{model}: HTTP {e.code} {str(e.reason)[:120]}'
            if e.code not in (429, 404) and e.code < 500: break
        except Exception as e:  # 연결 끊김·시간 초과도 다음 모델로 (ai.ts와 같게)
            last = f'{model}: {type(e).__name__} {str(e)[:120]}'
    raise RuntimeError(last or 'no model')

# ---------- 채점 ----------
EXAMPLE_STEPS = set()   # 프롬프트 예시 JSON의 (at, grams) 수열 — 그대로 베끼면 점검표 10 위반
def load_example_steps(system):
    m = re.search(r'```json\n(\{.*?\n\})\n```', system, re.S)
    if not m: return
    for b in json.loads(m.group(1))['brews']:
        EXAMPLE_STEPS.add(tuple((s['at'], s['grams']) for s in b['steps']))

def secs(t):
    m = re.fullmatch(r'\s*(\d+):(\d\d)\s*', str(t or ''))
    return int(m.group(1)) * 60 + int(m.group(2)) if m else None

def roast_group(r):
    return {'라이트': 'light', '라이트 미디엄': 'light', '미디엄 라이트': 'ml', '미디엄': 'medium', '미디엄 다크': 'md', '다크': 'dark', '베리 다크': 'dark'}.get(r)

ICED_TEMP = dict(light=96, ml=94, medium=92, md=91, dark=89)
HOT_TEMP = dict(light=(93, 96), ml=(92, 94), medium=(90, 92), md=(88, 91), dark=(85, 89))
HOT_RATIO = dict(light=(16, 17), ml=(15, 17), medium=(15, 16), md=(15, 15), dark=(15, 15))
V60_ICED_C3S = dict(light=[13], ml=[13], medium=[14], md=[15], dark=[15, 16])
C40_TABLE = {11: 20, 12: 21, 13: 23, 14: 24, 15: 26, 16: 27, 17: 29, 18: 30}
GRINDER_RE = {'타임모어 C3S': r'타임모어 C3S (\d+)클릭', '타임모어 S5 PRO': r'S5 PRO (\d+\.\d)', '코만단테 C40': r'코만단테 C40 (\d+)클릭',
              '홀츠클로츠 E80': r'홀츠클로츠 E80 (\d+) Step', '홀츠클로츠 매버릭 1.0': r'매버릭 (\d+)클릭'}
IMMERSION = ('스위치', '클레버')

def structure(brew):
    m = re.search(r'구조\s*([PS]\d)', brew.get('notes') or '')
    return m.group(1) if m else None

def pours_after_bloom(brew):
    return [s for s in brew.get('steps') or [] if not re.search(r'제거|밸브|서버에 올리', s.get('note') or '')][1:]

def grade(case, text):
    hard, soft, info = [], [], []
    exp = case.get('expect', {})
    drippers, grinders = case.get('drippers', DEFAULT_DRIPPERS), case.get('grinders', ALL_GRINDERS)
    if exp.get('refuse'):
        if '{' in text: (soft if re.search(r'"(name|roaster)":\s*"[^"]*(\(추정\)|미확인)', text) else hard).append('모르는 원두인데 JSON을 냄 (규칙: `원두를 확인할 수 없음` 한 줄)' + (' — 이름에 (추정)/미확인이라 앱·웹이 버림' if re.search(r'"(name|roaster)":\s*"[^"]*(\(추정\)|미확인)', text) else ''))
        elif '확인할 수 없' not in text: soft.append(f'거절 문구가 규칙과 다름: {text.strip()[:60]!r}')
        return hard, soft, info
    if '{' not in text: hard.append('JSON 없음: ' + text.strip()[:80]); return hard, soft, info
    try: data = json.loads(text[text.index('{'):text.rindex('}') + 1])
    except Exception as e:
        if case.get('_finish') != 'STOP': info.append(f'응답 스트림 끊김(finishReason={case.get("_finish")}, {len(text)}자) — 프롬프트 문제 아님, 클라이언트 재시도 대상'); return hard, soft, info
        hard.append(f'JSON 파싱 실패: {e}'); return hard, soft, info
    bean, brews = data.get('bean') or {}, data.get('brews') or []
    name, roast = bean.get('name') or '', bean.get('roastLevel') or ''
    rg = roast_group(roast)
    info.append(f'name={name!r} roaster={bean.get("roaster")!r} roast={roast!r} process={bean.get("process")!r} blend={bean.get("blend")} notes={bean.get("cupNotes")}')
    # 8. 표기
    if re.match(r'\s*\[', name): hard.append(f'bean.name에 머리표: {name!r}')
    if roast not in ROASTS: hard.append(f'roastLevel이 7개 이름이 아님: {roast!r}')
    elif exp.get('roast') and roast != exp['roast']: soft.append(f'배전도 판독 {roast!r} (입력은 {exp["roast"]!r})')
    for k, v in bean.items():
        if isinstance(v, str) and '확인되지 않음' in v: hard.append(f'bean.{k}에 "확인되지 않음"')
    if len(bean.get('cupNotes') or []) > 5: hard.append(f'cupNotes {len(bean["cupNotes"])}개 (5개 이내)')
    if 'blend' in exp and bool(bean.get('blend')) != exp['blend']: hard.append(f'blend={bean.get("blend")} (기대 {exp["blend"]})')
    if exp.get('process') and exp['process'] not in (bean.get('process') or ''): soft.append(f'process={bean.get("process")!r} (입력 {exp["process"]!r})')
    if ('엘 파라이소' in name or '리치피치' in name) and not exp.get('example_bean_ok'): hard.append('예시 원두 이름을 베낌')
    # 개수·순서·method
    want = [(True, d) for d in drippers] + [(False, d) for d in drippers]
    got = [(bool(b.get('iced')), b.get('method')) for b in brews]
    if got != want: hard.append(f'레시피 순서/개수: {got} (기대 {want})')
    by = {(bool(b.get('iced')), b.get('method')): b for b in brews}
    memo = bean.get('memo') or ''
    for iced in (True, False):
        serv = 'ICED' if iced else 'HOT'
        line = next((l for l in memo.split('\n') if l.strip().startswith(f'• 드리퍼 {serv}:')), None) or next((l for l in memo.split('\n') if l.strip().startswith('• 드리퍼:')), '')
        actual = [structure(by[(iced, d)]) if (iced, d) in by else None for d in drippers]
        listed = re.findall(r'\b([PS]\d)\b', line)
        if not line: hard.append(f'memo에 "• 드리퍼 {serv}:" 줄 없음')
        elif listed != actual: hard.append(f'memo 드리퍼 {serv} 줄 {listed} ≠ 실제 구조 {actual}')
        if (iced, 'V60') in by and (iced, 'V60 NEO') in by and structure(by[(iced, 'V60')]) == structure(by[(iced, 'V60 NEO')]):
            hard.append(f'{serv}: V60와 NEO가 같은 구조 {structure(by[(iced, "V60")])}')
    v60 = {}
    for b in brews:
        iced, m, st = bool(b.get('iced')), b.get('method') or '?', structure(b)
        tag = f'{"ICED" if iced else "HOT"} {m}'
        dose, water, ice, temp = b.get('doseGrams'), b.get('waterGrams'), b.get('iceGrams'), b.get('waterTempC')
        steps = b.get('steps') or []
        info.append(f'{tag}: {st} {dose}g:{water}g ice={ice} {temp}°C {b.get("time")} grind={b.get("grind")!r} steps={[(s.get("at"), s.get("grams")) for s in steps]}')
        if st is None: hard.append(f'{tag}: notes에 "구조 P?/S?" 없음')
        if not steps: hard.append(f'{tag}: steps 없음'); continue
        if steps[-1].get('grams') != water: hard.append(f'{tag}: waterGrams {water} ≠ 마지막 step {steps[-1].get("grams")}')
        g = [s.get('grams') or 0 for s in steps]
        if any(a > c for a, c in zip(g, g[1:])): hard.append(f'{tag}: 누적 g가 줄어듦 {g}')
        if tuple((s.get('at'), s.get('grams')) for s in steps) in EXAMPLE_STEPS: (soft if (st or '').startswith('S') else hard).append(f'{tag}: 예시 JSON의 steps를 그대로 씀 (점검표 10)')
        if b.get('isFavorite') is not True: hard.append(f'{tag}: isFavorite가 true 아님')
        if iced and not ice: hard.append(f'{tag}: ICED인데 iceGrams 없음')
        if not iced and ice: hard.append(f'{tag}: HOT인데 iceGrams={ice}')
        imm = any(k in m for k in IMMERSION)
        # 1·2 구조
        if st == 'P1' and rg not in ('md', 'dark'): hard.append(f'{tag}: P1인데 배전도 {roast} (미디엄 다크 이상에서만)')
        if st == 'P5' and not 4 <= len(pours_after_bloom(b)) <= 6: hard.append(f'{tag}: P5인데 블룸 뒤 푸어 {len(pours_after_bloom(b))}회 (4~6)')
        if st and st.startswith('S') and not any(re.search(r'밸브|서버에 올리', s.get('note') or '') for s in steps): hard.append(f'{tag}: {st}인데 밸브/서버 단계 없음')
        if m == '클레버' and not any('서버에 올리' in (s.get('note') or '') for s in steps): hard.append(f'{tag}: 클레버인데 `서버에 올리기` 단계 없음')
        # 5 온도
        if rg and isinstance(temp, (int, float)):
            if iced:
                want_t = ICED_TEMP[rg] + (1 if imm and rg != 'dark' else 0)
                if temp != want_t: hard.append(f'{tag}: 온도 {temp} (배전도 {roast} ICED는 {want_t})')
            else:
                lo, hi = HOT_TEMP[rg]; hi += 1 if imm else 0
                if not lo <= temp <= hi: hard.append(f'{tag}: 온도 {temp} (HOT {roast} {lo}~{hi})')
        # 7 물량·바이패스
        bypass = max([int(x) for x in re.findall(r'온수\s*(\d+)\s*g', (b.get('notes') or '') + ' '.join(s.get('note') or '' for s in steps))] or [0])   # 같은 온수가 steps·추출·정리에 반복 등장
        if iced and bypass: hard.append(f'{tag}: ICED에 바이패스 온수 {bypass}g')
        if not iced and dose:
            total = (water or 0) + bypass
            lo, hi = HOT_RATIO.get(rg, (14, 18))
            if not lo - 0.15 <= total / dose <= hi + 0.15: hard.append(f'{tag}: 비율 1:{total / dose:.1f} (배전도 {roast} HOT 1:{lo}~{hi}, 바이패스 {bypass}g 포함)')
            if bypass and not exp.get('bypass_ok'): hard.append(f'{tag}: 바이패스 {bypass}g (무산소·발효 원두 전용)')
        if iced and dose and water and ice:
            frac = ice / (water + ice)
            if not 0.36 <= frac <= 0.52: soft.append(f'{tag}: 얼음 비율 {frac:.2f} (6:4~5:5)')
            if not 13.5 <= (water + ice) / dose <= 16.5: soft.append(f'{tag}: 최종 비율 1:{(water + ice) / dose:.1f} (타겟 1:15)')
        # 6 시간
        t = secs(b.get('time'))
        if t is None: hard.append(f'{tag}: time 형식 {b.get("time")!r}')
        else:
            if st == 'S1' or m == '클레버':
                op = next((secs(s.get('at')) for s in steps if re.search(r'밸브 열|서버에 올리', s.get('note') or '')), None)
                if op is None or not 120 <= op <= 150: hard.append(f'{tag}: S1/클레버 밸브 열기 {op}s (2:00~2:30)')
                if not 180 <= t <= 225: hard.append(f'{tag}: S1/클레버 종료 {b.get("time")} (3:00~3:45)')
            elif st in ('S2', 'S3'):
                if not 165 <= t <= 210: soft.append(f'{tag}: {st} 종료 {b.get("time")} (2:45~3:30)')
            elif iced:
                lo, hi = (105, 150) if st in ('P1', 'P2', 'P3') else (105, 180)
                if not lo <= t <= hi: soft.append(f'{tag}: ICED {st} {b.get("time")} (참고 1:45~2:30{"+" if st in ("P4", "P5") else ""})')
            else:
                base = (120, 165) if (dose or 15) <= 16 else (150, 195)
                lo, hi = {'P4': (180, 210), 'P5': (base[0] + 15, base[1] + 30)}.get(st, base)
                if not lo <= t <= hi: (hard if st == 'P4' else soft).append(f'{tag}: HOT {st} {b.get("time")} ({lo // 60}:{lo % 60:02d}~{hi // 60}:{hi % 60:02d})')
        # 9·그라인더 표기와 환산
        parts = [p.strip() for p in (b.get('grind') or '').split('·') if p.strip()]
        vals = {}
        for gname, part in zip(grinders, parts):
            mm = re.fullmatch(GRINDER_RE[gname], part)
            if mm: vals[gname] = float(mm.group(1))
        if len(parts) != len(grinders) or len(vals) != len(grinders):
            hard.append(f'{tag}: grind 표기/순서 {parts} (기대 {grinders} 순서·형식)')
        else:
            c = vals.get('타임모어 C3S')
            if c is None and '홀츠클로츠 매버릭 1.0' in vals: c = 14 + (vals['홀츠클로츠 매버릭 1.0'] - 90) / 5
            if c is None and '코만단테 C40' in vals: c = next((k for k, v in C40_TABLE.items() if v == vals['코만단테 C40']), None)
            if c is not None:
                vals['_c3s'] = c
                conv = {'타임모어 S5 PRO': (6.5 + 0.4 * (c - 14), 0.06), '홀츠클로츠 E80': (35 + 2 * (c - 14), 0.5), '홀츠클로츠 매버릭 1.0': (90 + 5 * (c - 14), 0.5)}
                for gname, (want_v, tol) in conv.items():
                    if gname in vals and abs(vals[gname] - want_v) > tol: hard.append(f'{tag}: {gname} {vals[gname]} ≠ 환산표 {want_v:.1f} (C3S {c:g})')
                if '코만단테 C40' in vals and c in C40_TABLE and abs(vals['코만단테 C40'] - C40_TABLE[int(c)]) > 1: hard.append(f'{tag}: C40 {vals["코만단테 C40"]} ≠ 환산표 {C40_TABLE[int(c)]} (C3S {c:g})')
                if m == 'V60': v60[iced] = c
                if not 11 <= c <= 18: hard.append(f'{tag}: C3S 환산 {c:g}은 실사용 구간 11~18 밖')
        b['_c3s'] = vals.get('_c3s')
    # 9 드리퍼 간 분쇄도 관계 (같은 서빙, V60 기준)
    for iced in (True, False):
        ref = v60.get(iced)
        if ref is None: continue
        if iced and rg and ref not in V60_ICED_C3S[rg]: hard.append(f'ICED V60 C3S {ref:g} (배전도 {roast}는 {V60_ICED_C3S[rg]})')
        for d in drippers:
            b = by.get((iced, d)); c = b and b.get('_c3s')
            if b is None or c is None or d == 'V60': continue
            st, tag = structure(b), f'{"ICED" if iced else "HOT"} {d}'
            if d in ('V60 NEO', '오리가미') and c != ref - 1: hard.append(f'{tag}: C3S {c:g} (V60 {ref:g} − 1)')
            if d in ('V60 NEO 스위치', '하리오 스위치') and st in ('S2', 'S3') and c != ref: hard.append(f'{tag}: {st} C3S {c:g} (V60 {ref:g}와 같게)')
            if (d in ('V60 NEO 스위치', '하리오 스위치') and st == 'S1' or d in ('클레버', '칼리타 웨이브')) and c not in (ref, ref + 1): hard.append(f'{tag}: C3S {c:g} (V60 {ref:g} ~ +1)')
    if True in v60 and False in v60 and v60[False] != v60[True] + 1: soft.append(f'HOT V60 C3S {v60[False]:g} (ICED {v60[True]:g} + 1)')
    if exp.get('p5_expected') and not any(structure(b) == 'P5' for b in brews): soft.append('내추럴·무산소인데 P5를 하나도 안 씀 (우선 후보)')
    return hard, soft, info

# ---------- 실행 ----------
def main():
    args = sys.argv[1:]
    only = next((a.split('=')[1].split(',') for a in args if a.startswith('--only=')), None)
    models = next((a.split('=')[1].split(',') for a in args if a.startswith('--models=')), MODELS)
    cfg = json.loads(fetch('/__/firebase/init.json'))
    # --local: 저장소의 ChatGPT_Prompt.md + web/src/ai-rules.md (vite가 이어 붙이는 방식과 같게) — 배포 전 검증용
    system = (HERE.parent / 'ChatGPT_Prompt.md').read_text() + '\n\n' + (HERE.parent / 'web/src/ai-rules.md').read_text() if '--local' in args else fetch('/ai/prompt.md').decode()
    load_example_steps(system)
    regrade = '--regrade' in args
    runs = int(next((a.split('=')[1] for a in args if a.startswith('--runs=')), '1'))   # 모델 출력이 매번 달라서 케이스당 N회 (id, id#2, …)
    results = []
    for case in [dict(c, id=c['id'] + (f'#{r}' if r > 1 else '')) for r in range(1, runs + 1) for c in CASES]:
        if only and case['id'].split('#')[0] not in only: continue
        if regrade:
            f = OUT / f'{case["id"]}.md'
            if not f.exists(): continue
            raw = f.read_text(); head = re.match(r'<!-- model=(\S+) seconds=(\S+) pageRead=(\S+)', raw)
            fin = re.search(r'finish=(\S+)', raw.split('\n', 1)[0])
            g = dict(text=raw.split('-->\n\n', 2)[-1], model=head.group(1), seconds=float(head.group(2)), pageRead={'True': True, 'False': False}.get(head.group(3)))
            hard, soft, info = grade(dict(case, _finish=fin.group(1) if fin else 'STOP'), g['text'])   # 옛 결과 파일엔 finish가 없어 STOP으로 본다
            if g['pageRead'] is False: info.append('판매 페이지를 읽지 못함 (앱은 이 결과를 보여 주지 않음)')
            results.append(dict(id=case['id'], model=g['model'], seconds=g['seconds'], pageRead=g['pageRead'], chars=len(g['text']), hard=hard, soft=soft, info=info))
            continue
        drippers, grinders = case.get('drippers', DEFAULT_DRIPPERS), case.get('grinders', ALL_GRINDERS)
        url = case.get('url', '')
        user = '\n'.join(x for x in [url and f'판매 페이지: {url}', case['note'] and f'요청·메모: {case["note"]}',
                                     f'장비: 드리퍼 {", ".join(drippers)} / 그라인더 {", ".join(grinders)}'] if x)
        print(f'== {case["id"]}', flush=True)
        try:
            g = ask(system, user, bool(url), cfg, models)
        except Exception as e:
            results.append(dict(id=case['id'], error=str(e))); print('   ERROR', e, flush=True); time.sleep(5); continue
        (OUT / f'{case["id"]}.md').write_text(f'<!-- model={g["model"]} seconds={g["seconds"]} pageRead={g["pageRead"]} finish={g.get("finish")} tokens={g.get("tokens")} -->\n<!-- 요청:\n{user}\n-->\n\n' + g['text'])
        hard, soft, info = grade(dict(case, _finish=g.get('finish')), g['text'])
        if g['pageRead'] is False: info.append('판매 페이지를 읽지 못함 (앱은 이 결과를 보여 주지 않음)')
        if g.get('finish') not in (None, 'STOP'): hard.append(f'응답 잘림: finishReason={g["finish"]} ({g.get("tokens")} 토큰)')
        info.append(f'finishReason={g.get("finish")} tokens={g.get("tokens")}')
        results.append(dict(id=case['id'], model=g['model'], seconds=g['seconds'], pageRead=g['pageRead'], chars=len(g['text']), hard=hard, soft=soft, info=info, finish=g.get('finish'), tokens=g.get('tokens')))
        print(f'   {g["model"]} {g["seconds"]}s {len(g["text"])}자 · 위반 {len(hard)} · 주의 {len(soft)}', flush=True)
        for h in hard: print('   ✗', h, flush=True)
        time.sleep(5)   # Flash-Lite 분당 15회
    (OUT / 'summary.json').write_text(json.dumps(results, ensure_ascii=False, indent=1))
    lines = [f'# 프롬프트 실측 평가 {datetime.datetime.now():%Y-%m-%d %H:%M}', '', '| 케이스 | 모델 | 초 | 글자 | 위반 | 주의 |', '|---|---|---:|---:|---:|---:|']
    for r in results:
        if 'error' in r: lines.append(f'| {r["id"]} | 오류 | | | {r["error"][:60]} | |'); continue
        lines.append(f'| {r["id"]} | {r["model"]} | {r["seconds"]} | {r["chars"]} | {len(r["hard"])} | {len(r["soft"])} |')
    for r in results:
        if 'error' in r: continue
        lines += ['', f'## {r["id"]}', *[f'- ✗ {h}' for h in r['hard']], *[f'- ⚠ {s}' for s in r['soft']], *[f'- · {i}' for i in r['info']]]
    (OUT / 'report.md').write_text('\n'.join(lines) + '\n')
    print('report:', OUT / 'report.md')

if __name__ == '__main__': main()
