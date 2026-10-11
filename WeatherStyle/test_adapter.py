# -*- coding: utf-8 -*-
"""상품 공급원 어댑터 + 네이버 검색 헬퍼 자체 점검 (API 키·네트워크 없이 동작).

실행: ./venv/Scripts/python.exe -X utf8 test_adapter.py
"""
import sys

sys.stdout.reconfigure(encoding="utf-8")

import main

ok = True


def check(label, cond, detail=""):
    global ok
    if not cond:
        ok = False
    print(f"  [{'PASS' if cond else 'FAIL'}] {label}" + (f" — {detail}" if detail else ""))


# ───────────────────────────── 1. 11번가 XML 파싱 ─────────────────────────────
SAMPLE_11ST = """<?xml version="1.0" encoding="UTF-8"?>
<ProductSearchResponse>
  <Request><Keyword>셔츠</Keyword><TotalCount>1342</TotalCount></Request>
  <Products>
    <Product>
      <ProductCode>1234567890</ProductCode>
      <ProductName>옥스포드 긴팔 셔츠 (화이트)</ProductName>
      <ProductPrice>39,900</ProductPrice>
      <SalePrice>29,900</SalePrice>
      <ProductImage>http://cdn.11st.co.kr/img/1.jpg</ProductImage>
      <Seller>베이직하우스</Seller>
    </Product>
    <Product>
      <ProductCode>2222222222</ProductCode>
      <ProductName>린넨 반팔 셔츠</ProductName>
      <ProductPrice>25000</ProductPrice>
      <ProductImage>http://cdn.11st.co.kr/img/2.jpg</ProductImage>
      <Seller>무지</Seller>
    </Product>
    <Product>
      <ProductCode>3333333333</ProductCode>
      <ProductName>이미지 없음 (제외돼야 함)</ProductName>
      <ProductPrice>10000</ProductPrice>
      <ProductImage></ProductImage>
    </Product>
  </Products>
</ProductSearchResponse>
"""


class FakeResponse:
    encoding = "utf-8"

    def __init__(self, text="", payload=None, status=200):
        self.text = text
        self._payload = payload
        self.status_code = status

    def json(self):
        return self._payload


captured = {}


def fake_get_11st(url, params=None, timeout=None, **kw):
    captured["params"] = params
    return FakeResponse(text=SAMPLE_11ST)


print("1) 11번가 XML 파싱")
main.requests.get = fake_get_11st
main.ELEVENST_API_KEY = "x" * 32
items, total = main._search_11st("셔츠", size=20, start=41)
check("이미지 없는 상품 제외 (3 → 2)", len(items) == 2, f"{len(items)}건")
check("TotalCount 파싱", total == 1342, str(total))
check("SalePrice 우선", items[0]["price"] == 29900, str(items[0]["price"]))
check("콤마 없는 가격", items[1]["price"] == 25000, str(items[1]["price"]))
check("Seller → brand", items[0]["brand"] == "베이직하우스", items[0]["brand"])
check("start=41,size=20 → pageNum=3", captured["params"]["pageNum"] == 3)
main._search_11st("x", size=999, start=1)
check("pageSize 상한 200", captured["params"]["pageSize"] == 200)

# ──────────────────────── 2. 네이버 이미지 검색 파싱 ────────────────────────
SAMPLE_IMAGE = {
    "total": 113108784,
    "items": [
        {"title": "[데일라] 스탠다드 <b>셔츠</b>(6color) : Daila",
         "link": "http://shop1.phinf.naver.net/a.jpg",
         "thumbnail": "https://search.pstatic.net/thumb/a.jpg",
         "sizewidth": "1000", "sizeheight": "1200"},
        {"title": "H&amp;M 체크 <b>셔츠</b> : H&amp;M",
         "link": "http://shop1.phinf.naver.net/b.jpg",
         "thumbnail": "https://search.pstatic.net/thumb/b.jpg",
         "sizewidth": "900", "sizeheight": "900"},
        # 썸네일 중복 → 제거돼야 함
        {"title": "중복 이미지 : 판매자",
         "link": "http://shop1.phinf.naver.net/b.jpg",
         "thumbnail": "https://search.pstatic.net/thumb/b.jpg",
         "sizewidth": "900", "sizeheight": "900"},
        # 판매자 구분자 없음 → 제목 전체가 name
        {"title": "레이어드룩의 계절",
         "link": "http://img.example.com/c.jpg",
         "thumbnail": "https://search.pstatic.net/thumb/c.jpg",
         "sizewidth": "800", "sizeheight": "600"},
    ],
}

