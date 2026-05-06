# Weather Outfit App - 개발 가이드

## 프로젝트 구조

```
Weather/
├── WeatherStyle/          # Python FastAPI 백엔드
│   ├── main.py            # 메인 서버
│   ├── database.py        # DB 설정
│   ├── auth.py            # 인증
│   ├── models.py          # DB 모델
│   ├── requirements.txt    # Python 의존성
│   ├── Dockerfile         # Cloud Run 배포용
│   └── .env              # 환경변수 (공유 금지)
└── flutter/
    └── weather_outfit_app/  # Flutter 앱
        ├── lib/main.dart    # 앱 전체 코드
        ├── pubspec.yaml     # Flutter 의존성
        └── test/            # 테스트
```

## 개발 환경 설정

### 1. 저장소 Clone
```bash
git clone https://github.com/YOUR_USERNAME/weather-outfit-app.git
cd weather-outfit-app
```

### 2. 백엔드 설정

**Python 가상환경 생성:**
```bash
cd WeatherStyle
python -m venv venv
source venv/bin/activate  # Windows: venv\Scripts\activate
```

**의존성 설치:**
```bash
pip install -r requirements.txt
```

**환경변수 설정 (.env 파일):**
```
DB_HOST=localhost
DB_PORT=3306
DB_USER=root
DB_PASSWORD=your_password
DB_NAME=weatherstyle
OWM_API_KEY=your_openweathermap_key
GEMINI_API_KEY=your_gemini_key
JWT_SECRET_KEY=your_secret_key
```

**로컬 서버 실행:**
```bash
uvicorn main:app --reload
# http://127.0.0.1:8000
```

### 3. 프론트엔드 설정

**Flutter SDK 설치:** [https://flutter.dev/docs/get-started/install](https://flutter.dev/docs/get-started/install)

**의존성 설치:**
```bash
cd flutter/weather_outfit_app
flutter pub get
```

**앱 실행:**
```bash
flutter run
```

## 온라인 서버 설정 (팀원용)

현재 배포된 API 서버 URL:
```
https://backend-773203738037.asia-northeast3.run.app
```

Flutter 앱의 `_baseUrl`은 자동으로 이 URL을 사용합니다.

## Git 워크플로우

### Branch 관리
```bash
# 새 기능 개발
git checkout -b feature/기능명

# 개발 완료 후 커밋
git add .
git commit -m "기능명: 설명"

# 푸시 및 Pull Request
git push origin feature/기능명
```

### Commit 메시지 규칙
- `feat:` 새 기능
- `fix:` 버그 수정
- `docs:` 문서 수정
- `style:` 코드 스타일 (공백, 포맷)
- `refactor:` 리팩토링
- `test:` 테스트 추가
- `chore:` 빌드, 의존성 업데이트

**예시:**
```
feat: 사용자 프로필 수정 기능 추가
fix: 로그인 페이지 UI 버그 수정
docs: 개발 가이드 업데이트
```

## 개발 팁

### 로컬 테스트
- 백엔드: `uvicorn main:app --reload` (자동 새로고침)
- 프론트엔드: `flutter run -v` (상세 로그)

### 데이터베이스 초기화
```bash
# 테이블 생성
curl -X POST http://localhost:8000/admin/init-db
```

### API 테스트
```bash
# 날씨 조회
curl "http://localhost:8000/recommend-smart?city=Seoul"

# 회원가입
curl -X POST "http://localhost:8000/auth/register" \
  -H "Content-Type: application/json" \
  -d '{"email":"test@example.com","password":"password123","name":"Test"}'
```

## 클라우드 배포 (CI/CD 자동화 예정)

현재 배포 프로세스:
1. `git push`
2. GitHub Actions에서 자동으로 테스트 및 배포 (미구성)
3. Cloud Run에 새 버전 배포

## 주의사항

⚠️ **공유하면 안 되는 파일:**
- `.env` (API 키, 비밀번호)
- `venv/` (가상환경)
- `.dart_tool/`, `build/` (빌드 아티팩트)

✅ **반드시 공유할 파일:**
- `.gitignore`, `requirements.txt`, `pubspec.yaml`
- `CLAUDE.md`, `DEVELOPMENT.md`

## 트러블슈팅

**문제: "ModuleNotFoundError"**
```bash
pip install -r requirements.txt
```

**문제: Flutter 의존성 오류**
```bash
flutter pub get
flutter clean
flutter pub get
```

**문제: 로컬 서버 포트 충돌**
```bash
uvicorn main:app --reload --port 8001
```

## 연락처 & 협업

팀원과의 커뮤니케이션:
- GitHub Issues: 버그 리포트, 기능 제안
- GitHub Discussions: 일반 토론
- PR Comments: 코드 리뷰

---

Happy coding! 🚀
