import sys
sys.stdout.reconfigure(encoding='utf-8')

from fastapi import FastAPI, Depends, HTTPException, Header, File, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.requests import Request
from typing import Optional
from pydantic import BaseModel
import requests, os, uuid, json, io, random, time, re, hashlib, math, html
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import quote
from PIL import Image
from google import genai
from google.genai import types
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
    # create_all 은 기존 테이블에 새 컬럼을 추가하지 않으므로, 나중에 생긴 컬럼은 여기서 보강한다
    from sqlalchemy import inspect as _sa_inspect, text as _sa_text
    _user_cols = {c["name"] for c in _sa_inspect(engine).get_columns("users")}
    if "gender" not in _user_cols:
        with engine.begin() as _conn:
            _conn.execute(_sa_text("ALTER TABLE users ADD COLUMN gender VARCHAR(10)"))
        print("[DB] users.gender 컬럼 추가")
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

# API 키는 환경변수에서만 읽기 (.env)
# 소스에 키를 하드코딩하지 말 것 - 커밋되면 git 히스토리에 영구히 남습니다.
OWM_API_KEY = os.getenv("OWM_API_KEY", "")
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "")

# 필수 키 누락 시 기동 단계에서 바로 알 수 있도록 경고
# (상품 공급원 키는 아래 Provider 어댑터 섹션에서 별도로 다룬다)
for _name, _value in [
    ("OWM_API_KEY", OWM_API_KEY),
    ("GEMINI_API_KEY", GEMINI_API_KEY),
]:
    if not _value:
        print(f"[ENV] 경고: {_name} 가 설정되지 않았습니다. .env 를 확인하세요.")

# 관리자 API(/admin/*) 보호용 키. 비워 두면 관리자 API 는 항상 403 으로 막힌다
# (외부 공개 시 누구나 프롬프트를 바꾸거나 지우지 못하게 하기 위함).
ADMIN_TOKEN = os.getenv("ADMIN_TOKEN", "")
if not ADMIN_TOKEN:
    print("[ENV] 안내: ADMIN_TOKEN 이 없어 /admin 관리자 API 가 비활성화됩니다.")


def require_admin(x_admin_token: Optional[str] = Header(None)):
    """관리자 API 의존성. 요청 헤더 X-Admin-Token 이 ADMIN_TOKEN 과 같아야 통과한다."""
    import secrets
    if not ADMIN_TOKEN:
        raise HTTPException(status_code=403, detail="관리자 API 가 비활성화되어 있습니다. (.env 의 ADMIN_TOKEN)")
    if not x_admin_token or not secrets.compare_digest(x_admin_token, ADMIN_TOKEN):
        raise HTTPException(status_code=403, detail="관리자 권한이 없습니다.")


client = genai.Client(api_key=GEMINI_API_KEY)

# 옷장 이미지 저장소 (로컬 파일시스템)
# main.py 위치 기준 절대 경로로 잡아 작업 디렉터리에 영향받지 않게 한다.
UPLOAD_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "uploads", "closet")
os.makedirs(UPLOAD_DIR, exist_ok=True)
print(f"[저장소] 옷장 이미지 경로: {UPLOAD_DIR}")


# ── 요청 스키마 ──────────────────────────────────────────────────────────────

class RegisterRequest(BaseModel):
    email: str
    password: str
    name: str
    age: str = "20대"
    style: str = "캐주얼"
    gender: Optional[str] = None  # "남성" / "여성" / None

class LoginRequest(BaseModel):
    email: str
    password: str

class ProfileUpdateRequest(BaseModel):
    name: Optional[str] = None
    age: Optional[str] = None
    style: Optional[str] = None
    gender: Optional[str] = None  # "" 를 보내면 '선택 안 함'으로 지운다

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


# ── 규칙 기반 추천 (Gemini 호출 실패 시 폴백) ──────────────────────────────────
# 기온 구간별 권장 복장. 기상청 체감온도 가이드와 일반적인 옷차림 기준을 따름.
_TEMP_OUTFIT_RULES = [
    (28, "민소매나 반팔에 얇은 린넨 소재를 더해 통기성을 확보하세요"),
    (23, "반팔 티셔츠에 얇은 면바지나 반바지가 적당합니다"),
    (20, "얇은 셔츠나 긴팔 티셔츠에 가벼운 면바지를 입으세요"),
    (17, "얇은 니트나 가디건을 겉옷으로 하나 챙기세요"),
    (12, "자켓이나 트렌치코트에 긴팔을 받쳐 입으세요"),
    (9, "두꺼운 자켓이나 야상에 니트를 겹쳐 입으세요"),
    (5, "코트에 니트와 기모 바지로 보온에 신경 쓰세요"),
    (-100, "패딩이나 두꺼운 코트에 목도리와 장갑까지 준비하세요"),
]


def _rule_based_recommendation(
    city: str,
    current_temp: float,
    weather_description: str,
    wind_speed: float,
    humidity: int,
    style: str,
) -> str:
    """Gemini 를 쓸 수 없을 때 기온·날씨·풍속·습도로 만드는 대체 추천 문구."""
    outfit = next(
        advice for threshold, advice in _TEMP_OUTFIT_RULES if current_temp >= threshold
    )

    extras = []
    desc = weather_description or ""
    if any(k in desc for k in ("비", "소나기", "뇌우")):
        extras.append("비 예보가 있어 우산과 방수되는 신발을 챙기면 좋습니다")
    elif "눈" in desc:
        extras.append("눈이 예상되니 미끄럽지 않은 신발을 신으세요")
    if wind_speed >= 7:
        extras.append(f"풍속이 초속 {wind_speed}m로 강해 바람막이가 도움이 됩니다")
    if humidity >= 80 and current_temp >= 23:
        extras.append("습도가 높아 땀 흡수가 잘 되는 소재를 추천합니다")
    elif humidity <= 30:
        extras.append("공기가 건조하니 정전기가 적은 소재가 좋습니다")

    parts = [
        f"{city}은(는) 현재 {weather_description}, 기온 {current_temp}°C입니다.",
        f"{style} 스타일이라면 {outfit}.",
    ]
    parts.extend(f"{e}." for e in extras)
    parts.append("※ AI 추천을 사용할 수 없어 날씨 기준으로 안내했습니다.")
    return " ".join(parts)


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

