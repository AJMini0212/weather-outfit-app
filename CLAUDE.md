# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

날씨 정보를 보여주고 날씨에 따른 의상을 AI로 추천해주는 앱. Python FastAPI 백엔드와 Flutter 프론트엔드로 구성된다.
회원 인증, 개인 옷장(Closet) 관리, 네이버 쇼핑 연동 상품 추천, 장바구니/결제 플로우까지 포함한다.

> **백엔드는 로컬 전용이다.** 과거에는 Google Cloud Run + Cloud SQL + Cloud Storage 에 배포했으나
> 클라우드 사용을 중단했다. 현재 DB 는 SQLite 파일, 옷장 이미지는 로컬 파일시스템에 저장된다.
> Google Cloud SDK/자격증명은 전혀 필요하지 않다.

## Directory Structure

```
Weather/
├── WeatherStyle/              # Python FastAPI 백엔드
│   ├── main.py                # 전체 엔드포인트 (단일 파일, ~2000줄)
│   ├── database.py            # SQLAlchemy 엔진 / 세션 (SQLite 기본, DATABASE_URL 로 교체)
│   ├── models.py              # ORM 모델 (User, ClosetItem, PromptTemplate)
│   ├── auth.py                # JWT 발급·검증, bcrypt 해싱
│   ├── .env                   # 로컬 비밀값 (gitignore 대상)
│   ├── .env.example           # 환경변수 템플릿 (커밋 대상, 값 비움)
│   ├── run_local.ps1          # 로컬 실행 스크립트 (venv 자동 생성)
│   ├── weatherstyle.db        # SQLite DB 파일 (gitignore 대상, 자동 생성)
│   ├── uploads/closet/        # 옷장 이미지 저장소 (gitignore 대상)
│   ├── venv/                  # Python 3.13 가상환경 (gitignore 대상)
│   ├── test.py                # Gemini API 연결 테스트
│   ├── test_adapter.py        # 상품 공급원 어댑터 테스트 (키 불필요)
│   ├── test_naver.py          # 네이버 검색 API 가용성 진단 (쇼핑 종료 확인용)
│   ├── Dockerfile             # (미사용) 과거 Cloud Run 배포용
│   └── web_build/             # flutter build web 산출물 (gitignore, / 에 서빙)
├── flutter/weather_outfit_app/
│   └── lib/main.dart          # 앱 전체 코드 (단일 파일, ~7000줄)
├── UI_UX 개선 요청/            # Figma Make로 만든 UI 개선 시안 (React+Vite, git 미추적)
├── 보드/board.fig              # 전시용 A1 보드 2장 (Figma 파일, git 미추적)
└── deploy.sh                  # (사용 중지) 과거 Cloud Run 배포 스크립트
```

> 루트 `README.md`·`DEVELOPMENT.md`·`WeatherStyle/DEPLOY_IAM.md` 등은 **Cloud Run/Cloud SQL 시절 문서**라
> 현재 구조(로컬 SQLite)와 맞지 않는다. 이 파일과 충돌하면 이 파일을 따른다.

## Secrets Policy

**소스에 API 키·비밀번호·시크릿을 하드코딩하지 말 것.** 커밋되면 git 히스토리에 영구히 남는다.
모든 비밀값은 `WeatherStyle/.env`(로컬, gitignore)에서만 읽는다.

- 새 환경변수를 추가하면 `WeatherStyle/.env.example` 에도 **키 이름만** 추가한다.
- `main.py`/`auth.py` 는 키 누락 시 기동 로그에 경고를 출력한다 (`[ENV]`, `[AUTH]` 프리픽스).
- `.claude/settings.local.json` 의 permission allowlist에도 실제 자격증명이 들어가지 않도록 주의
  (`export KEY="..."` 형태의 항목 금지).

필요한 환경변수: `OWM_API_KEY`, `GEMINI_API_KEY`, `JWT_SECRET_KEY`
선택: `DATABASE_URL` (비우면 SQLite 자동 사용),
`PRODUCT_API_PROVIDER` + 공급원 키(예: `ELEVENST_API_KEY`) — 아래 '상품 공급원' 참고

## Commands

### 백엔드 실행
```powershell
cd WeatherStyle
.\run_local.ps1         # venv·의존성 자동 준비 후 uvicorn 실행
```
수동 실행 시 **venv 의 python 을 직접 지정**해야 한다. 시스템 PATH 의 `python` 은
Python 3.14 를 가리키고 의존성이 없다 (venv 는 3.13).
```bash
cd WeatherStyle
cp .env.example .env                       # 최초 1회, 실제 값 채우기
./venv/Scripts/python.exe -m pip install -r requirements.txt
./venv/Scripts/python.exe -m uvicorn main:app --reload
# 백엔드: http://127.0.0.1:8000   API 문서: /docs   웹 앱: /
```

