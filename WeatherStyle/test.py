import os
from google import genai
from dotenv import load_dotenv

# .env 파일에서 GEMINI_API_KEY 를 읽습니다 (소스에 키를 적지 마세요)
load_dotenv()

GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "")
if not GEMINI_API_KEY:
    raise SystemExit("GEMINI_API_KEY 가 설정되지 않았습니다. WeatherStyle/.env 를 확인하세요.")

client = genai.Client(api_key=GEMINI_API_KEY)

print("OK - 내 API 키로 쓸 수 있는 텍스트 생성 모델 목록:")
try:
    for m in client.models.list():
        if 'generateContent' in (m.supported_actions or []):
            print(f"- {m.name}")
except Exception as e:
    print(f"에러 발생: {e}")