_GENDERS = ("남성", "여성")


def _normalize_gender(value: Optional[str]) -> Optional[str]:
    return value if value in _GENDERS else None


def _user_payload(user: User) -> dict:
    return {
        "name": user.name,
        "email": user.email,
        "age": user.age,
        "style": user.style,
        "gender": user.gender,
    }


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
            gender=_normalize_gender(req.gender),
        )
        db.add(user)
        db.commit()
        db.refresh(user)
        return {"token": create_access_token(user.id), **_user_payload(user)}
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
        return {"token": create_access_token(user.id), **_user_payload(user)}
    except HTTPException:
        raise
    except Exception as e:
        print(f"[로그인 에러] {e}")
        raise HTTPException(status_code=500, detail="서버 오류: 로그인에 실패했습니다.")

@app.get("/auth/me")
def get_me(current_user: User = Depends(get_current_user)):
    return _user_payload(current_user)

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
    if req.gender is not None:
        current_user.gender = _normalize_gender(req.gender)
    db.commit()
    db.refresh(current_user)
    return _user_payload(current_user)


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


def _resolve_image_path(stored_path: str) -> Optional[str]:
    """
    DB에 저장된 image_path 를 실제 파일 경로로 변환.
    저장 형식은 'uploads/closet/<파일명>' 이며, 디렉터리 탈출을 막기 위해
    파일명만 취해 UPLOAD_DIR 아래로 결합한다. 해석 불가 시 None.
    """
    if not stored_path:
        return None
    filename = os.path.basename(stored_path.replace("\\", "/"))
    if not filename:
        return None
    return os.path.join(UPLOAD_DIR, filename)


def _save_image(image_bytes: bytes, filename: str, content_type: str) -> str:
    """
    옷장 이미지를 로컬 파일시스템에 저장.
    반환: DB에 기록할 상대 경로 ('uploads/closet/<파일명>')
    """
    abs_path = os.path.join(UPLOAD_DIR, filename)
    with open(abs_path, "wb") as f:
        f.write(image_bytes)
    print(f"[저장소] 업로드 성공: {abs_path}")
    return f"uploads/closet/{filename}"


def _delete_image(image_path: str) -> None:
    """옷장 이미지 파일 삭제. 이미 없거나 경로가 깨져 있으면 조용히 넘어간다."""
    local_path = _resolve_image_path(image_path)
    if not local_path:
        return
    try:
        if os.path.exists(local_path):
            os.remove(local_path)
            print(f"[저장소] 삭제 성공: {local_path}")
    except Exception as e:
        print(f"[저장소] 삭제 실패 ({e})")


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

            # 파일 저장 (로컬 저장소)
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
    token: Optional[str] = None,
    authorization: Optional[str] = Header(None),
    db: Session = Depends(get_db),
):
    """옷장 아이템 이미지 조회 (로컬 저장소).
    <img> 태그로 로드되므로 Authorization 헤더 대신 ?token= 쿼리도 허용한다."""
    from fastapi.responses import FileResponse

    # 토큰: Authorization 헤더 우선, 없으면 쿼리 파라미터(token)에서 읽음
    raw_token = None
    if authorization and authorization.startswith("Bearer "):
        raw_token = authorization.split(" ")[1]
    elif token:
        raw_token = token
    if not raw_token:
        raise HTTPException(status_code=401, detail="인증 토큰이 없습니다.")
    payload = decode_token(raw_token)
    if not payload:
        raise HTTPException(status_code=401, detail="유효하지 않은 토큰입니다.")
    user_id = int(payload["sub"])

    item = db.query(ClosetItem).filter(
        ClosetItem.id == item_id,
        ClosetItem.user_id == user_id
    ).first()

    if not item:
        raise HTTPException(status_code=404, detail="아이템을 찾을 수 없습니다.")

    local_path = _resolve_image_path(item.image_path)
    if not local_path or not os.path.exists(local_path):
        # 과거 Cloud Storage 에 올렸던 항목은 로컬에 파일이 없다.
        print(f"[이미지 서빙] 파일 없음: {item.image_path}")
        raise HTTPException(status_code=404, detail="이미지 파일을 찾을 수 없습니다.")

    return FileResponse(local_path)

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

    # 로컬 이미지 파일 삭제
    _delete_image(item.image_path)

    db.delete(item)
    db.commit()
    return {"message": "삭제되었습니다."}


# ── 프롬프트 관리 엔드포인트 ─────────────────────────────────────────────────

@app.get("/admin/prompts", dependencies=[Depends(require_admin)])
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

@app.post("/admin/prompts", dependencies=[Depends(require_admin)])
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

@app.put("/admin/prompts/{prompt_id}", dependencies=[Depends(require_admin)])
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

@app.put("/admin/prompts/{prompt_id}/activate", dependencies=[Depends(require_admin)])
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

@app.delete("/admin/prompts/{prompt_id}/deactivate", dependencies=[Depends(require_admin)])
def deactivate_prompt(prompt_id: int, db: Session = Depends(get_db)):
    """활성 템플릿 비활성화 (기본 폴백 프롬프트로 복귀)"""
    prompt = db.query(PromptTemplate).filter(PromptTemplate.id == prompt_id).first()
    if not prompt:
        raise HTTPException(status_code=404, detail="템플릿을 찾을 수 없습니다.")
    prompt.is_active = False
    db.commit()
    return {"message": f"'{prompt.name}' 비활성화 완료. 기본 프롬프트로 복귀합니다."}

@app.delete("/admin/prompts/{prompt_id}", dependencies=[Depends(require_admin)])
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

@app.get("/healthz")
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

    response = requests.get(weather_url, timeout=10)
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

    # 3회 모두 실패(키 없음·할당량·네트워크) 시 규칙 기반 추천으로 폴백
    if not ai_recommendation:
        print("[AI 추천] Gemini 사용 불가 — 규칙 기반 추천으로 폴백")
        ai_recommendation = _rule_based_recommendation(
            city=city,
            current_temp=current_temp,
            weather_description=weather_description,
            wind_speed=wind_speed,
            humidity=humidity,
            style=style,
        )

    return {
        "city": city,
        "temperature": current_temp,
        "feels_like": data["main"].get("feels_like"),
        "wind_speed": wind_speed,
        "humidity": humidity,
        "pressure": data["main"].get("pressure"),
        "visibility": data.get("visibility"),  # 미터 단위, 최대 10000
        "air_quality": _fetch_air_quality(data.get("coord") or {}),
        "weather_status": weather_description,
        "user_profile": {"age": age, "style": style},
        "ai_recommendation": ai_recommendation,
    }


