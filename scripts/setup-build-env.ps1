#Requires -Version 7
<#
.SYNOPSIS
    AxLink 빌드 환경 설치 스크립트

.DESCRIPTION
    RustDesk 기반 AxLink 빌드에 필요한 도구를 설치한다.
    - VS2022 BuildTools (C++ 워크로드)
    - LLVM (libclang, bindgen용)
    - Flutter 3.24.5+
    - vcpkg + 네이티브 의존성 (libvpx, libyuv, opus, aom)
    - WiX Toolset v4 (MSI 빌드용)

    Rust nightly, Python 3은 이미 설치 완료 상태.

.NOTES
    관리자 권한으로 실행 필요:
      Start-Process pwsh -ArgumentList "-File setup-build-env.ps1" -Verb RunAs
    또는 Claude Code 프롬프트에서:
      ! Start-Process pwsh -ArgumentList "-ExecutionPolicy Bypass -File C:\Onedrive\문서\_Obsidian\_app\AxLink\scripts\setup-build-env.ps1" -Verb RunAs -Wait
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$VCPKG_ROOT = "$env:USERPROFILE\vcpkg"
$FLUTTER_ROOT = "C:\flutter"
$FLUTTER_VERSION = "3.32.0"   # 3.24.5+ 조건 충족하는 최신 stable

function Write-Step { param([string]$msg) Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Write-OK   { param([string]$msg) Write-Host "    [OK] $msg" -ForegroundColor Green }
function Write-Skip { param([string]$msg) Write-Host "    [--] $msg (이미 설치됨, 건너뜀)" -ForegroundColor Yellow }
function Write-Fail { param([string]$msg) Write-Host "    [!!] $msg" -ForegroundColor Red }

# ─────────────────────────────────────────────────
# 0. 관리자 권한 확인
# ─────────────────────────────────────────────────
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Fail "관리자 권한으로 실행해야 합니다. 아래 명령어를 PowerShell 7에서 실행하세요:"
    Write-Host "  Start-Process pwsh -ArgumentList '-ExecutionPolicy Bypass -File $PSCommandPath' -Verb RunAs -Wait" -ForegroundColor White
    exit 1
}

# ─────────────────────────────────────────────────
# 1. VS2022 Build Tools (C++ 워크로드 + Windows SDK)
# ─────────────────────────────────────────────────
Write-Step "Visual Studio 2022 Build Tools 설치"

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vsInstalled = $false
if (Test-Path $vswhere) {
    $vsInfo = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Workload.VCTools -format json 2>$null | ConvertFrom-Json
    if ($vsInfo) { $vsInstalled = $true }
}

if ($vsInstalled) {
    Write-Skip "VS2022 Build Tools (C++ 워크로드 포함)"
} else {
    Write-Host "    VS2022 Build Tools 다운로드 및 설치 중... (약 3~5GB, 10~20분 소요)" -ForegroundColor Yellow
    winget install Microsoft.VisualStudio.2022.BuildTools `
        --override "--add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621 --includeRecommended --quiet --norestart --wait" `
        --accept-package-agreements --accept-source-agreements --silent 2>&1
    Write-OK "VS2022 Build Tools 설치 완료"
}

# ─────────────────────────────────────────────────
# 2. LLVM (libclang — Rust bindgen용)
# ─────────────────────────────────────────────────
Write-Step "LLVM 설치"

$llvmBin = "C:\Program Files\LLVM\bin\clang.exe"
if (Test-Path $llvmBin) {
    $llvmVer = (& $llvmBin --version 2>&1) -replace ".*version (\S+).*",'$1'
    Write-Skip "LLVM $llvmVer"
} else {
    Write-Host "    LLVM 설치 중... (~1GB)" -ForegroundColor Yellow
    winget install LLVM.LLVM --accept-package-agreements --accept-source-agreements --silent 2>&1
    Write-OK "LLVM 설치 완료"
}

# LLVM PATH + 환경변수 등록
$llvmBinDir = "C:\Program Files\LLVM\bin"
[System.Environment]::SetEnvironmentVariable("LIBCLANG_PATH", $llvmBinDir, "Machine")
$env:LIBCLANG_PATH = $llvmBinDir
Write-OK "LIBCLANG_PATH = $llvmBinDir"

# ─────────────────────────────────────────────────
# 3. Flutter
# ─────────────────────────────────────────────────
Write-Step "Flutter $FLUTTER_VERSION 설치"

$flutterExe = "$FLUTTER_ROOT\bin\flutter.bat"
if (Test-Path $flutterExe) {
    $flutterVer = (& $flutterExe --version 2>&1 | Select-String "Flutter" | Select-Object -First 1).ToString().Trim()
    Write-Skip "Flutter ($flutterVer)"
} else {
    Write-Host "    Flutter 다운로드 중... (~1.5GB)" -ForegroundColor Yellow
    $zipUrl  = "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_${FLUTTER_VERSION}-stable.zip"
    $zipPath = "$env:TEMP\flutter_windows_${FLUTTER_VERSION}-stable.zip"

    Write-Host "    URL: $zipUrl"
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing

    Write-Host "    압축 해제 중..."
    Expand-Archive -Path $zipPath -DestinationPath "C:\" -Force
    Remove-Item $zipPath

    Write-OK "Flutter 설치 완료 → C:\flutter"
}

