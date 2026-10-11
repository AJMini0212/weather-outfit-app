# WeatherStyle 백엔드 로컬 실행 스크립트 (Windows PowerShell)
#   사용법:  .\run_local.ps1
#
# 이 프로젝트는 Google Cloud(Cloud Run/Cloud SQL/Cloud Storage)를 쓰지 않는다.
# DB 는 SQLite 파일, 옷장 이미지는 uploads/closet/ 에 저장된다.

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$python = Join-Path $PSScriptRoot "venv\Scripts\python.exe"

if (-not (Test-Path $python)) {
    Write-Host "[설정] venv 가 없습니다. 생성합니다..." -ForegroundColor Yellow
    python -m venv venv
    & $python -m pip install --upgrade pip
    & $python -m pip install -r requirements.txt
}

if (-not (Test-Path ".env")) {
    Write-Host "[설정] .env 가 없습니다. .env.example 을 복사했습니다." -ForegroundColor Yellow
    Write-Host "       API 키를 채운 뒤 다시 실행하세요." -ForegroundColor Yellow
    Copy-Item ".env.example" ".env"
    exit 1
}

Write-Host ""
Write-Host "  백엔드:   http://127.0.0.1:8000" -ForegroundColor Cyan
Write-Host "  웹 앱:    http://127.0.0.1:8000/        (web_build 가 있을 때)" -ForegroundColor Cyan
Write-Host "  API 문서: http://127.0.0.1:8000/docs" -ForegroundColor Cyan
Write-Host "  중지:     Ctrl+C" -ForegroundColor DarkGray
Write-Host ""

& $python -m uvicorn main:app --reload --host 127.0.0.1 --port 8000
