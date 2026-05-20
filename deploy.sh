#!/bin/bash

set -e

echo "================================"
echo "🚀 Cloud Run 배포 시작"
echo "================================"

# 프로젝트 설정
gcloud config set project weatherstyle-app

# 배포
echo ""
echo "🔨 Cloud Run 서비스 배포 중..."
gcloud run deploy weatherstyle-backend \
  --image asia-northeast3-docker.pkg.dev/weatherstyle-app/weatherstyle-repo/backend:latest \
  --platform managed \
  --region asia-northeast3 \
  --allow-unauthenticated \
  --add-cloudsql-instances weatherstyle-app:asia-northeast3:weatherstyle-db \
  --set-env-vars \
    DB_USER=admin,\
DB_PASSWORD="",\
DB_NAME=weatherstyle,\
GCS_BUCKET=weatherstyle-closet,\
CLOUD_SQL_CONNECTION_NAME=weatherstyle-app:asia-northeast3:weatherstyle-db,\
OWM_API_KEY=REMOVED_OWM_API_KEY,\
GEMINI_API_KEY=REMOVED_GEMINI_API_KEY,\
JWT_SECRET_KEY=weatherstyle-secret-key

echo ""
echo "================================"
echo "✅ 배포 완료!"
echo "================================"
echo ""
echo "📍 서비스 URL 확인:"
gcloud run services describe weatherstyle-backend \
  --region asia-northeast3 \
  --format='value(status.url)'
