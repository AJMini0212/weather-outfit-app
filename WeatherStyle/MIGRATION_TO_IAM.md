# Cloud SQL 비밀번호 → IAM 인증 마이그레이션

## 문제점 (이전)
❌ `gcloud sql users set-password` 명령어가 실제로 비밀번호를 변경하지 않음  
❌ 환경변수의 비밀번호 ≠ 실제 Cloud SQL DB 비밀번호 → "Access denied (1045)" 에러  
❌ 비밀번호 동기화 실패로 인한 배포 반복 문제

## 해결책 (IAM 인증)
✅ **비밀번호를 완전히 제거**하고 Google Cloud IAM 사용  
✅ Cloud Run이 기본 서비스 계정의 **자동 인증 토큰** 사용  
✅ 비밀번호 동기화 문제 완전 해결  

## 변경된 파일

### 1. `database.py` (수정됨)
- IAM 인증 모드 추가: `USE_IAM_AUTH=true` 환경변수로 활성화
- `cloud_sql_python_connector` 라이브러리 사용
- 로컬 개발: 여전히 비밀번호 기반 (변경 없음)
- Cloud Run: IAM 기반 (새로운 방식)

### 2. `requirements.txt` (수정됨)
```
+ cloud-sql-python-connector[pymysql]==1.4.5
+ google-cloud-sql-connector==1.4.5
```

### 3. `DEPLOY_IAM.md` (새로 생성)
Cloud Run 배포 단계별 가이드 — 이 파일을 따라하면 됨

## 로컬에서 계속 개발하려면

**아무것도 바꿀 필요 없음!**
```bash
cd WeatherStyle
python -m venv venv
source venv/bin/activate
pip install -r requirements.txt

# 로컬 MySQL 설정
export DB_HOST=localhost
export DB_USER=root
export DB_PASSWORD=your_local_db_password
export DB_NAME=weatherstyle
# CLOUD_SQL_CONNECTION_NAME은 설정하지 않음

uvicorn main:app --reload
```

## Cloud Run 배포하려면

**`DEPLOY_IAM.md` 파일을 따라하기**

핵심 명령 (모든 환경변수를 정확히 설정해야 함):
```bash
gcloud run deploy weatherstyle-backend \
  --image ${IMAGE} \
  --region asia-northeast3 \
  --allow-unauthenticated \
  --service-account ${SERVICE_ACCOUNT} \
  --add-cloudsql-instances ${CLOUD_SQL_CONNECTION_NAME} \
  --set-env-vars \
    CLOUD_SQL_CONNECTION_NAME=${CLOUD_SQL_CONNECTION_NAME},\
    DB_USER=root,\
    DB_NAME=weatherstyle,\
    USE_IAM_AUTH=true,\
    ... (API 키들)
```

## 체크리스트

Cloud Run 배포 전에 확인할 사항:

- [ ] GCP 프로젝트 생성 완료
- [ ] Cloud SQL 인스턴스 생성 완료 (`weatherstyle-db`)
- [ ] Cloud Storage 버킷 생성 완료 (`weatherstyle-closet`)
- [ ] Artifact Registry 저장소 생성 완료
- [ ] Cloud Run 서비스 계정 확인 (또는 생성)
- [ ] IAM 역할 부여: Cloud SQL Client 권한 부여됨
- [ ] Docker 이미지 빌드 및 푸시 완료
- [ ] `DEPLOY_IAM.md` 단계별 실행 완료
- [ ] Cloud Run 배포 성공 확인
- [ ] Flutter 앱 API URL 업데이트: `https://YOUR_CLOUD_RUN_URL`

## 기술 세부사항

### 로컬 (localhost)
```
Flask/FastAPI
    ↓ TCP 연결
MySQL (localhost:3306)
    ↑ 비밀번호 인증
```

### Cloud (Cloud Run + Cloud SQL)
```
Cloud Run
    ↓ IAM 인증 토큰 (Service Account)
Cloud SQL (Private IP)
    ↑ 토큰 검증 + 연결 승인
```

## 문제 해결

**Q: 로컬에서 "ModuleNotFoundError: No module named 'cloud_sql_python_connector'"**  
A: `pip install -r requirements.txt` 다시 실행

**Q: Cloud Run 배포 후 "Access denied"**  
A: IAM 권한 확인: `gcloud projects get-iam-policy YOUR_PROJECT_ID`

**Q: "CLOUD_SQL_CONNECTION_NAME 설정 안 함"**  
A: 이 환경변수를 설정하지 않으면 자동으로 로컬 TCP 연결로 폴백됨 (로컬 개발 시 OK)

---

**처음 배포 시:**  
`DEPLOY_IAM.md`를 차근차근 따라하면 모든 문제가 해결됩니다! 🚀
