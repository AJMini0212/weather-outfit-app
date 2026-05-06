# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

날씨 정보를 보여주고 날씨에 따른 의상을 AI로 추천해주는 앱. Python FastAPI 백엔드와 Flutter 프론트엔드로 구성.

## Directory Structure

```
Weather/
├── WeatherStyle/         # Python FastAPI 백엔드
│   ├── main.py           # 메인 서버 (유일한 엔드포인트 포함)
│   └── test.py           # Gemini API 연결 테스트용
└── flutter/
    └── weather_outfit_app/  # Flutter 앱
        └── lib/main.dart    # 앱 전체 코드 (단일 파일)
```

## Commands

### 백엔드 실행
```bash
cd WeatherStyle
uvicorn main:app --reload
# 서버: http://127.0.0.1:8000
```

### Flutter 앱 실행
```bash
cd flutter/weather_outfit_app
flutter pub get
flutter run
```

### Flutter 테스트
```bash
cd flutter/weather_outfit_app
flutter test                          # 전체 테스트
flutter test test/widget_test.dart    # 단일 테스트 파일
```

### Flutter 분석 (린트)
```bash
cd flutter/weather_outfit_app
flutter analyze
```

### Gemini API 연결 확인
```bash
cd WeatherStyle
python test.py
```

## Architecture

### 데이터 흐름
1. Flutter 앱이 `http://127.0.0.1:8000/recommend-smart?city=Seongnam&age=20대&style=캐주얼` 로 GET 요청
2. 백엔드가 OpenWeatherMap API에서 실시간 날씨 데이터 조회
3. 날씨 + 사용자 프로필을 Gemini AI에 전달해 의상 추천 텍스트 생성
4. Flutter가 응답을 파싱해 Home/Weather 탭 UI 업데이트

### 백엔드 API 응답 스키마 (`/recommend-smart`)
```json
{
  "city": "Seongnam",
  "temperature": 15.3,
  "wind_speed": 2.1,
  "weather_status": "맑음",
  "user_profile": {"age": "20대", "style": "캐주얼"},
  "ai_recommendation": "오늘은 ..."
}
```
> **주의:** `humidity`는 현재 백엔드 응답에 포함되지 않음. Flutter는 `data['humidity'] ?? 0.0`으로 처리 중.

### Flutter 앱 구조 (`lib/main.dart` 단일 파일)
- `WeatherStyleApp` — MaterialApp 루트, Pretendard 폰트, Material 3 테마
- `MainScreen` (StatefulWidget) — 5탭 BottomNavigationBar 관리 + 모든 공유 상태 보유
  - 탭 0 (Home/OOTD): 실시간 날씨 + AI 추천 표시
  - 탭 1 (Weather): 온도/풍속/습도 상세 정보
  - 탭 2–4 (Search/Cart/MyPage): 정적 UI 플레이스홀더

모든 네트워크 상태(`_isLoading`, `_errorMessage`)와 날씨 데이터(`_temperature`, `_weatherStatus` 등)는 `_MainScreenState`에서 중앙 관리됨.

### Android 에뮬레이터에서 실행 시
Flutter의 API URL을 `127.0.0.1` → `10.0.2.2` 로 변경 필요 (`main.dart` 내 주석 참조).
