import sys
sys.stdout.reconfigure(encoding='utf-8')

from fastapi import FastAPI, Depends, HTTPException, Header, File, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.requests import Request
from typing import Optional
from pydantic import BaseModel
import requests, os, uuid, json, io, random, time
from PIL import Image
from google import genai
from google.genai import types
from google.cloud import storage as gcs
from sqlalchemy.orm import Session
from dotenv import load_dotenv

# .env 파일 로드
load_dotenv()

from database import get_db, engine
from models import User, PromptTemplate, ClosetItem, Base
from auth import verify_password, hash_password, create_access_token, decode_token

# python -m uvicorn main:app --reload 파이썬 서버 가동

# DB 테이블 자동 생성 (연결 실패 시 무시)
try:
    Base.metadata.create_all(bind=engine)
    print("[DB] 테이블 생성 완료")
except Exception as e:
    print(f"[DB] 테이블 생성 실패 (나중에 수동으로 생성): {e}")

import json
class UnicodeJSONEncoder(json.JSONEncoder):
    def ensure_ascii(self) -> bool:
        return False

app = FastAPI(
    title="Weather Style",
    json_encoders={bytes: lambda v: v.decode('utf-8')}
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# API 키를 환경변수에서 읽기 (Cloud Run 배포용)
OWM_API_KEY = os.getenv("OWM_API_KEY", "REMOVED_OWM_API_KEY")
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "REMOVED_GEMINI_API_KEY")
NAVER_CLIENT_ID = os.getenv("NAVER_CLIENT_ID", "")
NAVER_CLIENT_SECRET = os.getenv("NAVER_CLIENT_SECRET", "")
NAVER_SHOPPING_URL = "https://openapi.naver.com/v1/search/shop.json"
client = genai.Client(api_key=GEMINI_API_KEY)

# Google Cloud Storage 설정
GCS_BUCKET_NAME = os.getenv("GCS_BUCKET", "weatherstyle-closet")
try:
    gcs_client = gcs.Client()
    gcs_bucket = gcs_client.bucket(GCS_BUCKET_NAME)
    print(f"[GCS] 버킷 연결 성공: {GCS_BUCKET_NAME}")
except Exception as e:
    print(f"[GCS] 경고: Cloud Storage 연결 실패 ({e}). 로컬 저장소로 폴백합니다.")
    gcs_bucket = None
    # 로컬 폴백용
    os.makedirs("uploads/closet", exist_ok=True)


# ── 요청 스키마 ──────────────────────────────────────────────────────────────

class RegisterRequest(BaseModel):
    email: str
    password: str
    name: str
    age: str = "20대"
    style: str = "캐주얼"

class LoginRequest(BaseModel):
    email: str
    password: str

class ProfileUpdateRequest(BaseModel):
    name: Optional[str] = None
    age: Optional[str] = None
    style: Optional[str] = None

class PasswordChangeRequest(BaseModel):
    current_password: str
    new_password: str

class PromptCreateRequest(BaseModel):
    name: str
    template: str
    description: Optional[str] = None

class PromptUpdateRequest(BaseModel):
    name: Optional[str] = None
    template: Optional[str] = None
    description: Optional[str] = None


# 프롬프트 템플릿에서 사용 가능한 변수 목록
PROMPT_VARIABLES = [
    "{city}", "{current_temp}", "{weather_description}",
    "{wind_speed}", "{humidity}", "{age}", "{style}",
]

# ───── 템플릿 명명 규칙 (동적 선택 시스템) ─────
# 템플릿을 생성할 때 이름에 아래 규칙을 따르면 동적으로 선택됩니다.
#
# 📋 날씨별 템플릿:
#   - "weather_맑음" : 맑은 날씨
#   - "weather_흐림" : 흐린 날씨
#   - "weather_비" : 비 오는 날씨
#   - "weather_눈" : 눈 오는 날씨
#   - "weather_안개" : 안개 낀 날씨
#
# 🌡️ 온도별 템플릿:
#   - "temp_hot" : 25도 이상 (더운 날씨)
#   - "temp_warm" : 15~25도 (따뜻한 날씨)
#   - "temp_cool" : 5~15도 (선선한 날씨)
#   - "temp_cold" : 5도 이하 (추운 날씨)
#
# 👗 스타일별 템플릿:
#   - "style_캐주얼" : 캐주얼 스타일
#   - "style_정장" : 정장 스타일
#   - "style_스포츠" : 스포츠 스타일
#   - "style_로맨틱" : 로맨틱 스타일
#
# 🔄 혼합 템플릿 (가장 구체적):
#   - "weather_비_style_캐주얼" : 비오는 캐주얼 코디
#   - "weather_눈_temp_cold" : 눈오고 추운 날씨 코디
#
# ⭐ 기본 템플릿:
#   - "all" 또는 "default" : 조건 매칭 실패 시 사용
#
# 선택 우선순위 (위에서 아래로):
# 1. 날씨 + 스타일 모두 포함
# 2. 날씨만 포함
# 3. 스타일만 포함
# 4. 온도 범위 포함
# 5. "all" 또는 "default" 템플릿
# 6. 활성 템플릿 무작위 선택 (A/B 테스팅)

# 기본 폴백 프롬프트 (DB에 활성 템플릿이 없을 때 사용)
DEFAULT_PROMPT_TEMPLATE = """오늘 {city}의 날씨는 {weather_description}이고, 기온은 {current_temp}도, 풍속은 초속 {wind_speed}m야.
이 앱의 사용자는 {age}이고, 평소 '{style}' 스타일의 옷을 즐겨 입어.

이 사용자가 오늘 같은 날씨에 학교 수업을 듣고 알바를 갈 때 입기 좋은, 실용적이면서도 센스 있는 데일리룩 코디를 추천해줘.
주어진 '{style}' 스타일에 딱 맞는 옷 조합을 제안하고, 왜 이 옷을 추천하는지 날씨와 연관 지어서 설명해줘.
답변은 친절하고 센스 있게 존댓말로 짧게 1문장 정도로 정리해줘."""


# ── 템플릿 선택 헬퍼 ────────────────────────────────────────────────────────────

