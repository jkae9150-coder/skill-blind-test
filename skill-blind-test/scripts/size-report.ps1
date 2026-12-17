# 스킬 블라인드 테스트 · 크기·형식 보고: 스킬 폴더에서 토큰이 새는 곳(항상 읽히는 크기, 큰 파일, 중복 파일)과 형식 문제를 보여준다.
# 사용: powershell -NoProfile -ExecutionPolicy Bypass -File size-report.ps1 -Skill C:\skills\my-skill [-Out size.md]
# 읽기만 한다. 대상 스킬 파일의 내용은 실행하지 않는다.
param(
  [Parameter(Mandatory=$true)][string]$Skill,
  [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $Skill).Path
$main = Join-Path $root 'SKILL.md'
if (-not (Test-Path $main)) { throw "SKILL.md 가 없습니다: $root" }

# 숨김 파일도 센다(-Force). .git 저장소 개체(objects)는 크기 표에서 뺀다.
$files = @(Get-ChildItem -Path $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '\\\.git\\objects\\' })
$rows = foreach ($f in $files) {
  $rel = $f.FullName.Substring($root.Length + 1).Replace('\','/')
  $hash = (Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash
  $isHidden = (($f.Attributes -band [IO.FileAttributes]::Hidden) -ne 0) -or ($rel -match '(^|/)\.[^/]+')
  [pscustomobject]@{ Path = $rel; Bytes = $f.Length; Hash = $hash; Hidden = $isHidden }
}
$total = ($rows | Measure-Object -Property Bytes -Sum).Sum
$mainBytes = (Get-Item $main).Length
$text = [System.IO.File]::ReadAllText($main)
# 상대 링크 뽑기: #앵커는 떼고, %20 같은 글자는 풀고, http(s)·mailto 와 앵커만 있는 링크는 뺀다
function Get-RelLinks($content) {
  $out = @()
  foreach ($m in [regex]::Matches($content, '\]\(\s*<?([^)\s>]+?)>?(?:#[^)\s]*)?(?:\s+"[^"]*")?\s*\)')) {
    $t = $m.Groups[1].Value
    if ($t -match '^(https?|mailto|ftp):' -or $t -eq '') { continue }
    try { $t = [uri]::UnescapeDataString($t) } catch { }
    $out += $t
  }
  return ,@($out | Select-Object -Unique)
}
$links = Get-RelLinks $text

# 형식 점검: 머리말(name·description), 깨진 링크, 안쪽 SKILL.md
$fmt = @()
$fm = [regex]::Match($text, '(?s)^﻿?---\r?\n(.*?)\r?\n---')
if (-not $fm.Success) { $fmt += '머리말(--- name / description ---)이 없음' }
else {
  $nm = [regex]::Match($fm.Groups[1].Value, '(?m)^name:\s*(.+?)\s*$')
  $ds = [regex]::Match($fm.Groups[1].Value, '(?m)^description:\s*(.+?)\s*$')
  if (-not $nm.Success) { $fmt += 'name 이 없음' }
  elseif ($nm.Groups[1].Value -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$' -or $nm.Groups[1].Value.Length -gt 64) { $fmt += ('name 형식 오류(영문 소문자·숫자·하이픈, 64자 이하): ' + $nm.Groups[1].Value) }
  if (-not $ds.Success) { $fmt += 'description 이 없음' }
  elseif ($ds.Groups[1].Value.Length -gt 1024) { $fmt += ('description 이 1024자를 넘음: ' + $ds.Groups[1].Value.Length + '자') }
}
# 모든 .md 파일의 상대 링크를 그 파일이 있는 폴더 기준으로 확인한다
$broken = @()
foreach ($md in @($files | Where-Object { $_.Extension -eq '.md' })) {
  $relMd = $md.FullName.Substring($root.Length + 1).Replace('\','/')
  foreach ($t in (Get-RelLinks ([System.IO.File]::ReadAllText($md.FullName)))) {
    if (-not (Test-Path -LiteralPath (Join-Path $md.DirectoryName $t))) { $broken += ($relMd + ' → ' + $t) }
  }
}
if ($broken.Count -gt 0) { $fmt += ('깨진 링크 ' + $broken.Count + '개: ' + ($broken -join ', ')) }
$hiddenRows = @($rows | Where-Object { $_.Hidden })
if ($hiddenRows.Count -gt 0) { $fmt += ('숨김 파일·점(.)으로 시작하는 파일 ' + $hiddenRows.Count + '개: ' + (($hiddenRows | Select-Object -First 10 | ForEach-Object { $_.Path }) -join ', ') + ' (필요한 파일인지 확인)') }
$nested = @($rows | Where-Object { $_.Path -ne 'SKILL.md' -and $_.Path -match '(^|/)SKILL\.md$' })
if ($nested.Count -gt 0) { $fmt += ('안쪽에 SKILL.md 가 더 있음(' + $nested.Count + '개): 앱에 올릴 때 따로 스킬로 잡히는지 확인 필요') }

$lines = @()
$lines += "# 크기·형식 보고: $(Split-Path $root -Leaf)"
$lines += ''
if ($fmt.Count -eq 0) { $lines += '- 형식 점검: 이상 없음(name·description·링크)' } else { foreach ($x in $fmt) { $lines += ('- **형식 점검:** ' + $x) } }
$lines += ('- 항상 읽히는 SKILL.md: **{0:N0} B**' -f $mainBytes) + $(if ($mainBytes -gt 6500) { ' → 6KB 안팎으로 줄일 여지 있음(상황별 절차는 references/로)' } else { ' (적정)' })
$lines += ('- 폴더 전체: {0:N0} B, 파일 {1}개, SKILL.md가 가리키는 파일 {2}개' -f $total, $rows.Count, $links.Count)
$dups = $rows | Where-Object { $_.Bytes -gt 0 } | Group-Object Hash | Where-Object { $_.Count -gt 1 }
if ($dups) {
  $lines += '- **같은 내용 파일(중복):**'
  foreach ($g in $dups) { $lines += ('  - ' + (($g.Group | ForEach-Object { $_.Path }) -join ' = ') + (' ({0:N0} B씩)' -f $g.Group[0].Bytes)) }
} else { $lines += '- 같은 내용 파일(중복): 없음' }
$lines += ''
$lines += '| 파일 | 크기(B) | 표시 |'
$lines += '|---|---|---|'
foreach ($r in ($rows | Sort-Object Bytes -Descending)) {
  $mark = @()
  if ($r.Path -eq 'SKILL.md') { $mark += '항상 읽힘' }
  elseif ($links -contains $r.Path) { $mark += 'SKILL.md에서 링크' }
  if ($r.Bytes -gt 8192) { $mark += '큼(8KB 초과)' }
  $lines += ('| {0} | {1:N0} | {2} |' -f $r.Path, $r.Bytes, ($mark -join ', '))
}
$lines += ''
$lines += '참고: 바이트는 토큰이 아니다. 실제 토큰은 블라인드 테스트(B - A)로 잰다.'

if ($Out -ne '') { [System.IO.File]::WriteAllText($Out, ($lines -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($true))) }
Write-Output ($lines -join "`n")