### Flutter 앱 실행
```bash
cd flutter/weather_outfit_app
flutter pub get
flutter run
```

### Flutter 테스트 / 린트
```bash
cd flutter/weather_outfit_app
flutter test                          # 전체 테스트
flutter test test/widget_test.dart    # 단일 테스트 파일
flutter analyze                       # 린트
```

### 외부 API 연결 확인
```bash
cd WeatherStyle
./venv/Scripts/python.exe -X utf8 test.py          # Gemini 연결
./venv/Scripts/python.exe -X utf8 test_adapter.py  # 상품 공급원 어댑터 (키 불필요)
./venv/Scripts/python.exe -X utf8 test_naver.py    # 네이버 쇼핑 종료 확인용 진단
```

### 웹 앱 빌드 (프론트 변경 시)
```bash
cd flutter/weather_outfit_app && flutter build web
cp -r build/web/. ../../WeatherStyle/web_build/
```
`main.py` 맨 끝에서 `web_build/` 를 `/` 에 StaticFiles로 mount하므로, uvicorn 한 프로세스가
API와 Flutter 웹을 함께 서빙한다. **StaticFiles mount는 반드시 모든 `@app` 라우트 정의 이후**여야
API 라우트가 가려지지 않는다.

### 로컬 데이터 초기화·백업
```bash
cd WeatherStyle
cp weatherstyle.db weatherstyle.db.bak     # 백업
rm weatherstyle.db                         # 초기화 (다음 기동 시 빈 테이블 재생성)
rm -rf uploads/closet/*                    # 옷장 이미지까지 초기화
```

## Architecture

### 데이터 흐름
1. Flutter 앱이 `_baseUrl`(기본 `http://127.0.0.1:8000`)로 GET 요청. 위치 권한이 있으면 `lat`/`lon`, 없으면 `city` 사용
2. 백엔드가 OpenWeatherMap에서 실시간 날씨 조회
3. 로그인 상태면 DB의 사용자 `age`/`style`이 쿼리 파라미터보다 **우선** 적용됨
4. 날씨 + 프로필 + (옷장 추천의 경우) 보유 의류 목록을 Gemini에 전달해 추천 생성
   - 프롬프트는 DB의 `PromptTemplate` 중 활성 템플릿을 사용하며 `/admin/prompts` 로 관리
   - Gemini 호출은 **최대 3회 재시도**, 모두 실패하면 `_rule_based_recommendation()` 의
     규칙 기반 추천으로 폴백한다 (기온 구간 + 비·눈·풍속·습도 보정). Gemini 키가 없거나
     할당량이 소진돼도 앱이 멈추지 않는다.
5. 상품 추천은 활성 공급원(`_provider_search`)을 ThreadPoolExecutor로 **병렬 호출** + TTL 캐시
6. 상품 이미지는 `/product-image` 프록시가 서버측에서 다운스케일/압축해 전송량 절감

### 저장소
- **DB**: SQLite (`WeatherStyle/weatherstyle.db`). `database.py`는 `DATABASE_URL` 이 비어 있으면
  SQLite 를 쓰고, 값이 있으면 그 URL로 연결한다 (MySQL/MariaDB 로 바꿀 때 사용).
- **이미지**: 로컬 파일시스템 `WeatherStyle/uploads/closet/`. DB의 `ClosetItem.image_path` 에는
  `uploads/closet/<uuid>.jpg` 형태의 상대 경로가 저장되고, `_resolve_image_path()` 가 파일명만
  취해 `UPLOAD_DIR` 아래로 결합한다(디렉터리 탈출 방지). 조회는 `GET /image/{item_id}`.

### 네이버 검색 API 활용 (이미지·지역·오타변환)
**쇼핑 검색(`/v1/search/shop.json`)만 2026-07-31 자로 종료**되었고, 나머지 검색 API 는
기존 개발자센터 키(`NAVER_CLIENT_ID`/`SECRET`)로 **그대로 동작한다**. NCP 신규 가입이 필요 없다.

> **주의:** 개발자센터의 검색 API 신규 발급이 종료되었다. 현재 키를 **삭제하면 재발급받을 수 없고**
> NAVER API HUB(NCP 계정)로 이관해야 한다. 앱 자체를 지우지 말 것.

실측 확인된 가용 API (`test_naver.py` 로 재확인 가능):

