import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

# 로컬 전용 DB 설정.
# 기본값은 추가 설치가 필요 없는 SQLite 파일(WeatherStyle/weatherstyle.db).
# MySQL/MariaDB 를 쓰려면 .env 에 DATABASE_URL 을 지정한다.
#   DATABASE_URL=mysql+pymysql://root:비밀번호@localhost:3306/weatherstyle?charset=utf8mb4
_DEFAULT_SQLITE_PATH = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "weatherstyle.db"
)
DATABASE_URL = os.getenv("DATABASE_URL", "").strip() or f"sqlite:///{_DEFAULT_SQLITE_PATH}"

if DATABASE_URL.startswith("sqlite"):
    engine = create_engine(
        DATABASE_URL,
        # SQLite 커넥션은 기본적으로 생성한 스레드에서만 사용할 수 있으나
        # FastAPI 는 요청을 스레드풀에서 처리하므로 이 제약을 해제한다.
        connect_args={"check_same_thread": False},
    )
    print(f"[DB] SQLite: {DATABASE_URL.replace('sqlite:///', '')}")
else:
    engine = create_engine(DATABASE_URL, pool_pre_ping=True, pool_recycle=3600)
    # 접속 문자열에 비밀번호가 들어 있으므로 host 이후만 출력
    print(f"[DB] 외부 DB: {DATABASE_URL.rsplit('@', 1)[-1]}")

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