print("\n2) 네이버 이미지 검색 파싱")
main.requests.get = lambda url, headers=None, params=None, timeout=None, **kw: (
    captured.update({"params": params, "url": url}) or FakeResponse(payload=SAMPLE_IMAGE)
)
main.NAVER_CLIENT_ID, main.NAVER_CLIENT_SECRET = "id", "secret"
items, total = main._search_image("셔츠", size=20, start=1)
check("썸네일 중복 제거 (4 → 3)", len(items) == 3, f"{len(items)}건")
check("total 파싱", total == 113108784, str(total))
check("<b> 태그 제거", "<b>" not in items[0]["name"], items[0]["name"])
check("'상품명 : 판매자' 분리", items[0]["name"] == "[데일라] 스탠다드 셔츠(6color)"
      and items[0]["brand"] == "Daila", f"{items[0]['name']} / {items[0]['brand']}")
check("HTML 엔티티 디코딩 (&amp; → &)", items[1]["name"] == "H&M 체크 셔츠"
      and items[1]["brand"] == "H&M", f"{items[1]['name']} / {items[1]['brand']}")
check("구분자 없으면 제목 전체가 name", items[2]["name"] == "레이어드룩의 계절"
      and items[2]["brand"] == "", f"{items[2]['name']} / {items[2]['brand']!r}")
check("가격 없음 (0)", all(i["price"] == 0 for i in items))
check("image_url=썸네일, full_image_url=원본",
      items[0]["image_url"].startswith("https://search.pstatic.net")
      and items[0]["full_image_url"].startswith("http://shop1.phinf"))
check("id 는 원본 URL 해시로 안정적", items[0]["id"] == main.hashlib.md5(
      b"http://shop1.phinf.naver.net/a.jpg").hexdigest()[:16], items[0]["id"])
main._search_image("x", size=999, start=1)
check("display 상한 100", captured["params"]["display"] == 100, str(captured["params"]["display"]))

print("\n3) Product 변환")
p = main._to_product(items[0], "상의")
check("imageUrl 프록시 경유", p["imageUrl"].startswith("/product-image?url="))
check("purchasable=False (가격 0)", p["purchasable"] is False)
check("fullImageUrl 전달", p["fullImageUrl"].endswith("a.jpg"))
p2 = main._to_product({"id": "1", "name": "n", "brand": "b", "price": 29900,
                       "image_url": "http://x/y.jpg"}, "상의")
check("purchasable=True (가격 있음)", p2["purchasable"] is True)

# ──────────────────────────── 4. 오타 변환 ────────────────────────────
print("\n4) 오타 변환")
main.requests.get = lambda *a, **k: FakeResponse(payload={"errata": "셔츠"})
check("교정됨", main._correct_typo("셧츠") == "셔츠")
main.requests.get = lambda *a, **k: FakeResponse(payload={"errata": ""})
check("교정 결과 없으면 원문 유지", main._correct_typo("셔츠") == "셔츠")
main.requests.get = lambda *a, **k: FakeResponse(payload=None, status=500)
check("API 실패 시 원문 유지", main._correct_typo("셔츠") == "셔츠")