def _select_best_template(
    db: Session,
    weather_description: str,
    temperature: float,
    style: str,
) -> str:
    """
    조건에 맞는 최적의 프롬프트 템플릿 선택

    템플릿 명명 규칙:
    - "weather_맑음", "weather_흐림", "weather_비" 등 — 날씨별 템플릿
    - "temp_hot", "temp_cold" 등 — 온도별 템플릿
    - "style_캐주얼", "style_정장" 등 — 스타일별 템플릿
    - "all", "default" — 모든 조건에 적용

    매칭 우선순위:
    1. 날씨 + 스타일 (가장 구체적)
    2. 날씨만, 또는 스타일만
    3. 온도 범위 (hot: >25도, warm: 15~25도, cool: 5~15도, cold: <5도)
    4. 모든 조건 (all, default)
    5. 활성 템플릿 무작위 선택 (A/B 테스팅)
    """
    try:
        active_templates = (
            db.query(PromptTemplate)
            .filter(PromptTemplate.is_active == True)
            .all()
        )
    except Exception as e:
        print(f"[템플릿 조회 실패] {e} — 기본 템플릿 사용")
        return DEFAULT_PROMPT_TEMPLATE

    if not active_templates:
        return DEFAULT_PROMPT_TEMPLATE

    # 날씨 타입 추론 (한글 날씨 설명에서)
    weather_type = "맑음"
    if any(x in weather_description for x in ["비", "rain"]):
        weather_type = "비"
    elif any(x in weather_description for x in ["눈", "snow"]):
        weather_type = "눈"
    elif any(x in weather_description for x in ["흐림", "cloud"]):
        weather_type = "흐림"
    elif any(x in weather_description for x in ["안개", "fog"]):
        weather_type = "안개"

    # 온도 범위 분류
    if temperature > 25:
        temp_range = "hot"
    elif temperature >= 15:
        temp_range = "warm"
    elif temperature >= 5:
        temp_range = "cool"
    else:
        temp_range = "cold"

    # 1단계: 날씨 + 스타일 모두 매칭
    best_match = [
        t for t in active_templates
        if f"weather_{weather_type}" in t.name.lower()
        and f"style_{style}" in t.name.lower()
    ]
    if best_match:
        return random.choice(best_match).template

    # 2단계: 날씨만 매칭
    best_match = [
        t for t in active_templates
        if f"weather_{weather_type}" in t.name.lower()
    ]
    if best_match:
        return random.choice(best_match).template

    # 3단계: 스타일만 매칭
    best_match = [
        t for t in active_templates
        if f"style_{style}" in t.name.lower()
    ]
    if best_match:
        return random.choice(best_match).template

    # 4단계: 온도 범위 매칭
    best_match = [
        t for t in active_templates
        if f"temp_{temp_range}" in t.name.lower()
    ]
    if best_match:
        return random.choice(best_match).template

    # 5단계: all/default 템플릿 찾기
    fallback = [
        t for t in active_templates
        if t.name.lower() in ["all", "default", "default_all"]
    ]
    if fallback:
        return fallback[0].template

    # 6단계: 활성 템플릿 무작위 선택 (A/B 테스팅)
    return random.choice(active_templates).template


# ── 인증 헬퍼 ────────────────────────────────────────────────────────────────

def get_current_user(
    authorization: Optional[str] = Header(None),
    db: Session = Depends(get_db),
):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="인증 토큰이 없습니다.")
    payload = decode_token(authorization.split(" ")[1])
    if not payload:
        raise HTTPException(status_code=401, detail="유효하지 않은 토큰입니다.")
    user = db.query(User).filter(User.id == int(payload["sub"])).first()
    if not user:
        raise HTTPException(status_code=401, detail="사용자를 찾을 수 없습니다.")
    return user


# ── 인증 엔드포인트 ──────────────────────────────────────────────────────────

@app.post("/auth/register")
def register(req: RegisterRequest, db: Session = Depends(get_db)):
    try:
        if db.query(User).filter(User.email == req.email).first():
            raise HTTPException(status_code=400, detail="이미 사용 중인 이메일입니다.")
        user = User(
            email=req.email,
            name=req.name,
            hashed_password=hash_password(req.password),
            age=req.age,
            style=req.style,
        )
        db.add(user)
        db.commit()
        db.refresh(user)
        return {
            "token": create_access_token(user.id),
            "name": user.name,
            "email": user.email,
            "age": user.age,
            "style": user.style,
        }
    except HTTPException:
        raise
    except Exception as e:
        print(f"[회원가입 에러] {e}")
        raise HTTPException(status_code=500, detail="서버 오류: 회원가입에 실패했습니다.")

@app.post("/auth/login")
def login(req: LoginRequest, db: Session = Depends(get_db)):
    try:
        user = db.query(User).filter(User.email == req.email).first()
        if not user or not verify_password(req.password, user.hashed_password):
            raise HTTPException(status_code=401, detail="이메일 또는 비밀번호가 올바르지 않습니다.")
        return {
            "token": create_access_token(user.id),
            "name": user.name,
            "email": user.email,
            "age": user.age,
            "style": user.style,
        }
    except HTTPException:
        raise
    except Exception as e:
        print(f"[로그인 에러] {e}")
        raise HTTPException(status_code=500, detail="서버 오류: 로그인에 실패했습니다.")

@app.get("/auth/me")
def get_me(current_user: User = Depends(get_current_user)):
    return {
        "name": current_user.name,
        "email": current_user.email,
        "age": current_user.age,
        "style": current_user.style,
    }

