import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

# 환경변수에서 DB 설정 읽기
DB_USER = os.getenv("DB_USER", "root")
DB_PASSWORD = os.getenv("DB_PASSWORD", "")
DB_NAME = os.getenv("DB_NAME", "weatherstyle")

# Cloud Run에서는 CLOUD_SQL_CONNECTION_NAME이 설정됨 (Unix 소켓 연결)
CLOUD_SQL_CONNECTION_NAME = os.getenv("CLOUD_SQL_CONNECTION_NAME", "")

if CLOUD_SQL_CONNECTION_NAME:
    # Cloud Run → Cloud SQL: /cloudsql/<connection_name> Unix 소켓 사용
    socket_path = f"/cloudsql/{CLOUD_SQL_CONNECTION_NAME}"
    DATABASE_URL = f"mysql+pymysql://{DB_USER}:{DB_PASSWORD}@/{DB_NAME}"
    engine = create_engine(
        DATABASE_URL,
        pool_pre_ping=True,
        pool_recycle=3600,
        connect_args={"unix_socket": socket_path, "charset": "utf8mb4"},
    )
    print(f"[DB] Cloud SQL unix socket: {socket_path} / db={DB_NAME} user={DB_USER}")
else:
    # 로컬 개발용 TCP 연결
    DB_HOST = os.getenv("DB_HOST", "localhost")
    DB_PORT = os.getenv("DB_PORT", "3306")
    DATABASE_URL = f"mysql+pymysql://{DB_USER}:{DB_PASSWORD}@{DB_HOST}:{DB_PORT}/{DB_NAME}?charset=utf8mb4"
    engine = create_engine(
        DATABASE_URL,
        pool_pre_ping=True,
        pool_recycle=3600,
        connect_args={"charset": "utf8mb4"},
    )
    print(f"[DB] Local TCP: {DB_HOST}:{DB_PORT} / db={DB_NAME} user={DB_USER}")

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
