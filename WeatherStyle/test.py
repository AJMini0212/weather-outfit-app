from google import genai

# 발급받은 Gemini API 키를 넣어주세요
GEMINI_API_KEY = "REMOVED_GEMINI_API_KEY"

client = genai.Client(api_key=GEMINI_API_KEY)

print("OK - 내 API 키로 쓸 수 있는 텍스트 생성 모델 목록:")
try:
    for m in client.models.list():
        if 'generateContent' in (m.supported_actions or []):
            print(f"- {m.name}")
except Exception as e:
    print(f"에러 발생: {e}")