@app.put("/auth/profile")
def update_profile(
    req: ProfileUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if req.name is not None:
        current_user.name = req.name
    if req.age is not None:
        current_user.age = req.age
    if req.style is not None:
        current_user.style = req.style
    db.commit()
    db.refresh(current_user)
    return {
        "name": current_user.name,
        "email": current_user.email,
        "age": current_user.age,
        "style": current_user.style,
    }


@app.put("/auth/password")
def change_password(
    req: PasswordChangeRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if not verify_password(req.current_password, current_user.hashed_password):
        raise HTTPException(status_code=400, detail="현재 비밀번호가 올바르지 않습니다.")
    current_user.hashed_password = hash_password(req.new_password)
    db.commit()
    return {"message": "비밀번호가 변경되었습니다."}

@app.delete("/auth/withdraw")
def withdraw(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    db.delete(current_user)
    db.commit()
    return {"message": "회원탈퇴가 완료되었습니다."}


# ── 헬퍼 함수 ────────────────────────────────────────────────────────────────

def _get_current_season() -> str:
    """현재 계절 반환"""
    from datetime import datetime
    month = datetime.now().month
    if month in [12, 1, 2]:
        return "겨울"
    elif month in [3, 4, 5]:
        return "봄"
    elif month in [6, 7, 8]:
        return "여름"
    else:
        return "가을"

def _get_suitable_seasons(temp: float) -> list:
    """온도에 맞는 계절 추천"""
    if temp < 10:
        return ["겨울", "사계절"]
    elif temp < 15:
        return ["가을", "봄", "사계절"]
    elif temp < 20:
        return ["봄", "사계절"]
    else:
        return ["여름", "사계절"]


# ── 옷장 헬퍼 ────────────────────────────────────────────────────────────────

def _detect_clothes_in_image(image_bytes: bytes) -> list:
    """옷장 사진에서 옷들의 위치(바운딩 박스) 감지 (할당량 초과 시 빈 목록 반환)"""
    import time

    prompt = """이 옷장 사진에서 옷들을 찾아줘.
각 옷의 바운딩 박스 좌표를 JSON 배열로만 답해. 다른 말은 절대 하지 마.

이미지의 왼쪽 상단이 (0, 0)이고 오른쪽 하단이 (100, 100)이라고 가정해.
각 옷마다 [left, top, right, bottom] 백분율 좌표를 반환해.

응답 형식:
[
  [left, top, right, bottom],
  [left, top, right, bottom]
]

예: [[10, 20, 40, 70], [45, 15, 80, 65]]"""

    try:
        response = client.models.generate_content(
            model="models/gemini-2.5-flash",
            contents=[
                types.Part.from_bytes(
                    data=image_bytes,
                    mime_type="image/jpeg",
                ),
                prompt,
            ],
        )
        text = response.text.strip()
        # JSON 배열 추출
        if "[" in text and "]" in text:
            json_str = text[text.find("["):text.rfind("]")+1]
            boxes = json.loads(json_str)
            return boxes if isinstance(boxes, list) else []
        return []
    except Exception as e:
        error_str = str(e)
        if "429" in error_str or "RESOURCE_EXHAUSTED" in error_str:
            print(f"[옷 감지] API 할당량 초과 — 원본 이미지로 저장합니다.")
        else:
            print(f"[옷 감지 오류] {e}")
        return []


def _crop_image_by_box(image_bytes: bytes, box: list) -> bytes:
    """이미지를 바운딩 박스로 자르기 (백분율 좌표 → 픽셀 좌표)"""
    try:
        img = Image.open(io.BytesIO(image_bytes))
        width, height = img.size
        left, top, right, bottom = box
        # 백분율 좌표를 픽셀 좌표로 변환
        left_px = int(width * left / 100)
        top_px = int(height * top / 100)
        right_px = int(width * right / 100)
        bottom_px = int(height * bottom / 100)
        cropped = img.crop((left_px, top_px, right_px, bottom_px))
        # LANCZOS 리샘플링으로 고품질 유지
        cropped = cropped.resize(cropped.size, Image.Resampling.LANCZOS)
        output = io.BytesIO()
        # 품질 95로 높임
        cropped.save(output, format="JPEG", quality=95, optimize=False)
        return output.getvalue()
    except Exception as e:
        print(f"[이미지 자르기 오류] {e}")
        return image_bytes


def _analyze_clothing_image(image_bytes: bytes, mime_type: str) -> dict:
    """Gemini Vision으로 옷 이미지를 분석해 카테고리/색상/스타일/계절/설명 반환 (할당량 초과 시 기본값)"""
    import time

    prompt = """이 옷 사진을 분석해서 아래 JSON 형식으로만 답해줘. 다른 말은 절대 하지 마.

{
  "category": "상의/하의/아우터/신발/악세서리/원피스 중 하나",
  "color": "주요 색상 한 가지 (예: 화이트, 네이비, 블랙, 베이지)",
  "style": "캐주얼/스트릿/포멀/스포티/미니멀 중 하나",
  "season": "봄/여름/가을/겨울/사계절 중 해당하는 것",
  "description": "옷에 대한 한 줄 설명 (15자 이내)"
}"""

    for attempt in range(2):  # 최대 2회 시도
        try:
            response = client.models.generate_content(
                model="models/gemini-2.5-flash",
                contents=[
                    types.Part.from_bytes(
                        data=image_bytes,
                        mime_type=mime_type or "image/jpeg",
                    ),
                    prompt,
                ],
            )
            text = response.text.strip()
            # ```json ... ``` 블록 제거
            if "```" in text:
                text = text.split("```")[1]
                if text.startswith("json"):
                    text = text[4:]
            return json.loads(text.strip())
        except Exception as e:
            error_str = str(e)
            if "429" in error_str or "RESOURCE_EXHAUSTED" in error_str:
                print(f"[이미지 분석] API 할당량 초과 — 기본값으로 저장합니다.")
                # 할당량 초과 시 즉시 기본값 반환
                return {
                    "category": "기타",
                    "color": "알 수 없음",
                    "style": "캐주얼",
                    "season": "사계절",
                    "description": "[분석 예약됨]",
                }
            print(f"[이미지 분석 오류] 시도 {attempt + 1}/2: {e}")
            if attempt == 0:
                time.sleep(3)  # 3초 대기 후 재시도

    # 2회 모두 실패 시 기본값 반환 (업로드 자체는 성공 처리)
    print("[이미지 분석] 분석 실패 — 기본값으로 저장합니다.")
    return {
        "category": "기타",
        "color": "알 수 없음",
        "style": "캐주얼",
        "season": "사계절",
        "description": "[분석 예약됨]",
    }


def _save_image(image_bytes: bytes, filename: str, content_type: str) -> str:
    """
    이미지를 GCS에 저장 (또는 로컬 폴백)
    반환: GCS 서명된 URL 또는 공개 URL
    """
    if gcs_bucket is not None:
        try:
            blob = gcs_bucket.blob(f"closet/{filename}")
            blob.upload_from_string(image_bytes, content_type=content_type)
            # Cloud Run 이미지 서빙 엔드포인트로 리다이렉트하기 위해 GCS URL 반환
            gcs_url = f"https://storage.googleapis.com/{GCS_BUCKET_NAME}/closet/{filename}"
            print(f"[GCS] 업로드 성공: {gcs_url}")
            return gcs_url
        except Exception as e:
            print(f"[GCS] 업로드 실패 ({e}) — 로컬 저장으로 폴백합니다.")
            import traceback
            traceback.print_exc()

    # GCS 실패 시 로컬 저장 (개발/테스트용)
    local_path = f"uploads/closet/{filename}"
    os.makedirs(os.path.dirname(local_path), exist_ok=True)
    with open(local_path, "wb") as f:
        f.write(image_bytes)
    print(f"[로컬] 업로드 성공: {local_path}")
    return f"http://127.0.0.1:8000/{local_path}"


def _delete_image(image_path: str) -> None:
    """
    이미지 삭제 (GCS URL 또는 로컬 경로 모두 지원)
    """
    # GCS URL 패턴: https://storage.googleapis.com/{bucket}/closet/{filename}
    if image_path.startswith("https://storage.googleapis.com/"):
        try:
            # URL에서 filename 추출
            parts = image_path.split("/")
            filename = parts[-1]
            blob = gcs_bucket.blob(f"closet/{filename}")
            blob.delete()
            print(f"[GCS] 삭제 성공: {filename}")
        except Exception as e:
            print(f"[GCS] 삭제 실패 ({e})")

    # 로컬 경로 패턴: uploads/closet/...
    elif image_path.startswith("uploads/") or image_path.startswith("http://127.0.0.1"):
        try:
            # URL에서 경로 추출
            if image_path.startswith("http://"):
                local_path = image_path.split("8000/")[-1]
            else:
                local_path = image_path

            if os.path.exists(local_path):
                os.remove(local_path)
                print(f"[로컬] 삭제 성공: {local_path}")
        except Exception as e:
            print(f"[로컬] 삭제 실패 ({e})")


# ── 옷장 엔드포인트 ───────────────────────────────────────────────────────────

ALLOWED_MIME_TYPES = {"image/jpeg", "image/png", "image/webp", "image/heic"}

@app.post("/closet/upload")
async def upload_closet_item(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """옷 사진 업로드 → 옷 감지 → 개별 분석 → DB 저장"""
    if file.content_type not in ALLOWED_MIME_TYPES:
        raise HTTPException(status_code=400, detail="이미지 파일(jpg/png/webp)만 업로드 가능합니다.")

    image_bytes = await file.read()
    saved_items = []

    print("[옷장] 옷 감지 중...")
    boxes = _detect_clothes_in_image(image_bytes)
    print(f"[옷장] 감지된 옷: {len(boxes)}개")

    # 옷이 여러 개 감지되면 각각 자르고 분석
    if len(boxes) > 1:
        for idx, box in enumerate(boxes):
            print(f"[옷장] 옷 {idx+1}/{len(boxes)} 처리 중...")
            cropped_bytes = _crop_image_by_box(image_bytes, box)

            # 분석용 이미지는 고품질로 저장
            try:
                cropped_img = Image.open(io.BytesIO(cropped_bytes))
                hq_output = io.BytesIO()
                cropped_img.save(hq_output, format="JPEG", quality=95, optimize=False)
                hq_bytes = hq_output.getvalue()
            except:
                hq_bytes = cropped_bytes

            analysis = _analyze_clothing_image(hq_bytes, "image/jpeg")

            # 파일 저장 (GCS 또는 로컬 폴백)
            filename = f"{uuid.uuid4()}.jpg"
            image_url = _save_image(hq_bytes, filename, "image/jpeg")

            # DB 저장
            item = ClosetItem(
                user_id=current_user.id,
                image_path=image_url,
                category=analysis.get("category"),
                color=analysis.get("color"),
                style=analysis.get("style"),
                season=analysis.get("season"),
                description=analysis.get("description"),
            )
            db.add(item)
            db.commit()
            db.refresh(item)

            saved_items.append({
                "id": item.id,
                "image_url": image_url,
                "category": item.category,
                "color": item.color,
                "style": item.style,
                "season": item.season,
                "description": item.description,
                "created_at": item.created_at,
            })

        return {
            "success": True,
            "count": len(saved_items),
            "items": [
                {
                    "id": item["id"],
                    "image_url": f"/image/{item['id']}",  # 상대 경로 사용
                    "category": item["category"],
                    "color": item["color"],
                    "style": item["style"],
                    "season": item["season"],
                    "description": item["description"],
                    "created_at": item["created_at"],
                }
                for item in saved_items
            ],
            "message": f"{len(saved_items)}개의 옷을 옷장에 추가했습니다!",
        }

    # 옷이 0~1개만 감지되면 원본 이미지로 처리
    else:
        print("[옷장] 옷 개별 감지 실패 → 원본으로 저장합니다.")
        analysis = _analyze_clothing_image(image_bytes, file.content_type)

        ext = (file.filename or "img.jpg").rsplit(".", 1)[-1].lower()
        filename = f"{uuid.uuid4()}.{ext}"
        image_url = _save_image(image_bytes, filename, file.content_type)

        item = ClosetItem(
            user_id=current_user.id,
            image_path=image_url,
            category=analysis.get("category"),
            color=analysis.get("color"),
            style=analysis.get("style"),
            season=analysis.get("season"),
            description=analysis.get("description"),
        )
        db.add(item)
        db.commit()
        db.refresh(item)

        return {
            "success": True,
            "count": 1,
            "items": [{
                "id": item.id,
                "image_url": f"/image/{item.id}",  # 상대 경로 사용
                "category": item.category,
                "color": item.color,
                "style": item.style,
                "season": item.season,
                "description": item.description,
                "created_at": item.created_at,
            }],
            "message": "1개의 옷을 옷장에 추가했습니다!",
        }

@app.get("/closet")
def get_closet(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """내 옷장 전체 목록 조회"""
    items = (
        db.query(ClosetItem)
        .filter(ClosetItem.user_id == current_user.id)
        .order_by(ClosetItem.created_at.desc())
        .all()
    )
    return [
        {
            "id": item.id,
            "image_url": f"/image/{item.id}",  # 상대 경로 사용
            "category": item.category,
            "color": item.color,
            "style": item.style,
            "season": item.season,
            "description": item.description,
            "created_at": item.created_at,
        }
        for item in items
    ]

@app.get("/image/{item_id}")
async def get_closet_image(
    item_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """옷장 아이템 이미지 조회 (GCS 또는 로컬 저장소)"""
    from fastapi.responses import StreamingResponse, FileResponse

    item = db.query(ClosetItem).filter(
        ClosetItem.id == item_id,
        ClosetItem.user_id == current_user.id
    ).first()

    if not item:
        raise HTTPException(status_code=404, detail="아이템을 찾을 수 없습니다.")

    image_path = item.image_path

    # GCS URL인 경우
    if image_path.startswith("https://storage.googleapis.com/"):
        try:
            # URL에서 filename 추출
            parts = image_path.split("/")
            filename = parts[-1]
            blob = gcs_bucket.blob(f"closet/{filename}")
            image_bytes = blob.download_as_bytes()
            return StreamingResponse(
                iter([image_bytes]),
                media_type="image/jpeg"
            )
        except Exception as e:
            print(f"[이미지 서빙] GCS 읽기 실패: {e}")
            raise HTTPException(status_code=500, detail="이미지를 읽을 수 없습니다.")

    # 로컬 경로인 경우
    elif image_path.startswith("uploads/"):
        if os.path.exists(image_path):
            return FileResponse(image_path)
        else:
            raise HTTPException(status_code=404, detail="이미지 파일을 찾을 수 없습니다.")

    raise HTTPException(status_code=400, detail="지원하지 않는 이미지 형식입니다.")

@app.put("/closet/{item_id}")
def update_closet_item(
    item_id: int,
    category: Optional[str] = None,
    color: Optional[str] = None,
    style: Optional[str] = None,
    season: Optional[str] = None,
    description: Optional[str] = None,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """옷장 아이템 메타데이터 수정 (할당량 초과로 기본값으로 저장된 옷들을 정정할 수 있음)"""
    item = db.query(ClosetItem).filter(
        ClosetItem.id == item_id,
        ClosetItem.user_id == current_user.id
    ).first()

    if not item:
        raise HTTPException(status_code=404, detail="아이템을 찾을 수 없습니다.")

    # 제공된 필드만 업데이트
    if category:
        item.category = category
    if color:
        item.color = color
    if style:
        item.style = style
    if season:
        item.season = season
    if description:
        item.description = description

    db.commit()
    db.refresh(item)

    return {
        "success": True,
        "id": item.id,
        "category": item.category,
        "color": item.color,
        "style": item.style,
        "season": item.season,
        "description": item.description,
        "message": "옷 정보가 수정되었습니다."
    }

@app.delete("/closet/{item_id}")
def delete_closet_item(
    item_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """옷장 아이템 삭제 (이미지 파일도 함께 삭제)"""
    item = (
        db.query(ClosetItem)
        .filter(ClosetItem.id == item_id, ClosetItem.user_id == current_user.id)
        .first()
    )
    if not item:
        raise HTTPException(status_code=404, detail="해당 아이템을 찾을 수 없습니다.")

    # GCS 또는 로컬 파일 삭제
    _delete_image(item.image_path)

    db.delete(item)
    db.commit()
    return {"message": "삭제되었습니다."}


# ── 프롬프트 관리 엔드포인트 ─────────────────────────────────────────────────

@app.get("/admin/prompts")
def list_prompts(db: Session = Depends(get_db)):
    """모든 프롬프트 템플릿 목록 조회"""
    prompts = db.query(PromptTemplate).order_by(PromptTemplate.created_at.desc()).all()
    return {
        "prompts": [
            {
                "id": p.id, "name": p.name, "template": p.template,
                "description": p.description, "is_active": p.is_active,
                "created_at": p.created_at,
            }
            for p in prompts
        ],
        "available_variables": PROMPT_VARIABLES,
    }

@app.post("/admin/prompts")
def create_prompt(req: PromptCreateRequest, db: Session = Depends(get_db)):
    """새 프롬프트 템플릿 추가"""
    prompt = PromptTemplate(
        name=req.name,
        template=req.template,
        description=req.description,
    )
    db.add(prompt)
    db.commit()
    db.refresh(prompt)
    return {"id": prompt.id, "name": prompt.name, "is_active": prompt.is_active}

@app.put("/admin/prompts/{prompt_id}")
def update_prompt(prompt_id: int, req: PromptUpdateRequest, db: Session = Depends(get_db)):
    """프롬프트 템플릿 내용 수정"""
    prompt = db.query(PromptTemplate).filter(PromptTemplate.id == prompt_id).first()
    if not prompt:
        raise HTTPException(status_code=404, detail="템플릿을 찾을 수 없습니다.")
    if req.name is not None:
        prompt.name = req.name
    if req.template is not None:
        prompt.template = req.template
    if req.description is not None:
        prompt.description = req.description
    db.commit()
    db.refresh(prompt)
    return {"id": prompt.id, "name": prompt.name, "template": prompt.template}

@app.put("/admin/prompts/{prompt_id}/activate")
def activate_prompt(prompt_id: int, db: Session = Depends(get_db)):
    """특정 템플릿을 활성화 (기존 활성 템플릿은 자동 비활성화)"""
    prompt = db.query(PromptTemplate).filter(PromptTemplate.id == prompt_id).first()
    if not prompt:
        raise HTTPException(status_code=404, detail="템플릿을 찾을 수 없습니다.")
    db.query(PromptTemplate).update({PromptTemplate.is_active: False})
    prompt.is_active = True
    db.commit()
    db.refresh(prompt)
    return {"id": prompt.id, "name": prompt.name, "is_active": prompt.is_active}

@app.delete("/admin/prompts/{prompt_id}/deactivate")
def deactivate_prompt(prompt_id: int, db: Session = Depends(get_db)):
    """활성 템플릿 비활성화 (기본 폴백 프롬프트로 복귀)"""
    prompt = db.query(PromptTemplate).filter(PromptTemplate.id == prompt_id).first()
    if not prompt:
        raise HTTPException(status_code=404, detail="템플릿을 찾을 수 없습니다.")
    prompt.is_active = False
    db.commit()
    return {"message": f"'{prompt.name}' 비활성화 완료. 기본 프롬프트로 복귀합니다."}

@app.delete("/admin/prompts/{prompt_id}")
def delete_prompt(prompt_id: int, db: Session = Depends(get_db)):
    """프롬프트 템플릿 삭제"""
    prompt = db.query(PromptTemplate).filter(PromptTemplate.id == prompt_id).first()
    if not prompt:
        raise HTTPException(status_code=404, detail="템플릿을 찾을 수 없습니다.")
    if prompt.is_active:
        raise HTTPException(status_code=400, detail="활성 템플릿은 삭제할 수 없습니다. 먼저 비활성화해주세요.")
    db.delete(prompt)
    db.commit()
    return {"message": f"'{prompt.name}' 삭제 완료."}


# ── 날씨 + AI 추천 엔드포인트 ────────────────────────────────────────────────

@app.get("/")
def read_root():
    return {"message": "Weather Style 서버가 작동 중입니다."}

@app.get("/recommend-smart")
def get_smart_weather_outfit(
    city: str = "Seongnam",
    lat: Optional[float] = None,
    lon: Optional[float] = None,
    age: str = "20대",
    style: str = "캐주얼",
    authorization: Optional[str] = Header(None),
    db: Session = Depends(get_db),
):
    # 로그인한 사용자면 DB의 age/style 우선 사용
    if authorization and authorization.startswith("Bearer "):
        payload = decode_token(authorization.split(" ")[1])
        if payload:
            user = db.query(User).filter(User.id == int(payload["sub"])).first()
            if user:
                age = user.age
                style = user.style

    # OpenWeatherMap 날씨 조회 (좌표 우선)
    if lat is not None and lon is not None:
        weather_url = f"http://api.openweathermap.org/data/2.5/weather?lat={lat}&lon={lon}&appid={OWM_API_KEY}&units=metric&lang=kr"
    else:
        weather_url = f"http://api.openweathermap.org/data/2.5/weather?q={city}&appid={OWM_API_KEY}&units=metric&lang=kr"

    response = requests.get(weather_url)
    data = response.json()

    if response.status_code != 200:
        return {"error": "날씨 데이터를 가져오지 못했어.", "details": data}

    current_temp = data["main"]["temp"]
    weather_description = data["weather"][0]["description"]
    wind_speed = data["wind"]["speed"]
    humidity = data["main"]["humidity"]
    city = data.get("name", city)

    # 로그인 사용자의 옷장 정보 조회
    closet_text = ""
    if authorization and authorization.startswith("Bearer "):
        payload = decode_token(authorization.split(" ")[1])
        if payload:
            user_id = int(payload["sub"])
            suitable_seasons = _get_suitable_seasons(current_temp)
            closet_items = (
                db.query(ClosetItem)
                .filter(ClosetItem.user_id == user_id)
                .all()
            )

            # 온도/계절에 맞는 옷 필터링
            suitable_clothes = [
                item for item in closet_items
                if item.season in suitable_seasons
            ]

            if suitable_clothes:
                closet_text = f"\n\n【사용자의 옷장 - 오늘 날씨에 맞는 옷들】\n"
                for item in suitable_clothes[:5]:  # 최대 5개만 표시
                    closet_text += f"• {item.description} ({item.color}, {item.style})\n"
                closet_text += f"\n위 옷들 중에서 오늘 코디를 추천해주세요. 적합한 옷이 없으면 새로운 옷을 추천해도 됩니다."
            else:
                closet_text = "\n\n【사용자의 옷장】\n오늘 날씨에 맞는 옷이 없습니다. 새로운 옷을 추천해주세요."

    # 조건에 맞는 최적의 템플릿 선택 (날씨, 온도, 스타일 기반)
    raw_template = _select_best_template(db, weather_description, current_temp, style)
    try:
        prompt = raw_template.format(
            city=city,
            current_temp=current_temp,
            weather_description=weather_description,
            wind_speed=wind_speed,
            humidity=humidity,
            age=age,
            style=style,
        )
        # 옷장 정보 추가
        prompt += closet_text
    except KeyError as e:
        print(f"[프롬프트 변수 오류] {e} — 기본 템플릿으로 폴백")
        prompt = DEFAULT_PROMPT_TEMPLATE.format(
            city=city, current_temp=current_temp,
            weather_description=weather_description,
            wind_speed=wind_speed, humidity=humidity,
            age=age, style=style,
        )
        prompt += closet_text

    # AI 추천 생성 (503/429 에러 시 자동 재시도)
    import time
    ai_recommendation = None
    for attempt in range(3):
        try:
            print(f"[AI 추천] 시도 {attempt + 1}/3")
            ai_response = client.models.generate_content(
                model="models/gemini-2.5-flash",
                contents=prompt,
            )
            ai_recommendation = ai_response.text
            break
        except Exception as e:
            error_str = str(e)
            print(f"[AI 추천 오류] {e}")

            # 503(과부하), 429(할당량 초과)는 재시도할 가치 있음
            if ("503" in error_str or "429" in error_str) and attempt < 2:
                wait_time = 2 ** attempt  # 1초, 2초, 4초
                print(f"[AI 추천] {wait_time}초 후 재시도...")
                time.sleep(wait_time)
            else:
                break

    # 3회 모두 실패 시 사용자 친화적 메시지
    if not ai_recommendation:
        ai_recommendation = "AI 추천을 불러오는 중입니다. 잠시 후 새로고침해주세요."

    return {
        "city": city,
        "temperature": current_temp,
        "wind_speed": wind_speed,
        "humidity": humidity,
        "weather_status": weather_description,
        "user_profile": {"age": age, "style": style},
        "ai_recommendation": ai_recommendation,
    }


# ── 옷 조합 추천 기능 ──────────────────────────────────────────────────────

def _categorize_closet_items(items: list) -> dict:
    """옷 목록을 카테고리별로 분류"""
    categorized = {
        "tops": [],
        "bottoms": [],
        "outerwear": [],
        "shoes": [],
        "accessories": []
    }

    category_map = {
        "상의": "tops",
        "하의": "bottoms",
        "아우터": "outerwear",
        "신발": "shoes",
        "악세서리": "accessories",
        "원피스": "tops"
    }

    for item in items:
        key = category_map.get(item.category, "accessories")
        categorized[key].append(item)

    return categorized


def _format_items_for_prompt(categorized: dict) -> str:
    """분류된 옷들을 프롬프트용 텍스트로 포맷"""
    result = []

    category_names = {
        "tops": "상의",
        "bottoms": "하의",
        "outerwear": "아우터",
        "shoes": "신발",
        "accessories": "악세서리"
    }

    for key, korean_name in category_names.items():
        items = categorized.get(key, [])
        if items:
            items_text = ", ".join([
                f"{item.color} {item.description or item.category}({item.style})"
                for item in items[:3]  # 카테고리당 최대 3개만
            ])
            result.append(f"• {korean_name}: {items_text}")

    return "\n".join(result) if result else "옷장이 비어있습니다."


def _generate_outfit_recommendation_prompt(
    weather_info: dict,
    categorized_items: dict,
    user_profile: dict
) -> str:
    """옷 조합 추천 AI 프롬프트 생성"""
    items_text = _format_items_for_prompt(categorized_items)

    prompt = f"""오늘 {weather_info['city']}의 날씨는 {weather_info['weather_description']}이고,
기온은 {weather_info['temperature']}°C, 습도는 {weather_info['humidity']}%, 풍속은 {weather_info['wind_speed']}m/s야.

사용자는 {user_profile['age']}이고, 평소 '{user_profile['style']}' 스타일의 옷을 즐겨 입어.

【사용자의 옷장 - 오늘 날씨에 맞는 옷들】
{items_text}

위 옷들 중에서 오늘 날씨에 가장 잘 어울리는 완벽한 코디 조합을 추천해줘.
색상 조화, 스타일 매칭, 날씨 적응성을 모두 고려해서.
추천할 옷들의 색상과 설명을 명시적으로 언급하고, 왜 이 옷들이 좋은 조합인지 간단히 설명해줘.
답변은 존댓말로 2~3문장으로 정리해줘."""

    return prompt


def _extract_recommended_items_from_ai_response(explanation: str, categorized: dict) -> list:
    """
    AI 응답에서 추천된 옷을 추출하는 간단한 방식
    각 카테고리에서 처음 나온 항목을 선택
    """
    recommended = []

    # 각 카테고리에서 첫 번째 항목 선택 (상의, 하의, 신발은 필수)
    if categorized.get("tops"):
        recommended.append(categorized["tops"][0])

    if categorized.get("bottoms"):
        recommended.append(categorized["bottoms"][0])

    if categorized.get("outerwear") and len(recommended) < 4:
        recommended.append(categorized["outerwear"][0])

    if categorized.get("shoes") and len(recommended) < 4:
        recommended.append(categorized["shoes"][0])

    if categorized.get("accessories") and len(recommended) < 4:
        recommended.append(categorized["accessories"][0])

    return recommended[:4]  # 최대 4개


@app.get("/recommend-outfit")
def recommend_outfit(
    current_user: User = Depends(get_current_user),
    city: str = "Seoul",
    db: Session = Depends(get_db),
):
    """옷장의 옷들을 활용하여 오늘 날씨에 맞는 코디 조합 추천"""
    try:
        # 1. 날씨 정보 조회
        weather_url = f"https://api.openweathermap.org/data/2.5/weather?q={city}&appid={OWM_API_KEY}&lang=ko&units=metric"
        weather_response = requests.get(weather_url)

        if weather_response.status_code != 200:
            return {
                "success": False,
                "message": f"날씨 데이터를 조회할 수 없습니다: {city}",
                "error_code": "WEATHER_FETCH_ERROR"
            }

        data = weather_response.json()
        current_temp = data["main"]["temp"]
        humidity = data["main"]["humidity"]
        weather_description = data["weather"][0]["description"]
        wind_speed = data["wind"]["speed"]

        # 2. 사용자 옷장 조회 (계절별 필터링)
        suitable_seasons = _get_suitable_seasons(current_temp)
        closet_items = db.query(ClosetItem).filter(
            ClosetItem.user_id == current_user.id,
            (ClosetItem.season.in_(suitable_seasons + ["사계절"]))
        ).all()

        if not closet_items:
            return {
                "success": False,
                "message": "옷장에 적절한 옷이 없습니다. 먼저 옷을 추가해주세요.",
                "error_code": "NO_SUITABLE_ITEMS"
            }

        # 3. 옷 분류
        categorized = _categorize_closet_items(closet_items)

        # 4. AI 프롬프트 생성 및 요청
        prompt = _generate_outfit_recommendation_prompt(
            {
                "city": city,
                "temperature": current_temp,
                "humidity": humidity,
                "weather_description": weather_description,
                "wind_speed": wind_speed
            },
            categorized,
            {
                "age": current_user.age or "20대",
                "style": current_user.style or "캐주얼"
            }
        )

        # AI 요청 (최대 2회 재시도)
        ai_recommendation = None
        quota_exceeded = False

        for attempt in range(2):
            try:
                response = client.models.generate_content(
                    model="gemini-2.5-flash",
                    contents=prompt
                )
                ai_recommendation = response.text
                print(f"[옷 조합 추천] 성공: {city}")
                break
            except Exception as e:
                error_str = str(e)
                if "429" in error_str or "RESOURCE_EXHAUSTED" in error_str:
                    quota_exceeded = True
                    print(f"[옷 조합 추천] API 할당량 초과 - 기본 추천으로 진행합니다.")
                    break  # 할당량 초과는 재시도하지 않음
                elif attempt == 0:
                    wait_time = 2
                    print(f"[옷 조합 추천] {wait_time}초 후 재시도... ({error_str})")
                    time.sleep(wait_time)
                else:
                    print(f"[옷 조합 추천] AI 요청 실패: {error_str}")

        if not ai_recommendation:
            if quota_exceeded:
                # 할당량 초과 시: 각 카테고리에서 무작위로 선택하여 추천
                ai_recommendation = f"{city}의 {weather_description}(기온 {current_temp}°C) 날씨에 어울리는 옷들입니다.\n\n※ 현재 AI 할당량 사용 중으로 자동 분석된 추천입니다."
            else:
                ai_recommendation = "AI 추천을 불러오는 중입니다. 잠시 후 새로고침해주세요."

        # 5. 추천 옷 추출
        recommended_items = _extract_recommended_items_from_ai_response(
            ai_recommendation,
            categorized
        )

        return {
            "success": True,
            "city": city,
            "weather": {
                "temperature": current_temp,
                "humidity": humidity,
                "weather_description": weather_description,
                "wind_speed": wind_speed
            },
            "outfit": {
                "explanation": ai_recommendation,
                "items": [
                    {
                        "id": item.id,
                        "category": item.category,
                        "image_url": item.image_path,
                        "color": item.color,
                        "style": item.style,
                        "description": item.description
                    }
                    for item in recommended_items
                ]
            }
        }

    except Exception as e:
        print(f"[옷 조합 추천 에러] {str(e)}")
        import traceback
        traceback.print_exc()
        return {
            "success": False,
            "message": f"옷 조합 추천 중 오류가 발생했습니다.",
            "error_code": "OUTFIT_RECOMMENDATION_ERROR",
            "error_detail": str(e)
        }


# ── 날씨 기반 추천 상품 (네이버 쇼핑 API) ────────────────────────────────────────
@app.get("/recommend-outfit-products")
async def recommend_outfit_products(
    temperature: float,
    weather_status: str,
    lat: Optional[float] = None,
    lon: Optional[float] = None,
    city: str = "Seongnam",
):
    """
    날씨에 따라 추천 상품을 네이버 쇼핑 API에서 검색

    요청 예시: /recommend-outfit-products?temperature=15&weather_status=맑음
    응답: {
        "items": [Product, Product, ...],  # 5~8개 상품
        "theme": "🍃 선선한 날씨 · 레이어드 캐주얼"
    }
    """

    if not NAVER_CLIENT_ID or not NAVER_CLIENT_SECRET:
        return {
            "error": "네이버 API 키가 설정되지 않았습니다",
            "items": [],
            "theme": ""
        }

    # 온도에 따라 카테고리와 테마 결정
    if temperature >= 25:
        theme = "🌞 더운 날씨 · 시원한 여름 룩"
        categories = ["반팔 셔츠", "반바지", "스니커즈", "선글라스"]
    elif temperature >= 15:
        theme = "🍃 선선한 날씨 · 레이어드 캐주얼"
        categories = ["긴팔 셔츠", "청바지", "얇은 재킷", "운동화"]
    elif temperature >= 5:
        theme = "🍂 쌀쌀한 날씨 · 따뜻한 레이어링"
        categories = ["스웨터", "청바지", "코트", "부츠"]
    else:
        theme = "🧊 추운 날씨 · 두꺼운 방한 코디"
        categories = ["두꺼운 니트", "겨울 팬츠", "패딩", "겨울 부츠"]

    all_items = []

    try:
        headers = {
            "X-Naver-Client-Id": NAVER_CLIENT_ID,
            "X-Naver-Client-Secret": NAVER_CLIENT_SECRET,
        }

        # 각 카테고리별로 상품 검색
        for category_query in categories:
            params = {
                "query": category_query,
                "display": 5,
                "start": 1,
                "sort": "sim",
            }

            response = requests.get(NAVER_SHOPPING_URL, headers=headers, params=params, timeout=10)
            data = response.json()

            # 첫 번째 결과만 선택 (상의, 하의, 아우터, 신발 순서)
            if data.get("items"):
                item = data["items"][0]
                name = item.get("title", "").replace("<b>", "").replace("</b>", "")
                original_image_url = item.get("image", "")

                from urllib.parse import quote
                proxy_image_url = f"/product-image?url={quote(original_image_url, safe='')}" if original_image_url else ""

                product = {
                    "id": str(item.get("productId", str(uuid.uuid4()))),
                    "name": name,
                    "brand": item.get("brand", "미지정"),
                    "price": int(item.get("lprice", 0)),
                    "imageUrl": proxy_image_url,
                    "category": category_query.split()[0],  # "반팔 셔츠" → "반팔"
                    "sizes": ["XS", "S", "M", "L", "XL"],
                }
                all_items.append(product)

        return {
            "items": all_items,
            "theme": theme,
        }

    except requests.exceptions.Timeout:
        return {
            "error": "네이버 API 요청 타임아웃",
            "items": [],
            "theme": theme
        }
    except Exception as e:
        print(f"[날씨 기반 추천 에러] {e}")
        return {
            "error": f"추천 실패: {str(e)}",
            "items": [],
            "theme": theme
        }


# ── 상품 검색 (네이버 쇼핑 API) ────────────────────────────────────────
@app.get("/search/products")
async def search_products(
    query: str,
    category: Optional[str] = None,
    page: int = 1,
    display: int = 20,
):
    """
    네이버 쇼핑 API를 통해 상품 검색

    요청 예시: /search/products?query=셔츠&category=상의&page=1
    응답: {
        "items": [
            {
                "id": "unique_id",
                "name": "상품명",
                "brand": "브랜드",
                "price": 29900,
                "imageUrl": "https://...",
                "category": "상의",
                "sizes": ["XS", "S", "M", "L", "XL"]
            },
            ...
        ],
        "totalCount": 1000,
        "currentPage": 1
    }
    """

    if not query or not query.strip():
        return {
            "items": [],
            "totalCount": 0,
            "currentPage": 1,
            "pageSize": display,
        }

    if not NAVER_CLIENT_ID or not NAVER_CLIENT_SECRET:
        return {
            "error": "네이버 API 키가 설정되지 않았습니다",
            "items": [],
        }

    try:
        headers = {
            "X-Naver-Client-Id": NAVER_CLIENT_ID,
            "X-Naver-Client-Secret": NAVER_CLIENT_SECRET,
        }
        params = {
            "query": query,
            "display": display,
            "start": (page - 1) * display + 1,
            "sort": "sim",  # 정확도 순
        }

        response = requests.get(NAVER_SHOPPING_URL, headers=headers, params=params, timeout=10)
        data = response.json()

        # 응답 변환 (네이버 API → Product 모델)
        items = []
        for item in data.get("items", []):
            # HTML 태그 제거
            name = item.get("title", "").replace("<b>", "").replace("</b>", "")
            original_image_url = item.get("image", "")

            # 이미지 URL을 프록시로 변환 (네이버 보안 우회)
            from urllib.parse import quote
            proxy_image_url = f"/product-image?url={quote(original_image_url, safe='')}" if original_image_url else ""

            product = {
                "id": str(item.get("productId", str(uuid.uuid4()))),
                "name": name,
                "brand": item.get("brand", "미지정"),
                "price": int(item.get("lprice", 0)),
                "imageUrl": proxy_image_url,
                "category": category or "전체",
                "sizes": ["XS", "S", "M", "L", "XL"],  # 기본값
            }
            items.append(product)

        return {
            "items": items,
            "totalCount": data.get("total", 0),
            "currentPage": page,
            "pageSize": display,
        }

    except requests.exceptions.Timeout:
        return {
            "error": "네이버 API 요청 타임아웃",
            "items": [],
        }
    except Exception as e:
        print(f"[검색 에러] {e}")
        return {
            "error": f"검색 실패: {str(e)}",
            "items": [],
        }


@app.get("/recommend-outfit-products")
async def recommend_outfit_products(
    temperature: float,
    weather_status: str,
    lat: Optional[float] = None,
    lon: Optional[float] = None,
    city: str = "Seongnam",
):
    """
    날씨에 따라 추천 상품을 네이버 쇼핑 API에서 검색

    요청 예시: /recommend-outfit-products?temperature=15&weather_status=맑음
    응답: {
        "items": [Product, Product, ...],  # 5~8개 상품
        "theme": "🍃 선선한 날씨 · 레이어드 캐주얼"
    }
    """

    if not NAVER_CLIENT_ID or not NAVER_CLIENT_SECRET:
        return {
            "error": "네이버 API 키가 설정되지 않았습니다",
            "items": [],
            "theme": ""
        }

    # 온도에 따라 카테고리와 테마 결정
    if temperature >= 25:
        theme = "🌞 더운 날씨 · 시원한 여름 룩"
        categories = ["반팔 셔츠", "반바지", "스니커즈", "선글라스"]
    elif temperature >= 15:
        theme = "🍃 선선한 날씨 · 레이어드 캐주얼"
        categories = ["긴팔 셔츠", "청바지", "얇은 재킷", "운동화"]
    elif temperature >= 5:
        theme = "🍂 쌀쌀한 날씨 · 따뜻한 레이어링"
        categories = ["스웨터", "청바지", "코트", "부츠"]
    else:
        theme = "🧊 추운 날씨 · 두꺼운 방한 코디"
        categories = ["두꺼운 니트", "겨울 팬츠", "패딩", "겨울 부츠"]

    all_items = []

    try:
        headers = {
            "X-Naver-Client-Id": NAVER_CLIENT_ID,
            "X-Naver-Client-Secret": NAVER_CLIENT_SECRET,
        }

        # 각 카테고리별로 상품 검색
        for category_query in categories:
            params = {
                "query": category_query,
                "display": 5,
                "start": 1,
                "sort": "sim",
            }

            response = requests.get(NAVER_SHOPPING_URL, headers=headers, params=params, timeout=10)
            data = response.json()

            # 첫 번째 결과만 선택 (상의, 하의, 아우터, 신발 순서)
            if data.get("items"):
                item = data["items"][0]
                name = item.get("title", "").replace("<b>", "").replace("</b>", "")
                original_image_url = item.get("image", "")

                from urllib.parse import quote
                proxy_image_url = f"/product-image?url={quote(original_image_url, safe='')}" if original_image_url else ""

                product = {
                    "id": str(item.get("productId", str(uuid.uuid4()))),
                    "name": name,
                    "brand": item.get("brand", "미지정"),
                    "price": int(item.get("lprice", 0)),
                    "imageUrl": proxy_image_url,
                    "category": category_query.split()[0],  # "반팔 셔츠" → "반팔"
                    "sizes": ["XS", "S", "M", "L", "XL"],
                }
                all_items.append(product)

        return {
            "items": all_items,
            "theme": theme,
        }

    except requests.exceptions.Timeout:
        return {
            "error": "네이버 API 요청 타임아웃",
            "items": [],
            "theme": theme
        }
    except Exception as e:
        print(f"[날씨 기반 추천 에러] {e}")
        return {
            "error": f"추천 실패: {str(e)}",
            "items": [],
            "theme": theme
        }


# ── 이미지 프록시 (네이버 쇼핑 이미지 직접 로드 우회) ────────────────────
@app.get("/product-image")
async def proxy_image(url: str):
    """
    외부 이미지를 프록시로 제공

    요청 예시: /image/proxy?url=https://shopping-phinf.pstatic.net/main_5330439/...
    """
    if not url:
        return {"error": "URL이 필요합니다"}

    try:
        # User-Agent 헤더 추가 (네이버 서버가 봇 차단 안 함)
        headers = {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
        }

        response = requests.get(url, headers=headers, timeout=10)
        response.raise_for_status()

        # 이미지 데이터를 직접 반환
        from fastapi.responses import StreamingResponse
        return StreamingResponse(
            iter([response.content]),
            media_type=response.headers.get("content-type", "image/jpeg"),
            headers={
                "Cache-Control": "public, max-age=86400",  # 24시간 캐시
            }
        )
    except Exception as e:
        print(f"[이미지 프록시 에러] {e}")
        return {"error": f"이미지 로드 실패: {str(e)}"}


# ── 관리자 초기화 (한 번만 실행) ────────────────────────────────────────
@app.post("/admin/init-db")
def init_database(db: Session = Depends(get_db)):
    try:
        Base.metadata.create_all(bind=engine)
        return {"status": "success", "message": "데이터베이스 테이블 생성 완료"}
    except Exception as e:
        print(f"[DB 초기화 에러] {e}")
        return {"status": "error", "message": f"초기화 실패: {str(e)}"}
