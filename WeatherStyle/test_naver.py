# -*- coding: utf-8 -*-
"""네이버 검색 API 진단 스크립트.

네이버 쇼핑 검색 API(/v1/search/shop.json)는 2026-07-31 자로 완전히 종료되었고
NAVER API HUB 이관 대상에서도 제외되어 공식 대체 API가 없다.
쇼핑인사이트(datalab/shopping)는 카테고리별 클릭 추이를 상대값으로만 주므로
상품명·가격·이미지·링크를 복원할 수 없어 대체가 되지 않는다.

이 스크립트는 그 사실을 눈으로 확인하는 용도로 남겨 둔다.
쇼핑만 404(SE05)이고 블로그는 200 이면 "키 문제가 아니라 API 종료" 라는 뜻이다.

실행: ./venv/Scripts/python.exe -X utf8 test_naver.py
"""
import os

import requests
from dotenv import load_dotenv

load_dotenv(".env")

# 종료된 API 의 키는 .env 에서 주석 처리해 두었으므로, 확인하려면 직접 환경변수로 넘긴다.
cid = os.getenv("NAVER_CLIENT_ID", "")
sec = os.getenv("NAVER_CLIENT_SECRET", "")
if not cid or not sec:
    raise SystemExit(
        "NAVER_CLIENT_ID/SECRET 가 설정되지 않았습니다.\n"
        "쇼핑 검색 API 는 이미 종료되었으므로 이 진단은 선택 사항입니다."
    )

headers = {"X-Naver-Client-Id": cid, "X-Naver-Client-Secret": sec}
targets = [
    ("쇼핑  (종료 예상)", "https://openapi.naver.com/v1/search/shop.json"),
    ("블로그(정상 예상)", "https://openapi.naver.com/v1/search/blog.json"),
]

for label, url in targets:
    try:
        r = requests.get(
            url, headers=headers, params={"query": "셔츠", "display": 3}, timeout=10
        )
        print(f"[{label}] HTTP {r.status_code}  {r.text[:120]}")
    except Exception as e:
        print(f"[{label}] 예외: {e}")