def _fetch_air_quality(coord: dict) -> Optional[dict]:
    """OpenWeatherMap 대기오염 API. aqi 는 1(좋음)~5(매우 나쁨) 등급이고 실패하면 None."""
    lat, lon = coord.get("lat"), coord.get("lon")
    if lat is None or lon is None or not OWM_API_KEY:
        return None
    try:
        res = requests.get(
            "http://api.openweathermap.org/data/2.5/air_pollution",
            params={"lat": lat, "lon": lon, "appid": OWM_API_KEY},
            timeout=5,
        )
        item = (res.json().get("list") or [{}])[0]
        aqi = item.get("main", {}).get("aqi")
        if aqi is None:
            return None
        return {"aqi": aqi, "pm2_5": item.get("components", {}).get("pm2_5"),
                "pm10": item.get("components", {}).get("pm10")}
    except Exception as e:
        print(f"[대기질] 조회 실패: {e}")
        return None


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
            # 할당량 초과·키 없음·네트워크 오류 모두 규칙 기반 추천으로 폴백.
            # 아래 _extract_recommended_items_from_ai_response 가 이 문구에서
            # 옷을 추려내므로, 폴백 문구에도 날씨 맥락이 담겨야 한다.
            reason = "할당량 초과" if quota_exceeded else "Gemini 사용 불가"
            print(f"[옷 조합 추천] {reason} — 규칙 기반 추천으로 폴백")
            ai_recommendation = _rule_based_recommendation(
                city=city,
                current_temp=current_temp,
                weather_description=weather_description,
                wind_speed=wind_speed,
                humidity=humidity,
                style=current_user.style or "캐주얼",
            )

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


# ── 상품 데이터 공급원(Provider) 어댑터 ────────────────────────────────────────
#
# 네이버 쇼핑 검색 API(/v1/search/shop.json)는 2026-07-31 자로 완전히 종료되었고
# NAVER API HUB 이관 대상에서도 제외되어 공식 대체 API가 없다.
# (같은 키로 블로그·백과 검색은 정상 동작하지만 shop.json 만 404 SE05 를 반환한다.)
#
# 그래서 상품 조회를 공급원별 어댑터로 분리했다. 공급원을 바꿀 때는 아래
# _search_<이름>() 을 하나 추가하고 _PROVIDERS 에 등록하면 되고, 엔드포인트는
# _provider_search() 가 돌려주는 공통 형식만 의존한다.
#
# 공통 형식: {"id", "name", "brand", "price", "image_url"}
#
# 선택 방법: PRODUCT_API_PROVIDER 환경변수(11st 등). 미지정이면 발급된 키로 자동 판단.

PRODUCT_API_PROVIDER = os.getenv("PRODUCT_API_PROVIDER", "").strip().lower()

# 11번가 상품검색 API: 쿼리 파라미터로 key 전달, 응답은 XML
ELEVENST_API_KEY = os.getenv("ELEVENST_API_KEY", "").strip()
ELEVENST_URL = "http://openapi.11st.co.kr/openapi/OpenApiService.tmall"

# ── 네이버 검색 API (이미지·지역·오타변환) ───────────────────────────────────
# 쇼핑 검색(shop)만 종료됐고 나머지 검색 API 는 기존 개발자센터 키로 계속 동작한다.
NAVER_CLIENT_ID = os.getenv("NAVER_CLIENT_ID", "").strip()
NAVER_CLIENT_SECRET = os.getenv("NAVER_CLIENT_SECRET", "").strip()
NAVER_SEARCH_BASE = "https://openapi.naver.com/v1/search"

_TAG_RE = re.compile(r"</?b>")


def _clean_text(text: str) -> str:
    """네이버 검색 결과 텍스트 정리.

    제목에는 <b> 강조 태그와 HTML 엔티티가 함께 들어온다.
    (예: 'H&amp;M 판교점' → 'H&M 판교점')
    """
    return html.unescape(_TAG_RE.sub("", text or "")).strip()


def _naver_search(path: str, **params) -> Optional[dict]:
    """네이버 검색 API 호출. 키가 없거나 실패하면 None."""
    if not (NAVER_CLIENT_ID and NAVER_CLIENT_SECRET):
        return None
    headers = {
        "X-Naver-Client-Id": NAVER_CLIENT_ID,
        "X-Naver-Client-Secret": NAVER_CLIENT_SECRET,
    }
    try:
        response = requests.get(
            f"{NAVER_SEARCH_BASE}/{path}.json",
            headers=headers, params=params, timeout=10,
        )
        if response.status_code != 200:
            print(f"[네이버 {path}] HTTP {response.status_code}: {response.text[:120]}")
            return None
        return response.json()
    except Exception as e:
        print(f"[네이버 {path}] 호출 실패: {e}")
        return None


def _correct_typo(query: str) -> str:
    """오타 변환 API 로 검색어를 교정. 교정 결과가 없으면 원문 그대로."""
    data = _naver_search("errata", query=query)
    if not data:
        return query
    fixed = (data.get("errata") or "").strip()
    return fixed or query


def _search_image(query: str, size: int, start: int) -> tuple[list, int]:
    """네이버 이미지 검색으로 코디 룩북용 이미지를 가져온다.

    가격·구매 링크가 없으므로 price 는 0 이고, source_url 로 출처 페이지를 넘긴다.
    같은 이미지가 중복으로 오는 경우가 많아 thumbnail 기준으로 중복을 제거한다.
    """
    size = max(1, min(size, 100))  # 이미지 검색 display 상한
    data = _naver_search(
        "image", query=query, display=size, start=max(start, 1),
        sort="sim", filter="large",
    )
    if not data:
        return [], 0

    items, seen = [], set()
    for it in data.get("items") or []:
        thumb = it.get("thumbnail") or it.get("link") or ""
        if not thumb or thumb in seen:
            continue
        seen.add(thumb)
        # 이미지 검색의 link 는 '출처 페이지'가 아니라 원본(고화질) 이미지 URL 이다.
        full_image = it.get("link", "")
        # 쇼핑 이미지 제목은 "상품명 : 판매자" 형태로 오는 경우가 많아 분리한다.
        title = _clean_text(it.get("title"))
        name, _, seller = title.rpartition(" : ")
        if not name:
            name, seller = title, ""
        items.append({
            # 이미지 검색은 상품 ID가 없어 이미지 URL 해시로 안정적인 id 를 만든다
            # (장바구니에서 같은 항목이 중복 추가되지 않도록)
            "id": hashlib.md5(full_image.encode("utf-8")).hexdigest()[:16],
            "name": name,
            "brand": seller,
            "price": 0,
            "image_url": thumb,
            "full_image_url": full_image,
        })
    return items, int(data.get("total") or len(items))


