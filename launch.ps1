# Offline GGUF launcher for Windows x64. Run:  powershell -ExecutionPolicy Bypass -File launch.ps1 [-Code] [-Model name] [-Embed] [-Vision] [-VisionName name] [-Cpu] [-List] [-DryRun]
param([switch]$Code, [string]$Model = "", [switch]$Embed, [switch]$Vision, [string]$VisionName = "", [int]$Ctx = 0, [int]$Port = 8080, [switch]$Cpu, [switch]$List, [switch]$DryRun)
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
function IsMmproj($f) { return $f.Name -match "^mmproj" }
function IsLaterShard($f) { return ($f.Name -match "-(\d{5})-of-\d{5}\.gguf$") -and ($Matches[1] -ne "00001") }
function FirstShard($f) {
  if ($f.Name -match "-(\d{5})-of-(\d{5})\.gguf$") { $n = $f.Name -replace "-\d{5}-of-(\d{5})\.gguf$", '-00001-of-$1.gguf'; $p = Join-Path $f.DirectoryName $n; if (Test-Path $p) { return Get-Item $p } }
  return $f
}
function ModelSize($f) {
  if ($f.Name -match "-\d{5}-of-(\d{5})\.gguf$") {
    $tot = $f.DirectoryName; $pat = $f.Name -replace "-\d{5}-of-(\d{5})\.gguf$", '-?????-of-$1.gguf'
    return [int64](Get-ChildItem -Path $f.DirectoryName -Filter $pat | Where-Object { $_.Name -notlike "._*" } | Measure-Object Length -Sum).Sum
  }
  return [int64]$f.Length
}
function VisionPair($dir) {
  $g = Get-ChildItem -Path $dir -Filter *.gguf | Where-Object { $_.Name -notlike "._*" }
  $m = $g | Where-Object { -not (IsMmproj $_) } | Sort-Object Length -Descending | Select-Object -First 1
  $p = $g | Where-Object { IsMmproj $_ } | Select-Object -First 1
  return @($m, $p)
}
$Mmproj = $null
if ($List) {
  "Host: Windows x64 | RAM $RamGB GB | GPU $Gpu VRAM $([math]::Round($Vram/$GB,1)) GB | runtime $Rt"
  foreach ($m in $Models) { $fit = if ((Need (ModelSize $m)) -le $Budget -or (Need (ModelSize $m)) -le $GpuBudget) { "yes" } else { "no" }
    $kind = if (IsMmproj $m) { "mmproj" } elseif ($m.FullName -match "\\vision\\") { "vision" } elseif ($m.FullName -match "\\embeddings\\") { "embed" } elseif ($m.Name -match "coder") { "code" } else { "chat" }
    if ($kind -eq "mmproj") { $fit = "-" }
    if (IsLaterShard $m) { $kind = "shard"; $fit = "-" }
    "  {0,-4} {1,6:N1} GB  {2,-7} {3}" -f $fit, ((ModelSize $m)/$GB), $kind, $m.FullName.Substring($Drive.Length+1) }
  "  (vision + mmproj files are only used with -Vision; embeddings only with -Embed)"
  "  (split models: size = all shards combined; 'shard' = extra part loaded automatically with shard 00001)"
  exit 0
}
$Chosen = $null
if ($Model) {
  if (Test-Path $Model) { $Chosen = Get-Item $Model } else {
    $Chosen = $Models | Where-Object { -not (IsMmproj $_) -and -not (IsLaterShard $_) -and $_.FullName -like "*$Model*" } | Select-Object -First 1
    if (-not $Chosen) { $Chosen = $Models | Where-Object { -not (IsMmproj $_) -and $_.FullName -like "*$Model*" } | Select-Object -First 1 } }
  if ($Chosen -and (IsLaterShard $Chosen)) { $Chosen = FirstShard $Chosen }
  if (-not $Chosen) { throw "No model matches '$Model'. Try -List." }
  if (IsMmproj $Chosen) { throw "$($Chosen.Name) is a vision projector (mmproj). Use -Vision." }
  if ($Chosen.FullName -match "\\vision\\") { $Mmproj = (VisionPair $Chosen.DirectoryName)[1] }
} elseif ($Vision) {
  $pairs = @()
  $vroot = Join-Path $Drive "models\vision"
  if (Test-Path $vroot) {
    foreach ($d in Get-ChildItem -Path $vroot -Directory) {
      if ($VisionName -and $d.Name -notlike "*$VisionName*") { continue }
      $vp = VisionPair $d.FullName
      if ($vp[0] -and $vp[1]) { $pairs += ,@($vp[0], $vp[1], ($vp[0].Length + $vp[1].Length)) }
    }
  }
  if ($pairs.Count -eq 0) { throw "No vision model + mmproj pair found under models\vision\<name>\" }
  $fitp = $pairs | Where-Object { (Need $_[2]) -le $Budget -or (Need $_[2]) -le $GpuBudget } | Sort-Object { $_[2] } -Descending | Select-Object -First 1
  if (-not $fitp) { $fitp = $pairs | Sort-Object { $_[2] } | Select-Object -First 1; "Note: no vision model fits the memory budget comfortably; using the smallest one." }
  $Chosen = $fitp[0]; $Mmproj = $fitp[1]
} elseif ($Embed) {
  $Chosen = $Models | Where-Object { $_.FullName -match "\\embeddings\\" } | Select-Object -First 1
} else {
  $chat = $Models | Where-Object { $_.FullName -notmatch "\\embeddings\\" -and $_.FullName -notmatch "\\vision\\" -and -not (IsMmproj $_) -and -not (IsLaterShard $_) }
  $fits = $chat | Where-Object { (Need (ModelSize $_)) -le $Budget -or (Need (ModelSize $_)) -le $GpuBudget }
  $pref = if ($Code) { $fits | Where-Object { $_.Name -match "coder" } } else { $fits | Where-Object { $_.Name -notmatch "coder" } }
  $Chosen = $pref | Sort-Object { ModelSize $_ } -Descending | Select-Object -First 1
  if (-not $Chosen) { $Chosen = $fits | Sort-Object { ModelSize $_ } -Descending | Select-Object -First 1 }
  if (-not $Chosen) { $Chosen = $chat | Sort-Object { ModelSize $_ } | Select-Object -First 1 }
}
if (-not $Chosen) { throw "No .gguf models found under $Drive\models" }
if ($Ctx -eq 0) { $Ctx = if ($RamGB -le 8) { 4096 } elseif ($RamGB -lt 24) { 8192 } else { 16384 } }

$SrvArgs = @("-m", $Chosen.FullName, "--host", "127.0.0.1", "--port", "$Port", "-c", "$Ctx", "--offline", "--jinja")
if ($Cpu) { $SrvArgs += @("-ngl", "0") }
if ($Embed) { $SrvArgs += "--embedding" }
if ($Mmproj) { $SrvArgs += @("--mmproj", $Mmproj.FullName) }
$Bin = Join-Path $RtDir "llama-server.exe"
"Host:    Windows x64, RAM $RamGB GB, GPU: $Gpu ($([math]::Round($Vram/$GB,1)) GB VRAM)"
"Runtime: $Rt"
"Model:   $($Chosen.FullName.Substring($Drive.Length+1)) ($([math]::Round((ModelSize $Chosen)/1MB)) MB), ctx $Ctx"
if ($Mmproj) { "Vision:  $($Mmproj.FullName.Substring($Drive.Length+1))" }
"Open:    http://127.0.0.1:$Port"
if ($DryRun) { "DRY RUN: $Bin $($SrvArgs -join ' ')"; exit 0 }
& $Bin @SrvArgs
