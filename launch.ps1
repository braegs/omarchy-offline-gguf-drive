# Offline GGUF launcher for Windows x64. Run:  powershell -ExecutionPolicy Bypass -File launch.ps1 [-Code] [-Model name] [-Embed] [-Cpu] [-List] [-DryRun]
param([switch]$Code, [string]$Model = "", [switch]$Embed, [int]$Ctx = 0, [int]$Port = 8080, [switch]$Cpu, [switch]$List, [switch]$DryRun)
$ErrorActionPreference = "Stop"
$Drive = Split-Path -Parent $MyInvocation.MyCommand.Path
$GB = 1GB

$Ram = [int64](Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
$Vram = [int64]0; $Gpu = "none"
$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if (-not $smi -and (Test-Path "C:\Windows\System32\nvidia-smi.exe")) { $smi = "C:\Windows\System32\nvidia-smi.exe" }
if ($smi) {
  try { $v = (& $smi --query-gpu=memory.total --format=csv,noheader,nounits) | ForEach-Object { [int64]$_ } | Measure-Object -Sum
        if ($v.Sum -gt 0) { $Vram = $v.Sum * 1MB; $Gpu = "nvidia" } } catch {}
}
if ($Gpu -eq "none") {
  # AMD / other discrete GPUs (registry qwMemorySize is accurate above 4 GB)
  $keys = Get-ItemProperty "HKLM:\SYSTEM\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*" -ErrorAction SilentlyContinue
  foreach ($k in $keys) {
    $m = [int64]$k."HardwareInformation.qwMemorySize"
    if ($m -gt $Vram -and $k.DriverDesc -notmatch "Intel|Microsoft Basic") { $Vram = $m; $Gpu = $k.DriverDesc }
  }
}
$Rt = "windows-x64"
if (-not $Cpu -and $Vram -ge 2GB -and (Test-Path "$Drive\runtimes\windows-x64-vulkan") -and (Test-Path "$env:WINDIR\System32\vulkan-1.dll")) { $Rt = "windows-x64-vulkan" }
$RtDir = Join-Path $Drive "runtimes\$Rt"

$RamGB = [math]::Floor($Ram / $GB)
$Pct = if ($RamGB -le 8) { 60 } elseif ($RamGB -lt 24) { 70 } else { 75 }
$Budget = $Ram * $Pct / 100
$GpuBudget = if ($Cpu) { 0 } else { $Vram * 0.9 }
function Need($s) { return $s * 1.10 + $GB }

$Models = Get-ChildItem -Path (Join-Path $Drive "models") -Recurse -Filter *.gguf | Where-Object { $_.Name -notlike "._*" } | Sort-Object FullName
if ($List) {
  "Host: Windows x64 | RAM $RamGB GB | GPU $Gpu VRAM $([math]::Round($Vram/$GB,1)) GB | runtime $Rt"
  foreach ($m in $Models) { $fit = if ((Need $m.Length) -le $Budget -or (Need $m.Length) -le $GpuBudget) { "yes" } else { "no" }
    "  {0,-4} {1,6:N1} GB  {2}" -f $fit, ($m.Length/$GB), $m.FullName.Substring($Drive.Length+1) }
  exit 0
}
$Chosen = $null
if ($Model) {
  if (Test-Path $Model) { $Chosen = Get-Item $Model } else { $Chosen = $Models | Where-Object { $_.FullName -like "*$Model*" } | Select-Object -First 1 }
  if (-not $Chosen) { throw "No model matches '$Model'. Try -List." }
} elseif ($Embed) {
  $Chosen = $Models | Where-Object { $_.FullName -match "\\embeddings\\" } | Select-Object -First 1
} else {
  $chat = $Models | Where-Object { $_.FullName -notmatch "\\embeddings\\" }
  $fits = $chat | Where-Object { (Need $_.Length) -le $Budget -or (Need $_.Length) -le $GpuBudget }
  $pref = if ($Code) { $fits | Where-Object { $_.Name -match "coder" } } else { $fits | Where-Object { $_.Name -notmatch "coder" } }
  $Chosen = $pref | Sort-Object Length -Descending | Select-Object -First 1
  if (-not $Chosen) { $Chosen = $fits | Sort-Object Length -Descending | Select-Object -First 1 }
  if (-not $Chosen) { $Chosen = $chat | Sort-Object Length | Select-Object -First 1 }
}
if (-not $Chosen) { throw "No .gguf models found under $Drive\models" }
if ($Ctx -eq 0) { $Ctx = if ($RamGB -le 8) { 4096 } elseif ($RamGB -lt 24) { 8192 } else { 16384 } }

$SrvArgs = @("-m", $Chosen.FullName, "--host", "127.0.0.1", "--port", "$Port", "-c", "$Ctx", "--offline", "--jinja")
if ($Cpu) { $SrvArgs += @("-ngl", "0") }
if ($Embed) { $SrvArgs += "--embedding" }
$Bin = Join-Path $RtDir "llama-server.exe"
"Host:    Windows x64, RAM $RamGB GB, GPU: $Gpu ($([math]::Round($Vram/$GB,1)) GB VRAM)"
"Runtime: $Rt"
"Model:   $($Chosen.FullName.Substring($Drive.Length+1)) ($([math]::Round($Chosen.Length/1MB)) MB), ctx $Ctx"
"Open:    http://127.0.0.1:$Port"
if ($DryRun) { "DRY RUN: $Bin $($SrvArgs -join ' ')"; exit 0 }
& $Bin @SrvArgs
