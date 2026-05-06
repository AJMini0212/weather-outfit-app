# 동적 프롬프트 템플릿 사용 가이드

## 개요
이제 `/admin/prompts` 엔드포인트를 사용하여 다양한 템플릿을 생성하면, 앱이 **날씨, 기온, 스타일**에 따라 자동으로 최적의 템플릿을 선택합니다.

## 템플릿 생성 방법

### 1️⃣ 기본/기본값 템플릿 (모든 조건에 적용)
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "default",
    "description": "기본 템플릿 - 모든 조건에서 사용",
    "template": "오늘 {city}의 날씨는 {weather_description}이고, 기온은 {current_temp}도입니다.\n사용자는 {age}이고, {style} 스타일을 선호합니다.\n\n오늘 같은 날씨에 어울리는 캐주얼한 데일리룩을 추천해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

### 2️⃣ 날씨별 템플릿 (맑은 날, 비 오는 날 등)

#### 맑은 날씨
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "weather_맑음",
    "description": "맑은 날씨 전용 - 밝고 활동적인 코디",
    "template": "오늘은 {city}에서 정말 맑은 날씨네요! 기온은 {current_temp}도입니다.\n{age} 사용자가 {style} 스타일을 즐기는데, 이렇게 맑은 날씨에는 어떤 밝고 활동적인 옷이 좋을까요?\n\n햇빛 아래에서 돋보일 수 있는 색상과 소재를 추천해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

#### 비 오는 날씨
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "weather_비",
    "description": "비 오는 날씨 전용 - 방수 소재 강조",
    "template": "오늘은 {city}에서 비가 오네요. 기온은 {current_temp}도이고 풍속은 {wind_speed}m/s입니다.\n{age} 사용자가 {style} 스타일을 선호하는데, 이런 습한 날씨에는?\n\n방수 처리된 옷이나 빠르게 건조되는 소재를 추천해주세요. 우산과도 어울리는 색상이 좋아요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

#### 눈 오는 날씨
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "weather_눈",
    "description": "눈 오는 날씨 전용 - 따뜻함과 미학 동시에",
    "template": "오늘은 {city}에 눈이 소복이 내리네요. 기온은 {current_temp}도입니다.\n{age} 사용자가 {style} 스타일을 즐기는데, 겨울 눈 풍경에 어울리는 옷은?\n\n따뜻하면서도 우아한 느낌의 옷을 추천해주세요. 모자나 목도리로 포인트를 주는 것도 좋아요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

### 3️⃣ 온도별 템플릿

#### 더운 날씨 (25도 이상)
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "temp_hot",
    "description": "더운 날씨 - 통풍 좋은 옷 강조",
    "template": "오늘은 정말 더운 날이네요! {city}의 기온이 {current_temp}도까지 올랐어요.\n{age}의 {style} 스타일러를 위해 통풍이 잘 되고 가벼운 옷을 추천해주세요.\n\n린넨, 코튼 같은 통풍 좋은 소재와 밝은 색상을 강조해주세요. 자외선 차단도 중요해요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

#### 추운 날씨 (5도 이하)
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "temp_cold",
    "description": "추운 날씨 - 레이어링 강조",
    "template": "오늘은 정말 추워요. {city}의 기온이 {current_temp}도네요.\n{age}의 {style} 스타일를 유지하면서 따뜻하게 입을 방법은?\n\n레이어링으로 따뜻함과 스타일을 동시에 챙기세요. 울 소재, 두꺼운 외투, 긴팔 속옷을 강조해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

### 4️⃣ 스타일별 템플릿

#### 캐주얼
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "style_캐주얼",
    "description": "캐주얼 스타일 - 편하고 자연스러운 분위기",
    "template": "오늘 {city}의 날씨는 {weather_description}이고 기온은 {current_temp}도입니다.\n{age}의 사용자가 캐주얼한 일상 스타일을 원해요.\n\n편하면서도 자연스러운 느낌의 데일리룩을 추천해주세요. 청바지, 티셔츠, 스니커즈 같은 기본 아이템으로 조합해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