def _search_11st(query: str, size: int, start: int) -> tuple[list, int]:
    """11번가 상품검색. start 는 1-base 레코드 번호이므로 페이지 번호로 환산한다."""
    import xml.etree.ElementTree as ET

    size = max(1, min(size, 200))  # 11번가 pageSize 상한
    page_num = (max(start, 1) - 1) // size + 1
    params = {
        "key": ELEVENST_API_KEY,
        "apiCode": "ProductSearch",
        "keyword": query,
        "pageNum": page_num,
        "pageSize": size,
    }
    response = requests.get(ELEVENST_URL, params=params, timeout=10)
    response.encoding = response.encoding or "utf-8"
    root = ET.fromstring(response.text)

    def text(node, tag, default=""):
        found = node.find(tag)
        return (found.text or default).strip() if found is not None and found.text else default

    items = []
    for product in root.iter("Product"):
        image_url = text(product, "ProductImage")
        if not image_url:
            continue
        # SalePrice(할인가) 우선, 없으면 ProductPrice
        raw_price = text(product, "SalePrice") or text(product, "ProductPrice") or "0"
        try:
            price = int(re.sub(r"[^0-9]", "", raw_price) or 0)
        except ValueError:
            price = 0
        items.append({
            "id": text(product, "ProductCode") or str(uuid.uuid4()),
            "name": text(product, "ProductName"),
            "brand": text(product, "Seller", "미지정"),
            "price": price,
            "image_url": image_url,
        })

    total_node = root.find(".//TotalCount")
    try:
        total = int(total_node.text) if total_node is not None and total_node.text else len(items)
    except ValueError:
        total = len(items)
    return items, total


def _search_naver(query: str, size: int, start: int) -> tuple[list, int]:
    """(종료됨) 네이버 쇼핑 검색 API. 2026-07-31 이후 404 SE05 를 반환한다."""
    raise RuntimeError(
        "네이버 쇼핑 검색 API는 2026-07-31 종료되어 사용할 수 없습니다. "
        "PRODUCT_API_PROVIDER 와 해당 공급원의 키를 설정하세요."
    )


_PROVIDERS = {
    # 이미지 검색: 가격이 없는 "코디 룩북" 용. 기존 네이버 검색 키로 동작.
    "image": (_search_image, lambda: bool(NAVER_CLIENT_ID and NAVER_CLIENT_SECRET)),
    # 11번가: 가격이 있는 실제 상품. 키 발급 시 PRODUCT_API_PROVIDER=11st 로 전환.
    "11st": (_search_11st, lambda: bool(ELEVENST_API_KEY)),
    # 네이버 쇼핑: 2026-07-31 종료
    "naver": (_search_naver, lambda: False),
}


def _active_provider() -> Optional[str]:
    """사용할 공급원 이름. 설정된 것이 없으면 None."""
    if PRODUCT_API_PROVIDER:
        return PRODUCT_API_PROVIDER if PRODUCT_API_PROVIDER in _PROVIDERS else None
    for name, (_, is_ready) in _PROVIDERS.items():
        if is_ready():
            return name
    return None


def _provider_search(query: str, size: int = 20, start: int = 1) -> tuple[list, int]:
    """활성 공급원으로 상품을 검색해 공통 형식으로 돌려준다. 실패 시 ([], 0)."""
    name = _active_provider()
    if not name:
        return [], 0
    search_fn, is_ready = _PROVIDERS[name]
    if not is_ready():
        print(f"[상품검색] 공급원 '{name}' 의 API 키가 없습니다.")
        return [], 0
    try:
        return search_fn(query, size, start)
    except Exception as e:
        print(f"[상품검색] 공급원 '{name}' 호출 실패: {e}")
        return [], 0


def _to_product(item: dict, category: str) -> dict:
    """공통 형식 → 앱이 쓰는 Product 형식. 이미지는 프록시 경유로 바꾼다.

    이미지 검색 공급원은 가격이 없어 price=0 이 된다. 이때 purchasable=False 를
    함께 내려 앱이 '담기/결제' 대신 출처 보기로 처리할 수 있게 한다.
    """
    image_url = item.get("image_url", "")
    price = int(item.get("price") or 0)
    return {
        "id": str(item.get("id") or uuid.uuid4()),
        "name": item.get("name", ""),
        "brand": item.get("brand") or "미지정",
        "price": price,
        "imageUrl": (
            f"/product-image?url={quote(image_url, safe='')}&w=500" if image_url else ""
        ),
        "category": category,
        "sizes": ["XS", "S", "M", "L", "XL"],
        # 이미지 검색 공급원일 때의 원본(고화질) 이미지. 상세 보기용.
        "fullImageUrl": item.get("full_image_url", ""),
        "purchasable": price > 0,
    }


# ── 카테고리 풀 캐시 ──────────────────────────────────────────────────────────
# 카테고리별 검색 결과(풀)를 TTL 동안 캐시. "다른 코디"는 풀에서 random.choice로 다양성 유지.
_product_pool_cache: dict[str, tuple[float, list]] = {}  # category -> (만료시각, [items])
_PRODUCT_CACHE_TTL = 600  # 10분


_startup_provider = _active_provider()
if _startup_provider:
    print(f"[상품검색] 공급원: {_startup_provider}")
else:
    print(
        "[상품검색] 경고: 공급원이 없어 상품 검색·추천이 빈 결과를 반환합니다. "
        "네이버 쇼핑 API는 2026-07-31 종료됐습니다. "
        "PRODUCT_API_PROVIDER 와 해당 키(예: ELEVENST_API_KEY)를 .env 에 설정하세요."
    )


