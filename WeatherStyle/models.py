from sqlalchemy import Column, Integer, String, Text, Boolean, DateTime, ForeignKey
from sqlalchemy.sql import func
from database import Base

class User(Base):
    __tablename__ = "users"

    id = Column(Integer, primary_key=True, index=True)
    email = Column(String(255), unique=True, index=True, nullable=False)
    name = Column(String(100), nullable=False)
    hashed_password = Column(String(255), nullable=False)
    age = Column(String(20), default="20대")
    style = Column(String(50), default="캐주얼")
    gender = Column(String(10), nullable=True)          # "남성" / "여성" / None(선택 안 함) — AI 착장 이미지용


class PromptTemplate(Base):
    __tablename__ = "prompt_templates"

    id = Column(Integer, primary_key=True, index=True)
    name = Column(String(100), nullable=False)          # 템플릿 이름
    template = Column(Text, nullable=False)             # 프롬프트 본문 (변수 포함)
    description = Column(String(255), nullable=True)   # 설명
    is_active = Column(Boolean, default=False)         # 현재 사용 중 여부
    created_at = Column(DateTime, server_default=func.now())


class ClosetItem(Base):
    __tablename__ = "closet_items"

    id = Column(Integer, primary_key=True, index=True)
    user_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    image_path = Column(String(500), nullable=False)   # 서버 내 파일 경로
    category = Column(String(50), nullable=True)       # 상의/하의/아우터 등
    color = Column(String(100), nullable=True)         # 주요 색상
    style = Column(String(100), nullable=True)         # 캐주얼/포멀 등
    season = Column(String(100), nullable=True)        # 봄/여름/가을/겨울/사계절
    description = Column(String(500), nullable=True)   # AI 분석 한 줄 설명
    created_at = Column(DateTime, server_default=func.now())
