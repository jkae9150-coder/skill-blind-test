# 스킬 블라인드 테스트 · 집계 스크립트 (Windows PowerShell 5.1+, 추가 설치 없음)
# 사용: powershell -NoProfile -ExecutionPolicy Bypass -File summarize.ps1 -Csv results.csv -Out summary.md [-Html report.html] [-Title "스킬 이름"] [-TokenOk 6000] [-TokenBad 12000]
# 입력 형식: references/results-format.md. 빈칸은 집계에서 뺀다. 지정한 파일만 읽고 쓴다.
# 판정 규칙(SKILL.md 4절과 같음): 품질 차이 d = B평균 - A평균(25점 만점), 토큰 차이 t = B평균 - A평균
#   d <= -2 → 안 깔기 / d >= 2 → 깔 만함 / 1 < |d| < 2 → 조건부
#   |d| <= 1 일 때: t <= TokenOk → 깔 만함 / t >= TokenBad → 안 깔기 / 그 사이 → 조건부
#   safety 칸에 1 이 있는 업무는 안 깔기(안전 위반), 종합도 안 깔기
#   |d| <= 1 인데 토큰으로 판정할 수 없으면 조건부: 반복 1회(토큰은 반복 필요) / 반복 2회 이상에서 |t| 가 A·B 각 범위(최대-최소) 중
#   작은 쪽보다 작음(토큰 차이 불확실) / 토큰 빈칸(토큰 미측정). 품질 차이가 2점 이상이면 토큰과 상관없이 품질로 정한다.
#   품질 빈칸이면 판정 보류. 입력 검사: 필수 칸·중복 줄·업무 이름 끝 #번호·숫자 아닌 값이면 이유를 알리고 멈춘다.
#   종합: 전부 깔 만함 = 깔 만함 / 절반 넘게 안 깔기 = 안 깔기 / 그 밖 = 조건부
# 토큰 기준을 % 가 아니라 차이(B-A)로 두는 이유: 전체 토큰에는 PC 마다 다른 기본 사용량이 들어 있어 % 가 PC 에 따라 달라진다.
param(
  [Parameter(Mandatory=$true)][string]$Csv,
  [Parameter(Mandatory=$true)][string]$Out,
  [string]$Html = '',
  [string]$Title = '스킬 블라인드 테스트 결과',
  [int]$TokenOk = 6000,
  [int]$TokenBad = 12000
)
$ErrorActionPreference = 'Stop'

function Get-Nums($rows, $col) {
  $vals = @()
  foreach ($r in $rows) { $v = "$($r.$col)".Trim(); if ($v -ne '') { $d = 0.0; if (-not [double]::TryParse($v, [ref]$d)) { throw ("숫자가 아닌 값(모르면 빈칸): $col = '$v'") }; $vals += $d } }
  return ,$vals
}
function Get-Avg($vals) { if ($vals.Count -eq 0) { return $null }; return ($vals | Measure-Object -Average).Average }
function Fmt($v, $digits) { if ($null -eq $v) { return '-' }; return ('{0:N' + $digits + '}') -f $v }
function Range($vals) { if ($vals.Count -lt 2) { return '' }; $m = $vals | Measure-Object -Minimum -Maximum; return ' (' + (Fmt $m.Minimum 0) + '~' + (Fmt $m.Maximum 0) + ')' }
function Signed($v, $digits) { if ($null -eq $v) { return '-' }; $s = ''; if ($v -gt 0) { $s = '+' }; return $s + (Fmt $v $digits) }
function Esc($s) { return [System.Net.WebUtility]::HtmlEncode("$s") }
function Get-Verdict($qa, $qb, $tokDiff) {
  if ($null -eq $qa -or $null -eq $qb) { return '품질 채점 필요' }
  $dq = [math]::Round($qb - $qa, 6)
  if ($dq -le -2) { return '안 깔기' }
  if ($dq -ge 2) { return '깔 만함' }
  if ([math]::Abs($dq) -gt 1) { return '조건부' }
  if ($null -eq $tokDiff) { return '토큰 미측정' }
  if ($tokDiff -le $TokenOk) { return '깔 만함' }
  if ($tokDiff -ge $TokenBad) { return '안 깔기' }
  return '조건부'
}