| API | 용도 | 개수 한도 |
|---|---|---|
| `image` | 코디 룩북 이미지 (`PRODUCT_API_PROVIDER=image`) | 100 |
| `local` | 근처 의류 매장 (`GET /stores/nearby`) | **쿼리당 5** |
| `errata` | 검색어 오타 교정 (`/search/products` 에 자동 적용) | — |
| `blog`·`cafearticle`·`webkr`·`kin`·`encyc`·`adult` | 미사용 | 100 |
| `shop` | **종료** — 404 SE05 | — |

`/stores/nearby` 는 쿼리당 5건 상한을 우회하려고 의류 키워드 6종(`_STORE_QUERIES`)을
병렬 호출해 이름+주소로 중복 제거한 뒤 합친다. `lat`/`lon` 이 오면 하버사인으로 거리순 정렬한다.
지역 검색의 `mapx`/`mapy` 는 **경도·위도를 10^7 배한 정수**다.

> OpenWeatherMap 은 `lang=kr` 이어도 도시명을 영문으로 준다(`Seongnam-si`). 지역 검색은
> 한글 지명이어야 결과가 나오므로 `_to_korean_region()` 이 변환한다(`_CITY_KO` 표).
> 표에 없는 지명은 원문을 그대로 쓰므로 0건이 나올 수 있다 — 응답의 `region` 으로 확인 가능.

쇼핑인사이트(`datalab/shopping`)는 카테고리별 클릭 추이를 **상대값(ratio)으로만** 주므로
상품명·가격·링크를 복원할 수 없어 쇼핑 검색의 대체가 되지 않는다.

### 상품 공급원 (Provider 어댑터)
상품 조회는 공급원별 어댑터로 분리되어 있다.

- 공통 형식: `{"id", "name", "brand", "price", "image_url", "full_image_url"}`
- `_provider_search(query, size, start)` — 활성 공급원 호출, 실패 시 `([], 0)` 로 폴백
- `_to_product(item, category)` — 공통 형식 → 앱이 쓰는 `Product`
  (이미지는 `/product-image` 프록시 경유, `purchasable = price > 0`)
- `_fetch_product_pool(category)` — 카테고리별 풀 + 10분 TTL 캐시
- 공급원 선택: `PRODUCT_API_PROVIDER` (미지정 시 발급된 키로 자동 판단, `image` → `11st` 순)

| 이름 | 상태 | 가격 | 비고 |
|---|---|---|---|
| `image` | **사용 중** | 없음(0) | 네이버 이미지 검색. 제목이 `상품명 : 판매자` 형태라 분리해 `brand` 로 쓴다. 썸네일 기준 중복 제거 |
| `11st` | 구현됨, **실 API 미검증** | 있음 | 11번가 상품검색. `ELEVENST_API_KEY`(32자) 필요. 응답 XML |
| `naver` | 사용 불가 | — | 2026-07-31 종료. 호출 시 명시적 예외 |

**공급원을 추가할 때**는 `_search_<이름>(query, size, start) -> (items, total)` 을 만들어
`_PROVIDERS` 에 `(함수, 준비됐는지_확인)` 으로 등록한다. 엔드포인트는 수정하지 않는다.

> `image` 공급원은 **가격·구매 링크가 없다.** 그래서 `purchasable: false` 를 함께 내려주며,
> 장바구니·결제 흐름을 실데이터로 구동할 수는 없다. 가격이 필요하면 `11st` 로 전환해야 한다.

### 검색 결과 텍스트 정리
네이버 검색 결과 제목에는 `<b>` 강조 태그와 HTML 엔티티가 섞여 온다
(예: `H&amp;M 판교점`). `_clean_text()` 가 태그 제거 + `html.unescape()` 를 함께 처리하므로
검색 결과 문자열은 반드시 이 함수를 거칠 것.

### 주요 엔드포인트
| 분류 | 엔드포인트 |
|---|---|
| 상태 | `GET /healthz` |
| 인증 | `POST /auth/register`, `POST /auth/login`, `GET /auth/me`, `PUT /auth/profile`, `PUT /auth/password`, `DELETE /auth/withdraw` |
| 옷장 | `POST /closet/upload`, `GET /closet`, `GET /image/{item_id}`, `PUT /closet/{item_id}`, `DELETE /closet/{item_id}` |
| 추천 | `GET /recommend-smart`, `GET /recommend-outfit`, `GET /recommend-outfit-products` |
| 쇼핑 | `GET /search/products` (오타 교정 포함), `GET /product-image` |
| 매장 | `GET /stores/nearby?city=성남&lat=..&lon=..` — 근처 의류 매장, 거리순 |
| 관리자 | `GET·POST /admin/prompts`, `PUT /admin/prompts/{id}`, `PUT /admin/prompts/{id}/activate`, `DELETE /admin/prompts/{id}/deactivate`, `DELETE /admin/prompts/{id}`, `POST /admin/init-db` |