# Flutter PATH 등록 (Machine 레벨)
$flutterBin = "$FLUTTER_ROOT\bin"
$machinePath = [System.Environment]::GetEnvironmentVariable("PATH", "Machine")
if ($machinePath -notlike "*$flutterBin*") {
    [System.Environment]::SetEnvironmentVariable("PATH", "$machinePath;$flutterBin", "Machine")
    $env:PATH += ";$flutterBin"
    Write-OK "Flutter PATH 등록: $flutterBin"
} else {
    Write-Skip "Flutter PATH (이미 등록됨)"
}

# Flutter precache (Windows 전용 바이너리)
Write-Host "    flutter precache --windows..." -ForegroundColor Yellow
& "$flutterBin\flutter.bat" config --no-analytics 2>&1 | Out-Null
& "$flutterBin\flutter.bat" precache --windows 2>&1

# ─────────────────────────────────────────────────
# 4. vcpkg 설치 + 네이티브 의존성
# ─────────────────────────────────────────────────
Write-Step "vcpkg 설치"

if (Test-Path "$VCPKG_ROOT\vcpkg.exe") {
    Write-Skip "vcpkg ($VCPKG_ROOT)"
} else {
    Write-Host "    vcpkg git clone 중..."
    git clone https://github.com/microsoft/vcpkg.git $VCPKG_ROOT 2>&1
    Write-Host "    vcpkg bootstrap 중..."
    & "$VCPKG_ROOT\bootstrap-vcpkg.bat" -disableMetrics 2>&1
    Write-OK "vcpkg 설치 완료"
}

# VCPKG_ROOT 환경변수 등록
[System.Environment]::SetEnvironmentVariable("VCPKG_ROOT", $VCPKG_ROOT, "Machine")
$env:VCPKG_ROOT = $VCPKG_ROOT
Write-OK "VCPKG_ROOT = $VCPKG_ROOT"

# vcpkg PATH 등록
$machinePath = [System.Environment]::GetEnvironmentVariable("PATH", "Machine")
if ($machinePath -notlike "*$VCPKG_ROOT*") {
    [System.Environment]::SetEnvironmentVariable("PATH", "$machinePath;$VCPKG_ROOT", "Machine")
    $env:PATH += ";$VCPKG_ROOT"
}

# 네이티브 의존성 설치 (각 수백 MB ~ 수 GB, 총 ~5GB)
Write-Step "vcpkg 네이티브 의존성 설치 (libvpx, libyuv, opus, aom — 총 ~5GB)"
Write-Host "    이 단계는 30~60분 소요될 수 있습니다." -ForegroundColor Yellow

$packages = @("libvpx:x64-windows-static", "libyuv:x64-windows-static", "opus:x64-windows-static", "aom:x64-windows-static")
foreach ($pkg in $packages) {
    Write-Host "    설치 중: $pkg"
    & "$VCPKG_ROOT\vcpkg.exe" install $pkg 2>&1
}

# vcpkg integrate (MSVC에서 자동 인식)
& "$VCPKG_ROOT\vcpkg.exe" integrate install 2>&1

Write-OK "vcpkg 의존성 설치 완료"

# ─────────────────────────────────────────────────
# 5. WiX Toolset v4 (MSI 빌드용)
# ─────────────────────────────────────────────────
Write-Step "WiX Toolset v4 설치"

$wixExe = (Get-Command wix -ErrorAction SilentlyContinue)
if ($wixExe) {
    Write-Skip "WiX Toolset v4 ($($wixExe.Source))"
} else {
    Write-Host "    .NET tool 로 wix 설치 중..."
    dotnet tool install --global wix 2>&1
    Write-OK "WiX Toolset v4 설치 완료"
}

# WiX Extensions (UI, Util, Firewall)
Write-Host "    WiX extensions 추가..."
wix extension add WixToolset.UI.wixext 2>&1
wix extension add WixToolset.Util.wixext 2>&1
wix extension add WixToolset.Firewall.wixext 2>&1
Write-OK "WiX extensions 등록 완료"

# ─────────────────────────────────────────────────
# 6. Rust nightly 타겟 확인
# ─────────────────────────────────────────────────
Write-Step "Rust nightly 설정 확인"
rustup toolchain list 2>&1 | Select-String "nightly"
rustup target add x86_64-pc-windows-msvc --toolchain nightly 2>&1
Write-OK "Rust nightly x86_64-pc-windows-msvc 타겟 등록"

# ─────────────────────────────────────────────────
# 완료 요약
# ─────────────────────────────────────────────────
Write-Host "`n" + "="*60 -ForegroundColor Green
Write-Host "빌드 환경 설치 완료!" -ForegroundColor Green
Write-Host "="*60 -ForegroundColor Green
Write-Host ""
Write-Host "환경 변수 (새 터미널에서 적용됨):"
Write-Host "  VCPKG_ROOT     = $env:VCPKG_ROOT"
Write-Host "  LIBCLANG_PATH  = $env:LIBCLANG_PATH"
Write-Host "  PATH에 추가됨: Flutter, vcpkg"
Write-Host ""
Write-Host "다음 단계 — 새 터미널에서 실행:"
Write-Host "  cd C:\Onedrive\문서\_Obsidian\_app\AxLink" -ForegroundColor White
Write-Host "  python res\msi\preprocess.py --app-name AxLink --manufacturer AxiomLab --installer-type master -d <빌드_출력_경로>" -ForegroundColor White
Write-Host "  cargo build --release" -ForegroundColor White
Write-Host ""