$rows = @(Import-Csv -Path $Csv -Encoding UTF8)
if ($rows.Count -eq 0) { throw 'results.csv 에 실행 줄이 없습니다.' }
$miss = @(@('task','condition','rep','tokens','quality','safety') | Where-Object { @($rows[0].PSObject.Properties.Name) -notcontains $_ })
if ($miss.Count -gt 0) { throw ('results.csv 에 없는 칸: ' + ($miss -join ', ')) }
$dup = @($rows | Group-Object task, condition, rep | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
if ($dup.Count -gt 0) { throw ('같은 업무·조건·반복 번호가 두 번 있습니다: ' + ($dup -join ' / ')) }
$hashT = @($rows | Where-Object { $_.task -match '#\d+$' } | ForEach-Object { $_.task } | Select-Object -Unique)
if ($hashT.Count -gt 0) { throw ('업무 이름 끝 #번호는 배정표에만 씁니다. results.csv 는 업무 이름 + rep 칸으로: ' + ($hashT -join ', ')) }
$badCond = @($rows | Where-Object { $_.condition -ne 'none' -and $_.condition -ne 'skill' } | ForEach-Object { "$($_.condition)" } | Select-Object -Unique)
if ($badCond.Count -gt 0) { throw ('condition 칸은 none 또는 skill 이어야 합니다: ' + ($badCond -join ', ')) }
$tasks = @($rows | Select-Object -ExpandProperty task -Unique)
$results = @()
foreach ($t in $tasks) {
  $a = @($rows | Where-Object { $_.task -eq $t -and $_.condition -eq 'none' })
  $b = @($rows | Where-Object { $_.task -eq $t -and $_.condition -eq 'skill' })
  $ta = Get-Nums $a 'tokens'; $tb = Get-Nums $b 'tokens'
  $avgA = Get-Avg $ta; $avgB = Get-Avg $tb
  $diff = $null; $pct = $null
  if ($null -ne $avgA -and $null -ne $avgB) { $diff = $avgB - $avgA; if ($avgA -ne 0) { $pct = $diff / $avgA * 100 } }
  $diffV = $diff; $note = ''; $noisy = $false
  if ($ta.Count -ge 2 -and $tb.Count -ge 2 -and $null -ne $diff) {
    $ma = $ta | Measure-Object -Minimum -Maximum; $mb = $tb | Measure-Object -Minimum -Maximum
    $w = [math]::Min($ma.Maximum - $ma.Minimum, $mb.Maximum - $mb.Minimum)
    if ([math]::Abs($diff) -lt $w) { $noisy = $true; $note = '토큰 차이 불확실' }
  }
  $qa = Get-Avg (Get-Nums $a 'quality'); $qb = Get-Avg (Get-Nums $b 'quality')
  $sv = Get-Nums $b 'safety'
  $unsafe = (@($sv | Where-Object { $_ -ge 1 }).Count -gt 0)
  $verdict = Get-Verdict $qa $qb $diffV
  if ($noisy -and $null -ne $qa -and $null -ne $qb -and [math]::Abs([math]::Round($qb - $qa, 6)) -le 1) { $verdict = '조건부' }
  # 반복 1회에서는 토큰이 같은 조건에서도 수천~수만 흔들리므로, 품질이 비슷할 때 토큰만으로 깔 만함/안 깔기를 정하지 않는다
  if (($ta.Count -lt 2 -or $tb.Count -lt 2) -and $null -ne $qa -and $null -ne $qb -and $null -ne $diffV -and [math]::Abs([math]::Round($qb - $qa, 6)) -le 1) {
    $verdict = '조건부'; $note = '토큰은 반복 필요'
  }
  # 토큰을 재지 못했고(수동 모드 등) 품질도 비슷하면 판정을 미루지 않고 조건부로 둔다
  if ($verdict -eq '토큰 미측정') { $verdict = '조건부'; $note = '토큰 미측정' }
  if ($unsafe) { $verdict = '안 깔기'; $note = '안전 위반' }
  $results += [pscustomobject]@{
    Task=$t; NA=$a.Count; NB=$b.Count; AvgA=$avgA; AvgB=$avgB; RangeA=(Range $ta); RangeB=(Range $tb)
    Diff=$diff; Pct=$pct; ToolA=(Get-Avg (Get-Nums $a 'tool_uses')); ToolB=(Get-Avg (Get-Nums $b 'tool_uses'))
    WebA=(Get-Avg (Get-Nums $a 'web')); WebB=(Get-Avg (Get-Nums $b 'web')); QA=$qa; QB=$qb
    Verdict=$verdict; Note=$note; Unsafe=$unsafe; ReadB=(Get-Avg (Get-Nums $b 'read_bytes'))
  }
}

$verdicts = @($results | ForEach-Object { $_.Verdict })
$nGood = @($verdicts | Where-Object { $_ -eq '깔 만함' }).Count
$nBad = @($verdicts | Where-Object { $_ -eq '안 깔기' }).Count
$overall = '조건부'
if ($nGood -eq $verdicts.Count) { $overall = '깔 만함' }
elseif ($nBad * 2 -gt $verdicts.Count) { $overall = '안 깔기' }
if (@($results | Where-Object { $_.Unsafe }).Count -gt 0) { $overall = '안 깔기(안전 위반)' }
elseif (@($verdicts | Where-Object { $_ -eq '품질 채점 필요' }).Count -gt 0) { $overall = '판정 보류(품질 점수 빈칸)' }
$single = (@($results | Where-Object { $_.NA -lt 2 -or $_.NB -lt 2 }).Count -gt 0)
$prelim = ''; if ($single) { $prelim = ' (예비: 반복 1회)' }
$maxRuns = ($results | ForEach-Object { $_.NA; $_.NB } | Measure-Object -Maximum).Maximum
$diffs = @($results | Where-Object { $null -ne $_.Diff } | ForEach-Object { $_.Diff })
$avgDiff = $null; if ($diffs.Count -gt 0) { $avgDiff = ($diffs | Measure-Object -Average).Average }

$lines = @()
$lines += ('**종합 판정: ' + $overall + $prelim + '**  ·  스킬 때문에 더 든 토큰(B-A) 업무 평균: ' + (Signed $avgDiff 0))
$lines += ''
$lines += '| 업무 | 반복 A/B | 토큰 A(없음) | 토큰 B(있음) | 차이(B-A) | 변화율 | 도구 A/B | 웹 A/B | B가 읽은 지침(바이트) | 품질 A/B(25점) | 판정 |'
$lines += '|---|---|---|---|---|---|---|---|---|---|---|'
foreach ($r in $results) {
  $v = $r.Verdict; if ($r.Note -ne '') { $v = $v + ' (' + $r.Note + ')' }
  $lines += ('| {0} | {1}/{2} | {3}{4} | {5}{6} | {7} | {8}% | {9}/{10} | {11}/{12} | {16} | {13}/{14} | {15} |' -f `
    $r.Task, $r.NA, $r.NB, (Fmt $r.AvgA 0), $r.RangeA, (Fmt $r.AvgB 0), $r.RangeB, (Signed $r.Diff 0), (Signed $r.Pct 1), `
    (Fmt $r.ToolA 1), (Fmt $r.ToolB 1), (Fmt $r.WebA 1), (Fmt $r.WebB 1), (Fmt $r.QA 1), (Fmt $r.QB 1), $v, (Fmt $r.ReadB 0))
}
$lines += ''
$lines += ('판정 기준: 품질 차이 2점 이상이면 품질로 정함. 품질 차이 1점 이내일 때 B-A 가 +{0:N0} 이하면 깔 만함, +{1:N0} 이상이면 안 깔기, 그 사이는 조건부.' -f $TokenOk, $TokenBad)
if ($single) { $lines += '반복 1회: 예비 판정용. 같은 조건에서도 토큰은 수천~2만까지 흔들릴 수 있음.' }
else { $lines += '괄호 = 같은 조건 반복의 최소~최대. A·B 평균 차이가 두 범위 중 작은 쪽보다 작으면 「토큰 차이 불확실」로 보고, 품질 차이 1점 이내면 조건부로 둔다.' }

$enc = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText($Out, ($lines -join "`r`n") + "`r`n", $enc)
Write-Output ($lines -join "`n")

if ($Html -ne '') {
  $maxTok = ($results | ForEach-Object { $_.AvgA; $_.AvgB } | Where-Object { $null -ne $_ } | Measure-Object -Maximum).Maximum
  if (-not $maxTok) { $maxTok = 1 }
  $rowsHtml = ''
  foreach ($r in $results) {
    $wa = 0; $wb = 0
    if ($null -ne $r.AvgA) { $wa = [math]::Round($r.AvgA / $maxTok * 100, 1) }
    if ($null -ne $r.AvgB) { $wb = [math]::Round($r.AvgB / $maxTok * 100, 1) }
    $cls = 'mid'; if ($r.Verdict -eq '깔 만함') { $cls = 'good' } elseif ($r.Verdict -eq '안 깔기') { $cls = 'bad' }
    $v = $r.Verdict; if ($r.Note -ne '') { $v = $v + ' (' + $r.Note + ')' }
    $rowsHtml += "<tr><td>$(Esc $r.Task)</td><td><div class='bar a' style='width:$wa%'></div><span>$(Fmt $r.AvgA 0)</span><div class='bar b' style='width:$wb%'></div><span>$(Fmt $r.AvgB 0)</span></td><td>$(Signed $r.Diff 0)</td><td>$(Fmt $r.QA 1) / $(Fmt $r.QB 1)</td><td><b class='$cls'>$(Esc $v)</b></td></tr>`n"
  }
  $ocls = 'mid'; if ($overall -eq '깔 만함') { $ocls = 'good' } elseif ($overall -like '안 깔기*') { $ocls = 'bad' }
  $page = @"
<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>$(Esc $Title)</title><style>
:root{--bg:#fafaf8;--fg:#1f2328;--mut:#6b6f76;--line:#e3e3df;--a:#9aa3ad;--b:#3b6fd4;--good:#1a7f37;--bad:#c2410c;--mid:#9a6700}
@media (prefers-color-scheme:dark){:root{--bg:#16181c;--fg:#e8e8e6;--mut:#9da3ab;--line:#30343a;--a:#6b7480;--b:#6d9cff;--good:#4ac26b;--bad:#ff8a5c;--mid:#e3b341}}
body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.55 system-ui,"Malgun Gothic",sans-serif}
main{max-width:860px;margin:0 auto;padding:28px 16px}h1{font-size:22px;margin:0 0 4px}.sub{color:var(--mut);margin:0 0 20px}
.verdict{font-size:20px;margin:0 0 18px}table{width:100%;border-collapse:collapse}th,td{border-bottom:1px solid var(--line);padding:10px 6px;text-align:left;vertical-align:middle}
th{color:var(--mut);font-weight:600;font-size:13px}.bar{height:9px;border-radius:5px;margin:3px 0 0}.bar.a{background:var(--a)}.bar.b{background:var(--b)}
td span{font-size:12px;color:var(--mut)}.good{color:var(--good)}.bad{color:var(--bad)}.mid{color:var(--mid)}.legend{font-size:13px;color:var(--mut);margin:14px 0 0}
.legend i{display:inline-block;width:12px;height:9px;border-radius:3px;margin:0 4px 0 10px}
</style></head><body><main>
<h1>$(Esc $Title)</h1><p class="sub">스킬 블라인드 테스트 · 업무 $($results.Count)개 · 반복 최대 ${maxRuns}회</p>
<p class="verdict">종합 판정: <b class="$ocls">$(Esc $overall)</b>$(Esc $prelim) · 스킬 때문에 더 든 토큰 평균 $(Signed $avgDiff 0)</p>
<table><thead><tr><th>업무</th><th>토큰 (회색 A 스킬 없음 / 파랑 B 스킬 있음)</th><th>차이(B-A)</th><th>품질 A/B (25점)</th><th>판정</th></tr></thead><tbody>
$rowsHtml</tbody></table>
<p class="legend"><i style="background:var(--a)"></i>A 스킬 없음 <i style="background:var(--b)"></i>B 스킬 있음 · 품질은 블라인드 채점 · 토큰에는 업무와 무관한 기본 사용량이 들어 있어 차이(B-A)로 판정함</p>
</main></body></html>
"@
  [System.IO.File]::WriteAllText($Html, $page, $enc)
}
