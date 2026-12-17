# 스킬 블라인드 테스트 · 무작위 배정: 업무마다 조건(none/skill 등)을 무작위로 X/Y(/Z)에 배정하고 배정표를 남긴다.
# 사용: powershell -ExecutionPolicy Bypass -File assign.ps1 -Tasks "문구 다듬기,운영 개선,엑셀 수식" -Out assignment.csv
#   토큰 다이어트 확인(3자 채점): -Conditions "none,skill,candidate"  → X/Y/Z 에 배정
# 업무 이름·조건은 쉼표 하나로 구분한 한 문자열로 준다(-File 실행에서는 배열이 한 덩어리로 넘어오기 때문).
# 배정표는 진행자만 본다. 채점자에게는 X/Y(/Z) 답만 보낸다.
param(
  [Parameter(Mandatory=$true)][string]$Tasks,
  [Parameter(Mandatory=$true)][string]$Out,
  [string]$Conditions = 'none,skill'
)
$ErrorActionPreference = 'Stop'
$names = @($Tasks -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
$conds = @($Conditions -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
if ($names.Count -eq 0) { throw '업무 이름이 없습니다.' }
if ($conds.Count -lt 2 -or $conds.Count -gt 4) { throw '조건은 2~4개여야 합니다.' }
$labels = @('X','Y','Z','W')[0..($conds.Count - 1)]
$lines = @('task,' + ($labels -join ','))
foreach ($t in $names) {
  $shuffled = @($conds | Sort-Object { Get-Random })
  $lines += ($t + ',' + ($shuffled -join ','))
}
$enc = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText($Out, ($lines -join "`r`n") + "`r`n", $enc)
Write-Output ($lines -join "`n")