# ──────────────────────── 5. 거리 계산 / 매장 병합 ────────────────────────
print("\n5) 근처 매장")
d = main._haversine_km(37.4477, 127.1683, 37.4477, 127.1683)
check("같은 좌표 → 0km", d == 0, str(d))
d = main._haversine_km(37.4477, 127.1683, 37.5665, 126.9780)
check("성남↔서울시청 ≈ 21km", 18 < d < 24, f"{d:.1f}km")

print("  -- 도시명 한글 변환 --")
for raw, expected in [
    ("Seongnam-si", "성남"), ("Seoul", "서울"), ("Suwon-si", "수원"),
    ("Jeju-do", "제주"), ("성남", "성남"), ("", ""),
]:
    got = main._to_korean_region(raw)
    check(f"{raw!r} → {expected!r}", got == expected, repr(got))
check("표에 없으면 원문 유지", main._to_korean_region("Nowhere-si") == "Nowhere-si",
      main._to_korean_region("Nowhere-si"))

SAMPLE_LOCAL = {"items": [
    {"title": "H&amp;M <b>판교</b>점", "category": "쇼핑,유통>캐주얼웨어",
     "roadAddress": "경기도 성남시 분당구 판교역로 1", "address": "구주소",
     "telephone": "", "link": "http://x", "mapx": "1271243478", "mapy": "373853281"},
    {"title": "중복 매장", "category": "c", "roadAddress": "같은 주소",
     "telephone": "", "link": "", "mapx": "0", "mapy": "0"},
    {"title": "중복 매장", "category": "c", "roadAddress": "같은 주소",
     "telephone": "", "link": "", "mapx": "0", "mapy": "0"},
]}
main._store_cache.clear()
main.requests.get = lambda *a, **k: FakeResponse(payload=SAMPLE_LOCAL)
stores = main._fetch_stores("성남")
check("이름+주소 기준 중복 제거", len(stores) == 2, f"{len(stores)}건")
hm = stores[0]
check("매장명 엔티티·태그 정리", hm["name"] == "H&M 판교점", hm["name"])
check("mapx/mapy → 경도/위도 (1e7 분할)",
      abs(hm["lon"] - 127.1243478) < 1e-6 and abs(hm["lat"] - 37.3853281) < 1e-6,
      f"{hm['lat']}, {hm['lon']}")
check("도로명주소 우선", hm["address"] == "경기도 성남시 분당구 판교역로 1")

print("\n6) 공급원 선택")
main.PRODUCT_API_PROVIDER = ""
main.ELEVENST_API_KEY = ""  # 앞 단계에서 설정한 11번가 키 해제
main.NAVER_CLIENT_ID, main.NAVER_CLIENT_SECRET = "id", "secret"
check("네이버 키만 있으면 image 선택", main._active_provider() == "image",
      str(main._active_provider()))
main.ELEVENST_API_KEY = "x" * 32
check("11번가 키도 있으면 image 가 우선", main._active_provider() == "image",
      str(main._active_provider()))
main.NAVER_CLIENT_ID = main.NAVER_CLIENT_SECRET = ""
check("네이버 키 없으면 11st 로 넘어감", main._active_provider() == "11st",
      str(main._active_provider()))
main.ELEVENST_API_KEY = ""
check("키 모두 없으면 None", main._active_provider() is None,
      str(main._active_provider()))
main.PRODUCT_API_PROVIDER = "naver"
check("naver 는 종료 → 빈 결과", main._provider_search("셔츠") == ([], 0))
main.PRODUCT_API_PROVIDER = "없는것"
check("알 수 없는 공급원 → None", main._active_provider() is None)

main.PRODUCT_API_PROVIDER = "11st"
main.ELEVENST_API_KEY = "x" * 32


def boom(*a, **k):
    raise ConnectionError("네트워크 끊김")


main.requests.get = boom
check("예외 → ([], 0) 폴백", main._provider_search("셔츠") == ([], 0))

print("\n" + ("전체 통과" if ok else "실패 항목 있음"))
sys.exit(0 if ok else 1)