인증이 필요한 엔드포인트는 `Authorization: Bearer <token>` 헤더를 받는다.

### `/recommend-smart` 응답 스키마
```json
{
  "city": "Seongnam",
  "temperature": 15.3,
  "wind_speed": 2.1,
  "humidity": 62,
  "weather_status": "맑음",
  "user_profile": {"age": "20대", "style": "캐주얼"},
  "ai_recommendation": "오늘은 ..."
}
```

### Flutter 앱 구조 (`lib/main.dart` 단일 파일)
- `_baseUrl` (파일 상단) — 모든 API 호출의 기준 URL. 기본값은 플랫폼별로 결정되고
  `--dart-define=API_BASE_URL=...` 로 덮어쓸 수 있다 (`const` 가 아니라 `final` 이다)
- `WeatherStyleApp` — MaterialApp 루트, Pretendard 폰트, Material 3 테마
- `_AppScrollBehavior` — 웹/데스크톱에서 마우스 드래그 가로 스크롤 허용
- `AuthWrapper` — 토큰 유무로 `LoginScreen` / `MainScreen` 분기. 토큰은 `shared_preferences` 에 저장
- `MainScreen` (StatefulWidget) — 5탭 BottomNavigationBar + 공유 상태 보유
  - 탭 0 Home/OOTD: 실시간 날씨 + AI 추천 + 코디 카드
  - 탭 1 Weather: 온도/풍속/습도 상세
  - 탭 2 Search: 상품 검색 (`/search/products`, 활성 공급원 경유)
  - 탭 3 Cart: 장바구니
  - 탭 4 MyPage: 프로필·주문내역 진입점
- 별도 화면: `ClosetScreen` / `ClothDetailScreen` / `ClothEditScreen` (옷장),
  `WishlistScreen`, `CartCheckoutScreen`, `PaymentScreen`(카드·카카오페이·네이버페이·계좌이체),
  `PaymentSuccessScreen`, `OrderListScreen`, `OrderDetailScreen`

네트워크 상태(`_isLoading`, `_errorMessage`)와 날씨 데이터는 `_MainScreenState`에서 중앙 관리된다.

> **주의:** `main.dart`는 7,000줄에 이르는 단일 파일이다. 수정 시 `grep`으로 클래스/메서드 위치를 먼저 찾을 것.

### 백엔드 주소 바꾸기
`_baseUrl` 기본값이 플랫폼을 보고 알아서 정해지므로 보통 수정할 필요가 없다.
- 데스크톱/웹: `http://127.0.0.1:8000`
- Android 에뮬레이터: `http://10.0.2.2:8000` (에뮬레이터의 localhost 는 자기 자신이라 호스트 PC 주소가 필요)

다른 주소(실기기에서 LAN 접속 등)를 쓸 때는 코드 대신 빌드 인자로 넘긴다.
```bash
flutter run --dart-define=API_BASE_URL=http://192.168.0.5:8000
```

### UI 개선 시안 (`UI_UX 개선 요청/`)
Figma Make 에서 내보낸 **React 19 + Vite + Tailwind v4** 프로토타입으로, Flutter 앱과 코드를 공유하지 않는다.
앱 전체가 `src/App.tsx` 한 파일(5탭: 홈·날씨·검색·장바구니·마이 + 스플래시)이고 디자인 토큰은
`src/index.css` 의 `:root` 변수(`--ink`, `--accent` 등)에 있다. 데이터는 모두 하드코딩된 목업이다.
폴더 자체의 규칙은 그 안의 `AGENTS.md` 를 따른다.
```bash
cd "UI_UX 개선 요청"
npm install
npx vite build                                   # dist/ 생성
PORT=4173 FIGMA_DEV_SERVER_HOST=127.0.0.1 npx vite preview   # vite.config.ts 가 PORT 를 읽는다
```

### 전시 보드 (`보드/board.fig`)
Board 01(Why/What)·Board 02(How/Who)와 전시 가이드 2장(slide-03·04, 수정 대상 아님)이 한 파일에 있다.
`.fig` 는 zip(`canvas.fig` + `images/<sha1>`) 이고 `canvas.fig` 는 `fig-kiwi` 바이너리
(deflate 스키마 + zstd 메시지)라 텍스트 편집이 불가능하다. Figma MCP 가 인증돼 있으면 Figma 에서 직접 수정하는
편이 안전하며, 로컬에서 고쳐야 한다면 `kiwi-schema` 로 디코드→수정→재인코드해야 한다.
보드 속 앱 화면은 위 UI 개선 시안을 390×844(또는 390×739) 뷰포트로 캡처한 이미지다.
