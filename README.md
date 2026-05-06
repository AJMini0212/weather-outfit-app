# 🌤️ Weather Outfit App

날씨 정보를 보여주고 AI가 의상을 추천해주는 스마트 의상 추천 앱입니다.

## 주요 기능

- 🌡️ **실시간 날씨 조회** - OpenWeatherMap API를 통한 정확한 날씨 정보
- 🤖 **AI 의상 추천** - Google Gemini API를 활용한 스마트 추천
- 👕 **옷장 관리** - 자신의 옷 정보 등록 및 관리
- 🔐 **사용자 인증** - JWT 기반 안전한 회원 관리
- ☁️ **클라우드 배포** - Google Cloud Run에서 운영

## 기술 스택

### 백엔드
- **프레임워크:** FastAPI
- **데이터베이스:** Cloud SQL (MySQL)
- **인증:** JWT + bcrypt
- **외부 API:** OpenWeatherMap, Google Gemini
- **클라우드:** Google Cloud Run, Cloud Storage

### 프론트엔드
- **프레임워크:** Flutter
- **언어:** Dart
- **상태 관리:** StatefulWidget
- **API 통신:** http 패키지

## 프로젝트 구조

```
Weather/
├── WeatherStyle/              # FastAPI 백엔드
│   ├── main.py               # 메인 서버 (모든 엔드포인트)
│   ├── database.py           # SQLAlchemy DB 설정
│   ├── models.py             # ORM 모델
│   ├── auth.py               # 인증 로직
│   ├── requirements.txt       # Python 의존성
│   ├── Dockerfile            # Cloud Run 배포용
│   └── .dockerignore         # Docker 빌드 제외
└── flutter/weather_outfit_app/ # Flutter 앱
    ├── lib/main.dart         # 전체 앱 코드 (단일 파일)
    ├── pubspec.yaml          # 의존성 설정
    ├── test/                 # 테스트
    └── README.md             # Flutter 앱 가이드
```

## 빠른 시작

### 로컬 개발

**1. 저장소 클론**
```bash
git clone https://github.com/YOUR_USERNAME/weather-outfit-app.git
cd weather-outfit-app
```

**2. 백엔드 실행**
```bash
cd WeatherStyle
python -m venv venv
source venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload
```

**3. 프론트엔드 실행**
```bash
cd flutter/weather_outfit_app
flutter pub get
flutter run
```

### 온라인 서버 사용

이미 배포된 서버를 사용하고 싶다면:
```
API URL: https://backend-773203738037.asia-northeast3.run.app
```

## API 엔드포인트

### 날씨 & 추천
- `GET /` - 서버 상태 확인
- `GET /recommend-smart?city=Seoul` - 날씨 + AI 추천

### 인증
- `POST /auth/register` - 회원가입
- `POST /auth/login` - 로그인
- `GET /auth/me` - 현재 사용자 정보

### 옷장
- `GET /closet` - 옷 목록 조회
- `POST /closet/upload` - 옷 추가
- `DELETE /closet/{item_id}` - 옷 삭제

### 관리자
- `POST /admin/init-db` - 데이터베이스 초기화 (개발용)

## 환경변수 설정

### 개발 환경 (.env 파일)
```
DB_HOST=localhost
DB_PORT=3306
DB_USER=root
DB_PASSWORD=password
DB_NAME=weatherstyle
OWM_API_KEY=your_key
GEMINI_API_KEY=your_key
JWT_SECRET_KEY=your_secret
```

### 클라우드 환경
Google Cloud Console에서 환경변수 설정:
- Cloud SQL 연결 정보
- API 키들
- JWT Secret

## 개발 가이드

협업 개발을 위한 상세 가이드는 [DEVELOPMENT.md](./DEVELOPMENT.md)를 참조하세요.

- Git 워크플로우
- 코드 스타일 가이드
- 테스트 방법
- 배포 프로세스

## 배포

### Cloud Run에 배포하기

```bash
cd WeatherStyle
gcloud builds submit --tag asia-northeast3-docker.pkg.dev/PROJECT_ID/weatherstyle-repo/backend
gcloud run deploy backend \
  --image asia-northeast3-docker.pkg.dev/PROJECT_ID/weatherstyle-repo/backend \
  --region asia-northeast3 \
  --set-env-vars DB_HOST=CLOUD_SQL_IP,DB_USER=root,DB_PASSWORD=password
```

## 프로젝트 상태

- ✅ 백엔드 기본 기능 완료
- ✅ 프론트엔드 UI 완료
- ✅ 클라우드 배포 완료
- ⏳ CI/CD 자동화 (예정)
- ⏳ 모바일 앱 심사 (예정)

## 기여하기

1. Fork this repository
2. Create your feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'feat: add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## 라이선스

MIT License - 자유롭게 사용, 수정, 배포 가능

## 연락처

- 개발자: jeongmin0212@g.shingu.ac.kr
- GitHub: [https://github.com/YOUR_USERNAME](https://github.com/YOUR_USERNAME)

---

**핵심 파일:**
- `CLAUDE.md` - Claude Code 프롬프트
- `DEVELOPMENT.md` - 팀 개발 가이드
- `WeatherStyle/Dockerfile` - 배포 설정
- `WeatherStyle/requirements.txt` - 백엔드 의존성
- `flutter/weather_outfit_app/pubspec.yaml` - 프론트엔드 의존성