#### 정장
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "style_정장",
    "description": "정장 스타일 - 깔끔하고 전문적인",
    "template": "오늘 {city}의 날씨는 {weather_description}이고 기온은 {current_temp}도입니다.\n{age}의 전문가 이미지를 보여줄 수 있는 정장 코디를 원해요.\n\n깔끔하고 전문적인 느낌의 정장을 추천해주세요. 구성, 색상, 액세서리까지 신경써서 어드바이스해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

### 5️⃣ 혼합 템플릿 (가장 구체적) - 선택 사항

비 오면서 캐주얼한 코디를 원할 때:
```bash
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{
    "name": "weather_비_style_캐주얼",
    "description": "비 오면서 캐주얼하게 - 방수 기능과 캐주얼 느낌",
    "template": "오늘 {city}에 비가 오는데 {current_temp}도네요.\n{age}이 캐주얼하면서도 비에 대비할 수 있는 옷을 원해요.\n\n방수 처리된 재킷이나 방수 스니커즈를 활용한 편한 캐주얼 룩을 추천해주세요.\n답변은 친절하고 짧게 1-2문장으로 정리해주세요."
  }'
```

## 🎯 선택 우선순위 (자동으로 적용됨)

앱이 현재 날씨, 기온, 사용자 스타일을 분석하여 아래 순서로 가장 적합한 템플릿을 선택합니다:

1. **날씨 + 스타일** (가장 구체적) → `weather_비_style_캐주얼` ✨
2. **날씨만** → `weather_비` ⛈️
3. **스타일만** → `style_캐주얼` 👗
4. **온도 범위** → `temp_hot` / `temp_cold` 🌡️
5. **기본/기본값** → `default` 또는 `all` 📋
6. **활성 템플릿 중 무작위** → A/B 테스팅 🎲

## 📊 A/B 테스팅 방법

같은 범주에 여러 템플릿을 만들면 자동으로 무작위 선택됩니다:

```bash
# 버전 A
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{"name": "weather_맑음_v1", "template": "..."}'

# 버전 B
curl -X POST http://127.0.0.1:8000/admin/prompts \
  -H "Content-Type: application/json" \
  -d '{"name": "weather_맑음_v2", "template": "..."}'
```

양쪽 다 활성화하면 요청할 때마다 50% 확률로 선택됩니다.

## 🔌 모든 활용 예시

### 시나리오 1: 비오는 날 캐주얼 사용자
- 생성된 템플릿: `weather_비_style_캐주얼`
- **선택됨!** ✅

### 시나리오 2: 맑은 날 정장 사용자
- 생성된 템플릿: `weather_맑음` (있음)
- `style_정장` (있음)
- **선택 우선순위**: `weather_맑음_style_정장` (없음) → `weather_맑음` ✅

### 시나리오 3: 추운 날 스포츠 사용자
- 생성된 템플릿: `temp_cold` (있음)
- `style_스포츠` (없음)
- **선택 우선순위**: 조합 없음 → `temp_cold` ✅

## ✅ 체크리스트

- [ ] `default` 또는 `all` 기본 템플릿 만들기
- [ ] `weather_맑음`, `weather_비`, `weather_눈` 만들기
- [ ] `temp_hot`, `temp_cold` 만들기
- [ ] `style_캐주얼`, `style_정장` 만들기
- [ ] 원하는 템플릿에서 `is_active` = True로 활성화하기
- [ ] 앱 테스트: 다양한 조건에서 추천이 달라지는지 확인

## 💡 팁

1. **시작은 간단하게**: 먼저 `default` 기본값을 만들고, 날씨별 3~4개만 추가해보세요.
2. **A/B 테스팅**: 같은 범주에서 다른 톤의 템플릿 여러 개를 만들어 어떤 스타일의 추천이 사용자들에게 더 잘 반응하는지 확인해보세요.
3. **변수 활용**: `{city}`, `{current_temp}`, `{weather_description}`, `{age}`, `{style}` 등을 최대한 활용해서 개인화된 추천을 해보세요.
4. **피드백 수집**: 사용자들의 반응을 보고 부족한 시나리오가 있으면 그에 맞는 템플릿을 추가하세요.
