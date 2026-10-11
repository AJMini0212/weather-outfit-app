#!/bin/bash
#
# ⚠️  사용 중지 (RETIRED)
#
# 이 프로젝트는 더 이상 Google Cloud 에 배포하지 않습니다.
# 백엔드는 로컬에서 실행합니다:
#     cd WeatherStyle && ./run_local.ps1       (Windows PowerShell)
#     cd WeatherStyle && uvicorn main:app --reload
#
# 아래 내용은 Cloud Run 을 다시 쓰게 될 경우를 위한 참고용으로만 남겨 둡니다.
# 현재 코드는 Cloud SQL/Cloud Storage 를 사용하지 않으므로 그대로 실행하면 동작하지 않습니다.
#
exit 1


set -e

echo "================================"
echo "🚀 Cloud Run 배포 시작"
echo "================================"

# 비밀값은 WeatherStyle/.env 에서 읽습니다 (.env 는 gitignore 대상).
# 최초 1회: cp WeatherStyle/.env.example WeatherStyle/.env 후 실제 값 채우기
ENV_FILE="$(dirname "$0")/WeatherStyle/.env"
if [ ! -f "$ENV_FILE" ]; then
  echo "❌ $ENV_FILE 가 없습니다. .env.example 을 복사해 값을 채우세요."
  exit 1
fi
set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

# 필수 환경변수 검증
MISSING=""
for VAR in DB_USER DB_PASSWORD DB_NAME GCS_BUCKET OWM_API_KEY GEMINI_API_KEY            NAVER_CLIENT_ID NAVER_CLIENT_SECRET JWT_SECRET_KEY; do
  if [ -z "${!VAR}" ]; then
    MISSING="$MISSING $VAR"
  fi
done
if [ -n "$MISSING" ]; then
  echo "❌ 다음 환경변수가 비어 있습니다:$MISSING"
  exit 1
fi

# 프로젝트 설정
gcloud config set project weatherstyle-app

# 배포
echo ""
echo "🔨 Cloud Run 서비스 배포 중..."
gcloud run deploy weatherstyle-backend   --image asia-northeast3-docker.pkg.dev/weatherstyle-app/weatherstyle-repo/backend:latest   --platform managed   --region asia-northeast3   --allow-unauthenticated   --add-cloudsql-instances weatherstyle-app:asia-northeast3:weatherstyle-db   --set-env-vars "^@^DB_USER=$DB_USER@DB_PASSWORD=$DB_PASSWORD@DB_NAME=$DB_NAME@GCS_BUCKET=$GCS_BUCKET@CLOUD_SQL_CONNECTION_NAME=weatherstyle-app:asia-northeast3:weatherstyle-db@OWM_API_KEY=$OWM_API_KEY@GEMINI_API_KEY=$GEMINI_API_KEY@NAVER_CLIENT_ID=$NAVER_CLIENT_ID@NAVER_CLIENT_SECRET=$NAVER_CLIENT_SECRET@JWT_SECRET_KEY=$JWT_SECRET_KEY"

echo ""
echo "================================"
echo "✅ 배포 완료!"
echo "================================"
echo ""
echo "📍 서비스 URL 확인:"
gcloud run services describe weatherstyle-backend   --region asia-northeast3   --format='value(status.url)'
