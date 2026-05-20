import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

# 환경변수에서 DB 설정 읽기 (Cloud Run 배포용)
DB_USER = os.getenv("DB_USER", "root")
DB_PASSWORD = os.getenv("DB_PASSWORD", "")
DB_NAME = os.getenv("DB_NAME", "weatherstyle")
CLOUD_SQL_CONNECTION_NAME = os.getenv("CLOUD_SQL_CONNECTION_NAME", "")

# Cloud Run에서는 CLOUD_SQL_CONNECTION_NAME이 설정되고, 로컬에서는 localhost 사용
if CLOUD_SQL_CONNECTION_NAME:
    # Cloud SQL Unix 소켓 연결 (Cloud Run)
    if DB_PASSWORD:
        user_pass = f"{DB_USER}:{DB_PASSWORD}"
    else:
        user_pass = DB_USER
    if user_pass == DB_USER:
        # 비밀번호 없음
        DATABASE_URL = (
            f"mysql+pymysql://{DB_USER}@/{DB_NAME}"
            f"?unix_socket=/cloudsql/{CLOUD_SQL_CONNECTION_NAME}&charset=utf8mb4"
        )
    else:
        # 비밀번호 있음
        DATABASE_URL = (
            f"mysql+pymysql://{user_pass}@/{DB_NAME}"
            f"?unix_socket=/cloudsql/{CLOUD_SQL_CONNECTION_NAME}&charset=utf8mb4"
        )
    engine = create_engine(DATABASE_URL, pool_pre_ping=True, pool_recycle=3600, connect_args={"charset": "utf8mb4"})
    print(f"[DB] Cloud SQL Unix 소켓 연결: {DB_NAME} (socket: /cloudsql/{CLOUD_SQL_CONNECTION_NAME})")
else:
    # 로컬 개발용 TCP 연결
    DB_HOST = os.getenv("DB_HOST", "localhost")
    DB_PORT = os.getenv("DB_PORT", "3306")
    if DB_PASSWORD:
        user_pass = f"{DB_USER}:{DB_PASSWORD}"
    else:
        user_pass = DB_USER
    DATABASE_URL = f"mysql+pymysql://{user_pass}@{DB_HOST}:{DB_PORT}/{DB_NAME}?charset=utf8mb4"
    engine = create_engine(DATABASE_URL, pool_pre_ping=True, pool_recycle=3600, connect_args={"charset": "utf8mb4"})
    print(f"[DB] 로컬 TCP 연결: {DB_NAME}")

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
