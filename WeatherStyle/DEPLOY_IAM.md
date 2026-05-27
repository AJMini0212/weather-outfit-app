# Cloud Run 배포 (IAM 인증)

이 가이드는 **Cloud SQL IAM 인증**을 사용하여 Cloud Run에 WeatherStyle 백엔드를 배포합니다.
기존의 비밀번호 기반 인증 대신 Google의 공식 권장 방식을 사용하므로 **비밀번호 동기화 문제가 없습니다**.

## 사전 준비

```bash
# 1. Google Cloud SDK 설치 및 로그인
gcloud auth login
gcloud config set project YOUR_PROJECT_ID

# 2. 필요한 API 활성화
gcloud services enable run.googleapis.com
gcloud services enable sqladmin.googleapis.com
gcloud services enable artifactregistry.googleapis.com
gcloud services enable cloudbuild.googleapis.com
```

## 배포 단계

### 1단계: Cloud SQL 인스턴스 확인
```bash
# 인스턴스 목록 확인
gcloud sql instances list

# 인스턴스 연결 정보 확인
gcloud sql instances describe weatherstyle-db --format="value(connectionName)"
# 출력 예: YOUR_PROJECT_ID:asia-northeast3:weatherstyle-db
```

이 `connectionName` 을 다음 단계에서 사용합니다.

### 2단계: Cloud Run 서비스 계정 설정

**Cloud Run이 기본 서비스 계정을 사용하는 경우:**
```bash
# Cloud Run 기본 계정 확인
gcloud iam service-accounts list | grep compute

# 예: PROJECT_NUMBER-compute@developer.gserviceaccount.com
export SERVICE_ACCOUNT="PROJECT_NUMBER-compute@developer.gserviceaccount.com"
```

**커스텀 서비스 계정을 사용하려는 경우 (선택):**
```bash
gcloud iam service-accounts create weatherstyle-app \
  --display-name="Weather Style App"

export SERVICE_ACCOUNT="weatherstyle-app@YOUR_PROJECT_ID.iam.gserviceaccount.com"
```

### 3단계: Cloud SQL Client IAM 역할 부여

```bash
# Cloud SQL에 접근 권한 부여
gcloud projects add-iam-policy-binding YOUR_PROJECT_ID \
  --member="serviceAccount:${SERVICE_ACCOUNT}" \
  --role="roles/cloudsql.client"

# 권한 확인
gcloud projects get-iam-policy YOUR_PROJECT_ID \
  --flatten="bindings[].members" \
  --filter="bindings.members:${SERVICE_ACCOUNT}"
```

### 4단계: Docker 이미지 빌드 및 푸시

```bash
cd WeatherStyle

# Artifact Registry 저장소 생성 (아직 없다면)
gcloud artifacts repositories create weatherstyle-repo \
  --repository-format=docker \
  --location=asia-northeast3

# Docker 구성
gcloud auth configure-docker asia-northeast3-docker.pkg.dev

# 이미지 빌드 및 푸시
export PROJECT_ID=$(gcloud config get-value project)
export IMAGE="asia-northeast3-docker.pkg.dev/${PROJECT_ID}/weatherstyle-repo/backend"

gcloud builds submit --tag ${IMAGE}
```

### 5단계: Cloud Run 배포

```bash
export CLOUD_SQL_CONNECTION_NAME="YOUR_PROJECT_ID:asia-northeast3:weatherstyle-db"
export SERVICE_ACCOUNT="SERVICE_ACCOUNT_EMAIL"

gcloud run deploy weatherstyle-backend \
  --image ${IMAGE} \
  --platform managed \
  --region asia-northeast3 \
  --allow-unauthenticated \
  --service-account ${SERVICE_ACCOUNT} \
  --add-cloudsql-instances ${CLOUD_SQL_CONNECTION_NAME} \
  --set-env-vars \
    CLOUD_SQL_CONNECTION_NAME=${CLOUD_SQL_CONNECTION_NAME},\
    DB_USER=root,\
    DB_NAME=weatherstyle,\
    USE_IAM_AUTH=true,\
    GCS_BUCKET=weatherstyle-closet,\
    OWM_API_KEY=YOUR_OWM_KEY,\
    GEMINI_API_KEY=YOUR_GEMINI_KEY,\
    JWT_SECRET_KEY=YOUR_JWT_SECRET
```

### 6단계: Cloud Run URL 확인 및 테스트

```bash
# URL 확인
gcloud run services describe weatherstyle-backend \
  --region asia-northeast3 \
  --format="value(status.url)"

# 헬스 체크
curl https://YOUR_CLOUD_RUN_URL/

# API 테스트
curl "https://YOUR_CLOUD_RUN_URL/recommend-smart?city=Seoul"
```

### 7단계: Flutter 앱 설정

`flutter/weather_outfit_app/lib/main.dart`의 API URL 업데이트:
```dart
static const String _baseUrl = 'https://YOUR_CLOUD_RUN_URL';
```

그 후:
```bash
cd flutter/weather_outfit_app
flutter pub get
flutter run
```

## IAM 인증의 장점

✅ **비밀번호 관리 불필요** — 환경변수에서 비밀번호 제거  
✅ **자동 토큰 갱신** — Google Cloud에서 자동으로 인증 토큰 관리  
✅ **감사 추적** — Cloud Audit Logs에 모든 접근 기록  
✅ **높은 보안** — 비밀번호 유출 위험 제거  
✅ **Google 공식 권장** — Cloud SQL 최신 보안 표준

## 트러블슈팅

**문제: "Access denied (1045)"**
- IAM 권한이 제대로 부여되지 않음
- 해결: `gcloud projects get-iam-policy` 로 권한 확인 후 재부여

**문제: "Cloud SQL Connector 오류"**
- 라이브러리 누락
- 해결: `pip install -r requirements.txt` 재실행

**문제: Cloud Run 배포 실패**
- Docker 이미지 문제 또는 환경변수 누락
- 해결: `gcloud run deploy --help` 확인 후 모든 환경변수 설정 확인

## 로컬 개발 계속하기

로컬에서는 여전히 MySQL 비밀번호 기반 인증을 사용합니다:
```bash
cd WeatherStyle
export DB_HOST=localhost
export DB_PORT=3306
export DB_USER=root
export DB_PASSWORD=your_local_password
export DB_NAME=weatherstyle
unset CLOUD_SQL_CONNECTION_NAME
unset USE_IAM_AUTH

python -m venv venv
source venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload
```

---

**핵심 변경사항:**
- 이전: 비밀번호 기반 → `gcloud sql users set-password` 명령어 불필요
- 이제: IAM 기반 → Google Cloud가 자동으로 인증 토큰 관리