def _fetch_product_pool(category_query: str) -> list:
    """카테고리별 상품 풀을 가져온다 (이미지 있는 상품만, TTL 캐시)."""
    now = time.time()
    cached = _product_pool_cache.get(category_query)
    if cached and cached[0] > now:
        return cached[1]

    items, _ = _provider_search(category_query, size=100, start=1)
    if not items:
        # 실패 시 기존 캐시(만료됐더라도)라도 재사용
        return cached[1] if cached else []

    _product_pool_cache[category_query] = (now + _PRODUCT_CACHE_TTL, items)
    return items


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

    if not _active_provider():
        return {
            "error": "상품 공급원이 설정되지 않았습니다. PRODUCT_API_PROVIDER 와 API 키를 설정하세요.",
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
        # 카테고리별 풀을 병렬로 조회 (순차 4회 → 동시 4회로 단축, 캐시 적중 시 네트워크 0)
        with ThreadPoolExecutor(max_workers=len(categories)) as executor:
            pools = list(executor.map(_fetch_product_pool, categories))

        # 각 카테고리 풀에서 무작위로 하나 선택 (매 호출마다 다른 코디)
        for category_query, pool in zip(categories, pools):
            if pool:
                item = random.choice(pool)
                # "반팔 셔츠" → "반팔"
                all_items.append(_to_product(item, category_query.split()[0]))

        return {
            "items": all_items,
            "theme": theme,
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

    if not _active_provider():
        return {
            "error": "상품 공급원이 설정되지 않았습니다. PRODUCT_API_PROVIDER 와 API 키를 설정하세요.",
            "items": [],
            "totalCount": 0,
            "currentPage": page,
            "pageSize": display,
        }

    # 오타 교정 (예: "셧츠" → "셔츠"). 교정되면 앱이 안내할 수 있도록 함께 내려준다.
    corrected = _correct_typo(query.strip())
    effective_query = corrected if corrected != query.strip() else query.strip()

    raw_items, total = _provider_search(
        effective_query, size=display, start=(page - 1) * display + 1
    )
    items = [_to_product(item, category or "전체") for item in raw_items]

    return {
        "items": items,
        "totalCount": total,
        "currentPage": page,
        "pageSize": display,
        "query": effective_query,
        # 원문과 다를 때만 채워진다 → 앱에서 "'셔츠'로 검색했습니다" 안내용
        "correctedFrom": query.strip() if effective_query != query.strip() else "",
    }


# ── 이미지 프록시 (네이버 쇼핑 이미지 직접 로드 우회) ────────────────────
@app.get("/product-image")
async def proxy_image(url: str, w: int = 0):
    """
    외부 이미지를 프록시로 제공 (선택적 다운스케일/압축)

    요청 예시: /product-image?url=https://shopping-phinf.pstatic.net/...&w=500
    - w > 0 이면 해당 최대 너비로 다운스케일 후 JPEG(quality 82)로 재인코딩해
      전송량을 줄인다. 처리 실패 시 원본을 그대로 반환.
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

        content = response.content
        content_type = response.headers.get("content-type", "image/jpeg")

        # 리사이즈 요청 시 Pillow로 다운스케일 + JPEG 재인코딩
        if w and w > 0:
            try:
                img = Image.open(io.BytesIO(content))
                if img.width > w:
                    ratio = w / img.width
                    img = img.resize((w, int(img.height * ratio)), Image.LANCZOS)
                if img.mode in ("RGBA", "P", "LA"):
                    img = img.convert("RGB")
                buf = io.BytesIO()
                img.save(buf, format="JPEG", quality=82, optimize=True)
                content = buf.getvalue()
                content_type = "image/jpeg"
            except Exception as e:
                print(f"[이미지 리사이즈 실패, 원본 반환] {e}")

        from fastapi.responses import Response
        return Response(
            content=content,
            media_type=content_type,
            headers={
                "Cache-Control": "public, max-age=86400",  # 24시간 캐시
            },
        )
    except Exception as e:
        print(f"[이미지 프록시 에러] {e}")
        return {"error": f"이미지 로드 실패: {str(e)}"}


# ── AI 착장 미리보기 이미지 (Gemini 이미지 생성) ─────────────────────────────
# 추천 코디의 상품 이미지를 참고 이미지로 넘겨 "그 옷을 입은 가상 모델" 사진을 만든다.
# 이미지 생성은 유료이므로: 같은 코디는 디스크 캐시를 재사용하고, 하루 생성 수를 제한한다.
PREVIEW_DIR = os.path.join(os.path.dirname(__file__), "uploads", "previews")
os.makedirs(PREVIEW_DIR, exist_ok=True)
# 앞에서부터 시도하고 실패하면 다음 모델로 넘어간다 (쉼표로 구분)
PREVIEW_MODELS = [m.strip() for m in os.getenv(
    "PREVIEW_IMAGE_MODEL", "gemini-3.1-flash-image,gemini-2.5-flash-image").split(",") if m.strip()]
PREVIEW_DAILY_LIMIT = int(os.getenv("PREVIEW_DAILY_LIMIT") or 30)
_preview_client = genai.Client(api_key=GEMINI_API_KEY, http_options=types.HttpOptions(timeout=120_000))
_PREVIEW_NAME_RE = re.compile(r"^[0-9a-f]{24}\.jpg$")

_AGE_EN = {"10대": "late teens", "20대": "twenties", "30대": "thirties", "40대": "forties", "50대이상": "fifties"}
_GENDER_EN = {"남성": "man", "여성": "woman"}


# 생성 방식: cloudflare = Workers AI FLUX (무료, 글 설명으로 생성) / gemini = Gemini 이미지 모델 (유료, 상품 사진 반영)
# auto(기본) 는 Cloudflare 자격증명이 있으면 cloudflare, 없으면 gemini.
CF_ACCOUNT_ID = os.getenv("CF_ACCOUNT_ID", "")
CF_API_TOKEN = os.getenv("CF_API_TOKEN", "")
CF_IMAGE_MODEL = os.getenv("CF_IMAGE_MODEL") or "@cf/black-forest-labs/flux-1-schnell"
_preview_provider_env = (os.getenv("PREVIEW_PROVIDER") or "auto").lower()
PREVIEW_PROVIDER = (
    _preview_provider_env if _preview_provider_env in ("cloudflare", "gemini")
    else ("cloudflare" if CF_ACCOUNT_ID and CF_API_TOKEN else "gemini")
)
print(f"[착장 미리보기] 생성 방식: {PREVIEW_PROVIDER}")


def _describe_outfit(refs: list[bytes], items: list[str]) -> str:
    """상품 사진을 Gemini 텍스트 모델(무료 등급)로 보고 옷차림을 영어로 묘사한다.

    FLUX 는 참고 이미지를 받지 못하므로, 색상·소재·핏을 글로 최대한 정확히 옮기는 단계다.
    실패하면 상품명만으로 된 묘사를 돌려준다.
    """
    fallback = "; ".join(i for i in items if i)[:300]
    try:
        resp = client.models.generate_content(
            model="gemini-2.5-flash",
            contents=[
                "These are product photos of the clothing items in ONE outfit. "
                "List each garment for an image-generation prompt, ordered outerwear, top, bottom, shoes, accessories. "
                "For each write ONE short phrase: main color + pattern/material + fit + garment type "
                "(e.g. 'brown leather bomber jacket'). Ignore people, faces, logos, text and backgrounds. "
                "Answer in English on one line, phrases separated by semicolons, no other words. "
                f"Item names (Korean, may help): {fallback}",
                *[types.Part.from_bytes(data=b, mime_type="image/jpeg") for b in refs],
            ],
        )
        text = (resp.text or "").strip().replace("\n", " ")
        return text[:500] or fallback
    except Exception as e:
        print(f"[착장 미리보기] 옷 묘사 실패, 상품명 사용: {str(e)[:200]}")
        return fallback


def _flux_prompt(outfit: str, req: "OutfitPreviewRequest", gender: Optional[str], age: str) -> str:
    """FLUX 는 앞부분 단어를 가장 강하게 반영하므로 옷 목록을 맨 앞에 둔다."""
    person = _GENDER_EN.get(gender, "person with a gender-neutral look")
    items = [i.strip() for i in outfit.split(";") if i.strip()]
    wearing = ", ".join(items) if items else outfit
    weather = req.weather_status or ""
    if req.temperature is not None:
        weather = f"{round(req.temperature)}°C {weather}".strip()
    return (
        f"Full-length wide shot street fashion photo, whole body from head to shoes visible with space below the feet, "
        f"of a Korean {person} in their {_AGE_EN.get(age, 'twenties')} wearing exactly: "
        f"{wearing}. Every listed item clearly visible including the shoes, colors exactly as described. "
        f"City sidewalk background, {weather or 'daylight'}, natural light, photorealistic, sharp focus. "
        "No text, no letters, no logos, no watermark."
    )


def _cloudflare_generate(prompt: str) -> bytes:
    """Cloudflare Workers AI 로 이미지를 생성해 바이트를 돌려준다 (실패 시 예외)."""
    import base64
    res = requests.post(
        f"https://api.cloudflare.com/client/v4/accounts/{CF_ACCOUNT_ID}/ai/run/{CF_IMAGE_MODEL}",
        headers={"Authorization": f"Bearer {CF_API_TOKEN}"},
        json={"prompt": prompt[:2048], "steps": 8},
        timeout=90,
    )
    if res.status_code == 429:
        raise RuntimeError("429 Cloudflare 무료 사용량 초과")
    body = res.json()
    if not body.get("success"):
        raise RuntimeError(f"Cloudflare 오류 {res.status_code}: {body.get('errors')}")
    return base64.b64decode(body["result"]["image"])


def _crop_to_portrait(data: bytes) -> Image.Image:
    """정사각형 결과를 화면 비율(3:4)에 맞게 가운데를 잘라낸다."""
    img = Image.open(io.BytesIO(data)).convert("RGB")
    target_w = int(img.height * 3 / 4)
    if img.width > target_w:
        left = (img.width - target_w) // 2
        img = img.crop((left, 0, left + target_w, img.height))
    return img
class OutfitPreviewRequest(BaseModel):
    image_urls: list[str]               # 상품 이미지 (원본 URL 또는 /product-image?url=... 경로)
    items: list[str] = []               # 상품명 — 프롬프트 보강용
    temperature: Optional[float] = None
    weather_status: str = ""
    style: str = "캐주얼"
    age: str = "20대"
    gender: Optional[str] = None


def _previews_made_today() -> int:
    today = time.strftime("%Y-%m-%d")
    return sum(
        1 for f in os.listdir(PREVIEW_DIR)
        if f.endswith(".jpg")
        and time.strftime("%Y-%m-%d", time.localtime(os.path.getmtime(os.path.join(PREVIEW_DIR, f)))) == today
    )


def _source_image_url(u: str) -> Optional[str]:
    """앱이 넘긴 값에서 실제 외부 이미지 URL 을 꺼낸다 (프록시 경로면 url 파라미터)."""
    from urllib.parse import urlparse, parse_qs
    if u.startswith("/product-image"):
        u = (parse_qs(urlparse(u).query).get("url") or [""])[0]
    return u if u.startswith(("http://", "https://")) else None


def _download_reference(url: str) -> Optional[bytes]:
    try:
        res = requests.get(url, headers={"User-Agent": "Mozilla/5.0"}, timeout=10)
        res.raise_for_status()
        img = Image.open(io.BytesIO(res.content)).convert("RGB")
        img.thumbnail((640, 640), Image.LANCZOS)   # 토큰(비용) 절약
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=85)
        return buf.getvalue()
    except Exception as e:
        print(f"[착장 미리보기] 참고 이미지 실패 {url[:80]}: {e}")
        return None


def _preview_prompt(req: OutfitPreviewRequest, gender: Optional[str], age: str, style: str) -> str:
    person = _GENDER_EN.get(gender, "person with a gender-neutral look")
    weather = []
    if req.temperature is not None:
        weather.append(f"{round(req.temperature)}°C")
    if req.weather_status:
        weather.append(req.weather_status)
    items = ", ".join(i for i in req.items if i)[:400]
    return (
        f"Create one photorealistic full-body fashion photo of a single fictional Korean {person} "
        f"in their {_AGE_EN.get(age, 'twenties')}, standing naturally on a city street. "
        "The model wears ALL of the clothing items shown in the reference images together as one coordinated outfit, "
        "reproducing each item's color, pattern, material and silhouette faithfully. "
        "Use the reference images only for the garments: do not copy any person, face, text, logo, watermark "
        "or background from them. "
        + (f"Item names: {items}. " if items else "")
        + (f"Weather: {', '.join(weather)} - make the scene and lighting match it. " if weather else "")
        + f"Overall style: {style}. Vertical 3:4 framing, head to toe visible, natural soft light, "
        "no text or graphics in the image."
    )


@app.post("/outfit-preview")
def outfit_preview(
    req: OutfitPreviewRequest,
    authorization: Optional[str] = Header(None),
    db: Session = Depends(get_db),
):
    """추천 코디를 입은 가상 모델 이미지를 생성해 /outfit-preview/<키>.jpg 경로로 돌려준다."""
    gender, age, style = _normalize_gender(req.gender), req.age, req.style
    # 로그인 사용자는 프로필 값을 우선 사용 (/recommend-smart 와 같은 규칙)
    if authorization and authorization.startswith("Bearer "):
        payload = decode_token(authorization.split(" ")[1])
        user = db.query(User).filter(User.id == int(payload["sub"])).first() if payload else None
        if user:
            gender, age, style = user.gender, user.age or age, user.style or style

    urls = [u for u in (_source_image_url(x) for x in req.image_urls) if u][:4]
    if not urls:
        raise HTTPException(status_code=400, detail="참고할 상품 이미지가 없습니다.")

    key = hashlib.sha1(
        json.dumps([sorted(urls), gender, age, style, PREVIEW_PROVIDER, "v3"], ensure_ascii=False).encode()
    ).hexdigest()[:24]
    name = f"{key}.jpg"
    path = os.path.join(PREVIEW_DIR, name)
    if os.path.exists(path):
        return {"image_url": f"/outfit-preview/{name}", "cached": True}

    if _previews_made_today() >= PREVIEW_DAILY_LIMIT:
        raise HTTPException(status_code=429, detail="오늘 AI 착장 이미지 생성 한도를 모두 사용했어요. 내일 다시 시도해 주세요.")

    refs = [b for b in (_download_reference(u) for u in urls) if b]
    if not refs:
        raise HTTPException(status_code=502, detail="상품 이미지를 불러오지 못했습니다.")

    last_error = None
    if PREVIEW_PROVIDER == "cloudflare":
        try:
            outfit = _describe_outfit(refs, req.items)
            prompt = _flux_prompt(outfit, req, gender, age)
            print(f"[착장 미리보기] Cloudflare {CF_IMAGE_MODEL} 생성 시작 — {outfit[:120]}")
            img = _crop_to_portrait(_cloudflare_generate(prompt))
            img.save(path, format="JPEG", quality=88)
            print(f"[착장 미리보기] 저장 {name} ({img.width}x{img.height})")
            return {"image_url": f"/outfit-preview/{name}", "cached": False, "model": CF_IMAGE_MODEL}
        except Exception as e:
            last_error = e
            print(f"[착장 미리보기] Cloudflare 실패: {str(e)[:300]}")
    else:
        contents = [_preview_prompt(req, gender, age, style)] + [
            types.Part.from_bytes(data=b, mime_type="image/jpeg") for b in refs
        ]
        for model in PREVIEW_MODELS:
            try:
                print(f"[착장 미리보기] {model} 로 생성 시작 (참고 {len(refs)}장)")
                resp = _preview_client.models.generate_content(
                    model=model,
                    contents=contents,
                    config=types.GenerateContentConfig(
                        response_modalities=["IMAGE"],
                        image_config=types.ImageConfig(aspect_ratio="3:4"),
                    ),
                )
                data = next(
                    (p.inline_data.data for c in (resp.candidates or []) for p in (c.content.parts or [])
                     if getattr(p, "inline_data", None) and p.inline_data.data),
                    None,
                )
                if not data:
                    raise RuntimeError("응답에 이미지가 없습니다")
                img = Image.open(io.BytesIO(data)).convert("RGB")
                img.save(path, format="JPEG", quality=88)
                print(f"[착장 미리보기] 저장 {name} ({img.width}x{img.height})")
                return {"image_url": f"/outfit-preview/{name}", "cached": False, "model": model}
            except Exception as e:
                last_error = e
                print(f"[착장 미리보기] {model} 실패: {str(e)[:300]}")

    msg = str(last_error)
    if "429" in msg or "RESOURCE_EXHAUSTED" in msg:
        raise HTTPException(status_code=429, detail="AI 이미지 생성 사용량(할당량)을 초과했어요.")
    raise HTTPException(status_code=502, detail="AI 이미지를 생성하지 못했어요.")


@app.get("/outfit-preview/{name}")
def outfit_preview_file(name: str):
    if not _PREVIEW_NAME_RE.match(name):
        raise HTTPException(status_code=404, detail="이미지를 찾을 수 없습니다.")
    path = os.path.join(PREVIEW_DIR, name)
    if not os.path.exists(path):
        raise HTTPException(status_code=404, detail="이미지를 찾을 수 없습니다.")
    from fastapi.responses import FileResponse
    return FileResponse(path, media_type="image/jpeg", headers={"Cache-Control": "public, max-age=86400"})


# ── 근처 의류 매장 (네이버 지역 검색) ──────────────────────────────────────
# 지역 검색은 쿼리당 최대 5건만 돌려주므로, 의류 관련 키워드 여러 개로 나눠 호출해
# 중복을 제거하고 합친다. lat/lon 이 오면 거리순으로 정렬한다.
_STORE_QUERIES = ["의류", "캐주얼웨어", "여성의류", "남성의류", "아웃도어", "신발"]
_STORE_CACHE_TTL = 1800  # 30분 (매장 정보는 자주 바뀌지 않음)
_store_cache: dict[str, tuple[float, list]] = {}

# OpenWeatherMap 은 lang=kr 이어도 도시명을 영문으로 돌려준다(예: "Seongnam-si").
# 네이버 지역 검색은 한글 지명이어야 결과가 나오므로 변환 표를 둔다.
_CITY_KO = {
    "seoul": "서울", "incheon": "인천", "busan": "부산", "daegu": "대구",
    "daejeon": "대전", "gwangju": "광주", "ulsan": "울산", "sejong": "세종",
    "suwon": "수원", "seongnam": "성남", "yongin": "용인", "goyang": "고양",
    "bucheon": "부천", "ansan": "안산", "anyang": "안양", "namyangju": "남양주",
    "hwaseong": "화성", "pyeongtaek": "평택", "uijeongbu": "의정부",
    "siheung": "시흥", "paju": "파주", "gimpo": "김포", "gwangmyeong": "광명",
    "gunpo": "군포", "hanam": "하남", "osan": "오산", "icheon": "이천",
    "guri": "구리", "yangju": "양주", "pocheon": "포천", "gwacheon": "과천",
    "cheongju": "청주", "cheonan": "천안", "jeonju": "전주", "pohang": "포항",
    "changwon": "창원", "gimhae": "김해", "jinju": "진주", "wonju": "원주",
    "chuncheon": "춘천", "gangneung": "강릉", "jeju": "제주", "mokpo": "목포",
    "yeosu": "여수", "gumi": "구미", "gyeongju": "경주", "asan": "아산",
}
# 행정구역 접미사 (영문 표기에서 떼어낸다)
_CITY_SUFFIXES = ("-si", "-gun", "-gu", "-do", "-eup", "-myeon", " si", " city")


def _to_korean_region(city: str) -> str:
    """영문 도시명을 한글 지명으로. 변환 못 하면 원문을 그대로 돌려준다."""
    raw = (city or "").strip()
    if not raw:
        return ""
    # 이미 한글이면 그대로 사용
    if any("가" <= ch <= "힣" for ch in raw):
        return raw

    key = raw.lower()
    for suffix in _CITY_SUFFIXES:
        if key.endswith(suffix):
            key = key[: -len(suffix)]
            break
    key = key.strip().replace("-", " ").strip()
    # "seongnam si" 처럼 공백이 남는 경우 첫 토큰으로 한 번 더 시도
    return _CITY_KO.get(key) or _CITY_KO.get(key.split()[0] if key else "") or raw


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """두 좌표 사이 거리(km)."""
    r = 6371.0
    d_lat = math.radians(lat2 - lat1)
    d_lon = math.radians(lon2 - lon1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2))
        * math.sin(d_lon / 2) ** 2
    )
    return 2 * r * math.asin(math.sqrt(a))


def _fetch_stores(region: str) -> list:
    """지역명으로 의류 매장 목록을 모은다 (키워드별 호출 + 중복 제거, TTL 캐시)."""
    now = time.time()
    cached = _store_cache.get(region)
    if cached and cached[0] > now:
        return cached[1]

    def one(keyword: str) -> list:
        data = _naver_search("local", query=f"{region} {keyword}", display=5, sort="random")
        return (data or {}).get("items") or []

    try:
        with ThreadPoolExecutor(max_workers=len(_STORE_QUERIES)) as executor:
            results = list(executor.map(one, _STORE_QUERIES))
    except Exception as e:
        print(f"[근처 매장] 조회 실패: {e}")
        return cached[1] if cached else []

    stores, seen = [], set()
    for group in results:
        for it in group:
            name = _clean_text(it.get("title"))
            road = it.get("roadAddress", "")
            key = (name, road)
            if not name or key in seen:
                continue
            seen.add(key)
            # 지역 검색의 mapx/mapy 는 경도·위도를 10^7 배한 정수
            try:
                lon = int(it.get("mapx") or 0) / 1e7
                lat = int(it.get("mapy") or 0) / 1e7
            except ValueError:
                lon = lat = 0.0
            stores.append({
                "name": name,
                "category": it.get("category", ""),
                "address": road or it.get("address", ""),
                "telephone": it.get("telephone", ""),
                "link": it.get("link", ""),
                "lat": lat,
                "lon": lon,
            })

    if stores:
        _store_cache[region] = (now + _STORE_CACHE_TTL, stores)
    return stores


@app.get("/stores/nearby")
def stores_nearby(
    city: str = "성남",
    lat: Optional[float] = None,
    lon: Optional[float] = None,
    limit: int = 15,
):
    """근처 의류 매장 목록.

    요청 예시: /stores/nearby?city=성남&lat=37.4477&lon=127.1683
    응답: {"region": "성남", "stores": [{name, category, address, telephone, link,
                                       lat, lon, distanceKm}], "count": n}
    """
    if not (NAVER_CLIENT_ID and NAVER_CLIENT_SECRET):
        return {
            "error": "네이버 검색 API 키가 설정되지 않았습니다.",
            "region": city, "stores": [], "count": 0,
        }

    # 날씨 API 가 돌려주는 'Seongnam-si' 같은 영문 표기를 한글 지명으로 변환
    region = _to_korean_region(city) or "성남"
    stores = [dict(s) for s in _fetch_stores(region)]

    if lat is not None and lon is not None:
        for s in stores:
            s["distanceKm"] = (
                round(_haversine_km(lat, lon, s["lat"], s["lon"]), 2)
                if s["lat"] and s["lon"] else None
            )
        # 좌표 없는 매장은 뒤로
        stores.sort(key=lambda s: (s["distanceKm"] is None, s["distanceKm"] or 0))
    else:
        for s in stores:
            s["distanceKm"] = None

    stores = stores[: max(1, min(limit, 50))]
    return {"region": region, "stores": stores, "count": len(stores)}


# ── 관리자 초기화 (한 번만 실행) ────────────────────────────────────────
@app.post("/admin/init-db", dependencies=[Depends(require_admin)])
def init_database(db: Session = Depends(get_db)):
    try:
        Base.metadata.create_all(bind=engine)
        return {"status": "success", "message": "데이터베이스 테이블 생성 완료"}
    except Exception as e:
        print(f"[DB 초기화 에러] {e}")
        return {"status": "error", "message": f"초기화 실패: {str(e)}"}


# ── Flutter 웹 정적 서빙 ─────────────────────────────────────────────
# 위의 모든 API 라우트가 먼저 매칭되고, 그 외 경로는 Flutter 웹 앱(SPA)으로 처리.
# 반드시 모든 @app 라우트 정의 이후(파일 맨 끝)에 mount 해야 라우트가 가려지지 않음.
from fastapi.staticfiles import StaticFiles

_WEB_DIR = os.path.join(os.path.dirname(__file__), "web_build")
if os.path.isdir(_WEB_DIR):
    app.mount("/", StaticFiles(directory=_WEB_DIR, html=True), name="web")
