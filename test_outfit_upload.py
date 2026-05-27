#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
옷 업로드 기능 테스트 스크립트
로컬 테스트용 간단한 이미지를 생성하고 업로드하여 기능 검증
"""

import requests
import json
from PIL import Image
import io
import sys

# UTF-8 인코딩 설정
import os
os.environ['PYTHONIOENCODING'] = 'utf-8'
sys.stdout.reconfigure(encoding='utf-8') if hasattr(sys.stdout, 'reconfigure') else None

# Cloud Run 배포 서버 URL
API_URL = "https://weatherstyle-backend-773203738037.asia-northeast3.run.app"

# 테스트 사용자 정보
TEST_EMAIL = f"test_outfit_{int(__import__('time').time())}@example.com"
TEST_PASSWORD = "TestPassword123!"
TEST_NAME = "테스트 사용자"

def log(msg):
    """한글 로그 출력"""
    try:
        print(f"[TEST] {msg}")
    except UnicodeEncodeError:
        print(f"[TEST] {msg.encode('utf-8', errors='replace').decode('utf-8', errors='replace')}")

def create_test_image():
    """테스트용 의류 이미지 생성 (검은색 직사각형)"""
    img = Image.new('RGB', (200, 300), color='darkblue')
    img_bytes = io.BytesIO()
    img.save(img_bytes, format='JPEG')
    img_bytes.seek(0)
    return img_bytes.getvalue()

def test_register():
    """1단계: 사용자 등록"""
    log("1단계: 사용자 등록")
    response = requests.post(
        f"{API_URL}/auth/register",
        json={
            "email": TEST_EMAIL,
            "password": TEST_PASSWORD,
            "name": TEST_NAME,
            "age": "20대",
            "style": "캐주얼"
        }
    )

    if response.status_code == 200:
        log(f"✅ 등록 성공: {TEST_EMAIL}")
        return True
    elif response.status_code == 409:
        log(f"⚠️ 이미 등록된 사용자: {TEST_EMAIL}")
        return True
    else:
        log(f"❌ 등록 실패: {response.status_code}")
        log(f"   응답: {response.text}")
        return False

def test_login():
    """2단계: 사용자 로그인"""
    log("2단계: 사용자 로그인")
    response = requests.post(
        f"{API_URL}/auth/login",
        json={
            "email": TEST_EMAIL,
            "password": TEST_PASSWORD
        }
    )

    if response.status_code == 200:
        data = response.json()
        token = data.get('token') or data.get('access_token')
        log(f"✅ 로그인 성공")
        if token:
            log(f"   토큰: {token[:20]}...")
            return token
        else:
            log(f"⚠️ 토큰이 없음: {data}")
            return None
    else:
        log(f"❌ 로그인 실패: {response.status_code}")
        log(f"   응답: {response.text}")
        return None

def test_upload_outfit(token):
    """3단계: 옷 업로드"""
    log("3단계: 옷 이미지 업로드")

    image_bytes = create_test_image()
    headers = {"Authorization": f"Bearer {token}"}

    files = {"file": ("test_outfit.jpg", image_bytes, "image/jpeg")}
    response = requests.post(
        f"{API_URL}/closet/upload",
        headers=headers,
        files=files
    )

    if response.status_code == 200:
        data = response.json()
        log(f"✅ 업로드 성공")
        log(f"   개수: {data.get('count')}개")
        log(f"   메시지: {data.get('message')}")

        # 업로드된 옷 정보 출력
        items = data.get('items', [])
        for item in items:
            log(f"   - ID: {item.get('id')}")
            log(f"     카테고리: {item.get('category')}")
            log(f"     색상: {item.get('color')}")
            log(f"     스타일: {item.get('style')}")
            log(f"     시즌: {item.get('season')}")
            log(f"     설명: {item.get('description')}")
            log(f"     이미지: {item.get('image_url')}")

        return True
    else:
        log(f"❌ 업로드 실패: {response.status_code}")
        log(f"   응답: {response.text}")
        return False

def test_get_closet(token):
    """4단계: 옷장 조회"""
    log("4단계: 옷장 목록 조회")

    headers = {"Authorization": f"Bearer {token}"}
    response = requests.get(
        f"{API_URL}/closet",
        headers=headers
    )

    if response.status_code == 200:
        data = response.json()
        # 응답이 list인지 dict인지 확인
        items = data if isinstance(data, list) else data.get('items', [])
        log(f"✅ 조회 성공")
        log(f"   전체 옷 개수: {len(items)}개")

        if items:
            log("   최근 옷들:")
            for item in items[:3]:  # 최근 3개만 표시
                log(f"   - {item.get('description')} ({item.get('category')}, {item.get('color')})")

        return True
    else:
        log(f"❌ 조회 실패: {response.status_code}")
        log(f"   응답: {response.text}")
        return False

def test_recommend_outfit(token):
    """5단계: 옷 조합 추천"""
    log("5단계: 옷 조합 추천 (AI)")

    headers = {"Authorization": f"Bearer {token}"}
    response = requests.get(
        f"{API_URL}/recommend-outfit?city=Seoul",
        headers=headers
    )

    if response.status_code == 200:
        data = response.json()
        log(f"✅ 추천 성공")
        log(f"   도시: {data.get('city')}")

        weather = data.get('weather', {})
        log(f"   날씨 정보:")
        log(f"   - 기온: {weather.get('temperature')}°C")
        log(f"   - 습도: {weather.get('humidity')}%")
        log(f"   - 상태: {weather.get('weather_description')}")

        outfit = data.get('outfit', {})
        log(f"   추천 이유: {outfit.get('explanation')[:100]}...")

        items = outfit.get('items', [])
        log(f"   추천 옷 개수: {len(items)}개")
        for item in items:
            log(f"   - {item.get('description')} ({item.get('category')})")

        return True
    else:
        log(f"❌ 추천 실패: {response.status_code}")
        log(f"   응답: {response.text}")
        return False

def main():
    """전체 테스트 실행"""
    log(f"옷 업로드 기능 테스트 시작")
    log(f"서버: {API_URL}")
    log("")

    # 1단계: 등록
    if not test_register():
        log("등록 실패. 테스트 중단")
        return False

    log("")

    # 2단계: 로그인
    token = test_login()
    if not token:
        log("로그인 실패. 테스트 중단")
        return False

    log("")

    # 3단계: 옷 업로드
    if not test_upload_outfit(token):
        log("업로드 실패. 추가 단계 건너뜀")

    log("")

    # 4단계: 옷장 조회
    if not test_get_closet(token):
        log("조회 실패. 계속 진행")

    log("")

    # 5단계: 옷 조합 추천
    if not test_recommend_outfit(token):
        log("추천 실패. 추가 단계 건너뜀")

    log("")
    log("테스트 완료!")
    return True

if __name__ == "__main__":
    try:
        success = main()
        sys.exit(0 if success else 1)
    except Exception as e:
        log(f"❌ 테스트 중 오류 발생: {e}")
        import traceback
        traceback.print_exc()
        sys.exit(1)
