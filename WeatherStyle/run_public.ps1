# WeatherStyle 외부 공개 실행 스크립트 (Windows PowerShell)
#   사용법:  .\run_public.ps1
#
# 이 PC 에서 백엔드(웹 앱 포함)를 띄우고 인터넷 공개 주소(https)를 만든다.
#   1) Tailscale Funnel 고정 주소(https://<PC이름>.<tailnet>.ts.net)가 인터넷에서 열리면 그 주소로 공개
#   2) 아직 안 열리면 Cloudflare 임시 터널로 공개 (실행할 때마다 주소가 바뀜)
#   - 이 창을 닫거나 Ctrl+C 를 누르면 공개가 끝나고, 이 스크립트가 띄운 백엔드도 함께 종료된다.
#   - 공개하는 동안 PC 가 켜져 있어야 하고, 절전 모드에 들어가면 접속이 끊긴다.
# 웹 앱은 접속한 주소를 백엔드 주소로 쓰므로 별도 설정 없이 공개 주소에서 그대로 동작한다.

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$python = Join-Path $PSScriptRoot "venv\Scripts\python.exe"
if (-not (Test-Path $python)) { Write-Host "[오류] venv 가 없습니다. 먼저 .\run_local.ps1 을 한 번 실행하세요." -ForegroundColor Red; exit 1 }
if (-not (Test-Path ".env")) { Write-Host "[오류] .env 가 없습니다. .env.example 을 복사해 키를 채우세요." -ForegroundColor Red; exit 1 }
if (-not (Test-Path "web_build\index.html")) { Write-Host "[오류] web_build 가 없습니다. flutter build web 결과를 복사하세요 (CLAUDE.md 참고)." -ForegroundColor Red; exit 1 }

$cloudflared = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
if (-not $cloudflared) {
    $cloudflared = Get-ChildItem "C:\Program Files*\cloudflared\cloudflared.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $cloudflared) {
    Write-Host "[오류] cloudflared 가 없습니다. 설치: winget install --id Cloudflare.cloudflared -e" -ForegroundColor Red; exit 1
}

# 이미 8000 포트에서 백엔드가 떠 있으면 그대로 쓰고, 아니면 새로 띄운다
$backend = $null
$running = $false
try { $running = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 "http://127.0.0.1:8000/healthz").StatusCode -eq 200 } catch {}
if (-not $running) {
    Write-Host "[1/2] 백엔드 시작 중..." -ForegroundColor Cyan
    $backend = Start-Process -FilePath $python -ArgumentList "-X","utf8","-m","uvicorn","main:app","--host","127.0.0.1","--port","8000" -PassThru -NoNewWindow
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        try { if ((Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "http://127.0.0.1:8000/healthz").StatusCode -eq 200) { $running = $true; break } } catch {}
    }
    if (-not $running) { Write-Host "[오류] 백엔드가 30초 안에 응답하지 않았습니다." -ForegroundColor Red; if ($backend) { Stop-Process -Id $backend.Id -Force }; exit 1 }
} else {
    Write-Host "[1/2] 이미 실행 중인 백엔드(127.0.0.1:8000)를 사용합니다." -ForegroundColor Cyan
}

# Tailscale Funnel: 고정 주소가 공개 DNS 에 등록돼 있어야 외부에서 열린다 (Google DNS-over-HTTPS 로 확인)
$tailscale = "C:\Program Files\Tailscale\tailscale.exe"
$funnelHost = $null
if (Test-Path $tailscale) {
    try { $funnelHost = ((& $tailscale status --json | ConvertFrom-Json).Self.DNSName).TrimEnd(".") } catch {}
}
$funnelPublic = $false
if ($funnelHost) {
    try {
        $dns = Invoke-RestMethod -TimeoutSec 10 "https://dns.google/resolve?name=$funnelHost&type=A"
        $funnelPublic = [bool]($dns.Answer | Where-Object { $_.type -eq 1 })
    } catch {}
}

if ($funnelPublic) {
    & $tailscale funnel --bg 8000 | Out-Null
    Write-Host ""
    Write-Host "[2/2] 고정 주소로 공개 중:  https://$funnelHost" -ForegroundColor Green
    Write-Host "      종료: Ctrl+C (Funnel 도 함께 끕니다)" -ForegroundColor DarkGray
    try {
        while ($true) { Start-Sleep -Seconds 3600 }
    } finally {
        & $tailscale funnel --https=443 off | Out-Null
        if ($backend -and -not $backend.HasExited) { Stop-Process -Id $backend.Id -Force }
    }
} else {
    if ($funnelHost) {
        Write-Host "[안내] 고정 주소 https://$funnelHost 는 아직 인터넷에 공개되지 않았습니다 (공개 DNS 미등록)." -ForegroundColor Yellow
    }
    Write-Host "[2/2] 임시 주소 만드는 중... 아래 로그의 https://....trycloudflare.com 이 접속 주소입니다." -ForegroundColor Cyan
    Write-Host "      종료: Ctrl+C" -ForegroundColor DarkGray
    try {
        & $cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8000
    } finally {
        if ($backend -and -not $backend.HasExited) { Stop-Process -Id $backend.Id -Force }
    }
}
