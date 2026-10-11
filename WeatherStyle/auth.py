import os
from datetime import datetime, timedelta, timezone
from jose import JWTError, jwt
import bcrypt

# 환경변수에서 SECRET_KEY 읽기 (Cloud Run 배포용)
# 로컬에서는 기본값 사용, 배포 시 안전한 값으로 교체
SECRET_KEY = os.getenv("JWT_SECRET_KEY", "")
if not SECRET_KEY:
    # 로컬 개발은 계속 가능하되, 배포 환경에서 누락을 놓치지 않도록 경고
    print("[AUTH] 경고: JWT_SECRET_KEY 미설정 - 개발용 임시 키를 사용합니다. 배포 전 반드시 설정하세요.")
    SECRET_KEY = "dev-only-insecure-key"
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_DAYS = 7

def verify_password(plain: str, hashed: str) -> bool:
    return bcrypt.checkpw(plain.encode('utf-8'), hashed.encode('utf-8'))

def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode('utf-8'), bcrypt.gensalt()).decode('utf-8')

def create_access_token(user_id: int) -> str:
    expire = datetime.now(timezone.utc) + timedelta(days=ACCESS_TOKEN_EXPIRE_DAYS)
    return jwt.encode({"sub": str(user_id), "exp": expire}, SECRET_KEY, algorithm=ALGORITHM)

def decode_token(token: str):
    try:
        return jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
    except JWTError:
        return None
