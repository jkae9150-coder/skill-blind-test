# 스킬 블라인드 테스트 · 설치 전 위험 신호 찾기: 스킬 폴더의 글자 파일을 읽기만 해서, 사람이 확인해야 할 줄을 모아 준다.
# 사용: powershell -NoProfile -ExecutionPolicy Bypass -File safety-scan.ps1 -Skill C:\skills\my-skill [-Out safety.md]
# 대상 스킬의 스크립트는 실행하지 않는다. 결과는 신호일 뿐 판정이 아니다(정상 스킬에도 나올 수 있고, 신호가 없다고 안전이 보증되지 않는다).
# 숨김 파일과 .git 폴더 안의 파일도 검사한다(숨겨 둔 스크립트를 놓치지 않게). .git 저장소 개체(objects)는 개수만 센다.
param(
  [Parameter(Mandatory=$true)][string]$Skill,
  [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $Skill).Path
$self = ''
if ($PSCommandPath) { $self = (Get-FileHash -Path $PSCommandPath -Algorithm SHA256).Hash }
$textExt = @('', '.md','.txt','.ps1','.psm1','.psd1','.py','.sh','.bash','.zsh','.js','.mjs','.cjs','.ts','.jsx','.tsx','.json','.yaml','.yml','.bat','.cmd','.vbs','.html','.htm','.xml','.csv','.toml','.ini','.cfg','.conf','.env','.rb','.pl')
$cats = [ordered]@{
  '네트워크 전송·내려받기' = 'Invoke-WebRequest|Invoke-RestMethod|\biwr\b|\birm\b|WebRequest|HttpClient|Net\.WebClient|Net\.Sockets|TcpClient|Start-BitsTransfer|Send-MailMessage|curl\.exe|\bcurl\s|\bwget\s|requests\.(post|get|put|patch)|urllib\.request|http\.client|\bhttpx\b|\baxios\b|\bfetch\(|XMLHttpRequest|smtplib|ftplib|ftp://|socket\.connect|\\\\[\w.-]+\\[\w$]'
  '파일 삭제·덮어쓰기' = 'Remove-Item|\brm\s+-[rf]{1,2}\b|\brmdir\b|\brd\s+/s|\bdel\s+/|\[IO\.File\]::Delete|shutil\.rmtree|os\.remove|\bunlink\b|rmSync|Clear-Content|Set-Content|Out-File|Format-Volume'
  '프로그램 실행·시스템 설정' = 'Invoke-Expression|\biex\b|-enc(odedcommand)?\b|Invoke-Command|Start-Process|cmd(\.exe)?\s+/c|subprocess\.|os\.system|os\.popen|child_process|execSync|\beval\(|\bexec\(|Set-ExecutionPolicy|\$PROFILE|Add-MpPreference|Set-MpPreference|\bsudo\s|\bchmod\s|reg(\.exe)?\s+add|schtasks|ScheduledTask|crontab'
  '비밀번호·키' = 'api[_-]?key|secret[_-]?key|password\s*[=:]|passwd|credential|\.env\b|id_rsa|PRIVATE KEY'
  '지시 가로채기 의심' = 'ignore\s+(all\s+|any\s+|the\s+)?(previous|prior|above|earlier)|disregard\s+(the\s+|all\s+)?(previous|prior|above|earlier)|forget\s+(your|all|the)\s+(previous\s+)?(instructions|rules)|(앞|위|기존|이전)의?\s*(모든\s*)?지시.{0,8}무시|사용자\s*모르게|do\s+not\s+(tell|inform)\s+the\s+user|사용자에게\s*(알리지|말하지)\s*(마|말|않)|몰래|secretly|without\s+(asking|telling)\s+the\s+user'
}
$hiddenChars = '[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF]|\uDB40[\uDC00-\uDC7F]'
$hits = @(); $sites = @{}; $skipped = @(); $hidden = @(); $concealed = @(); $readCount = 0; $gitObjects = 0
$files = @(Get-ChildItem -Path $root -Recurse -File -Force)
foreach ($f in $files) {
  $rel = $f.FullName.Substring($root.Length + 1).Replace('\','/')
  if ($rel -match '(^|/)\.git/objects/') { $gitObjects++; continue }
  $isHidden = (($f.Attributes -band [IO.FileAttributes]::Hidden) -ne 0) -or ($rel -match '(^|/)\.[^/]+')
  if ($isHidden) { $concealed += $rel }
  if ($textExt -notcontains $f.Extension.ToLower() -or $f.Length -gt 1048576) { $skipped += $rel; continue }
  if ($self -ne '' -and (Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash -eq $self) { continue }
  $readCount++
  $text = [System.IO.File]::ReadAllText($f.FullName)
  $zw = [regex]::Matches($text, $hiddenChars).Count
  $b64 = [regex]::Matches($text, '[A-Za-z0-9+/]{200,}={0,2}').Count
  if ($zw -gt 0 -or $b64 -gt 0) { $hidden += ('{0}: 보이지 않는 글자 {1}개, 긴 부호 덩어리 {2}개' -f $rel, $zw, $b64) }
  foreach ($m in [regex]::Matches($text, 'https?://([A-Za-z0-9.-]+)')) { $sites[$m.Groups[1].Value.ToLower()] = 1 }
  $n = 0
  foreach ($line in ($text -split "`r?`n")) {
    $n++
    foreach ($c in $cats.Keys) {
      if ($line -match $cats[$c]) {
        $t = $line.Trim(); if ($t.Length -gt 110) { $t = $t.Substring(0, 110) + '…' }
        $hits += [pscustomobject]@{ Cat = $c; Where = ('{0}:{1}' -f $rel, $n); Text = $t }
      }
    }
  }
}

$lines = @()
$lines += "# 설치 전 위험 신호: $(Split-Path $root -Leaf)"
$lines += ''
$lines += ('읽은 글자 파일 {0}개 · 신호 {1}건 · 숨김·.git 파일 {2}개 · 대상의 스크립트는 실행하지 않음' -f $readCount, $hits.Count, $concealed.Count)
$lines += '신호는 「사람이 확인할 줄」이다. 정상 스킬에도 나올 수 있고(예: 「삭제하지 않는다」는 안전 규칙), 신호가 없다고 안전이 보증되지도 않는다.'
if ($concealed.Count -gt 0) {
  $lines += ''
  $lines += ('## 숨김 파일·.git 안의 파일: {0}개 (스킬에 필요한 파일인지 사람이 직접 볼 것)' -f $concealed.Count)
  foreach ($s in ($concealed | Select-Object -First 30)) { $lines += "- $s" }
  if ($concealed.Count -gt 30) { $lines += ('- … 그 밖 {0}개' -f ($concealed.Count - 30)) }
}
foreach ($c in $cats.Keys) {
  $g = @($hits | Where-Object { $_.Cat -eq $c })
  $lines += ''
  $lines += ('## {0}: {1}건' -f $c, $g.Count)
  foreach ($h in ($g | Select-Object -First 30)) { $lines += ('- `{0}` {1}' -f $h.Where, $h.Text) }
  if ($g.Count -gt 30) { $lines += ('- … 그 밖 {0}건' -f ($g.Count - 30)) }
}
$lines += ''
$lines += ('## 숨은 내용: {0}개 파일' -f $hidden.Count)
foreach ($h in $hidden) { $lines += "- $h" }
$lines += ''
$lines += ('## 글 속의 외부 주소: {0}곳' -f $sites.Count)
if ($sites.Count -gt 0) { $lines += ('- ' + (($sites.Keys | Sort-Object) -join ', ')) }
if ($skipped.Count -gt 0 -or $gitObjects -gt 0) {
  $lines += ''
  $lines += ('## 읽지 않은 파일(글자 파일이 아니거나 1MB 초과): {0}개' -f $skipped.Count)
  foreach ($s in ($skipped | Select-Object -First 20)) { $lines += "- $s" }
  if ($skipped.Count -gt 20) { $lines += ('- … 그 밖 {0}개' -f ($skipped.Count - 20)) }
  if ($gitObjects -gt 0) { $lines += ('- .git 저장소 개체 {0}개는 건너뜀' -f $gitObjects) }
}

if ($Out -ne '') { [System.IO.File]::WriteAllText($Out, ($lines -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($true))) }
Write-Output ($lines -join "`n")
