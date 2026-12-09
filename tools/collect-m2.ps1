param(
  [int]$MaxCount = 3,
  [string]$OutFile = 'D:\DeepSeek\caucm2\questions.jsonl',
  [int]$Total = 5793,
  [int]$StartFrom = 0,
  [int]$StepDelayMs = 800,
  [switch]$SkipExisting
)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$ErrorActionPreference = 'Continue'
$AE = [System.Windows.Automation.AutomationElement]
$root = $AE::RootElement
$prevLabel  = ([string][char]0x4E0A) + ([char]0x4E00) + ([char]0x9898)
$nextLabel  = ([string][char]0x4E0B) + ([char]0x4E00) + ([char]0x9898)
$ansLabel   = ([string][char]0x6B63) + ([char]0x786E) + ([char]0x7B54) + ([char]0x6848)
$anaLabel   = ([string][char]0x539F) + ([char]0x89E3) + ([char]0x6790)
$cardLabel  = ([string][char]0x7B54) + ([char]0x9898) + ([char]0x5361)
$deepLabel  = ([string][char]0x4F7F) + ([char]0x7528) + ([char]0x6DF1) + ([char]0x5EA6)
$nanLabel   = [string][char]0x96BE
$duLabel    = [string][char]0x5EA6
$laiLabel   = [string][char]0x6765
$yuanLabel  = [string][char]0x6E90
$utf8 = New-Object System.Text.UTF8Encoding($false)
$have = @{}
if ($SkipExisting -and (Test-Path $OutFile)) { foreach ($ln in [System.IO.File]::ReadAllLines($OutFile)) { if ($ln.Trim().Length -gt 0) { try { $j = $ln | ConvertFrom-Json; $have[[int]$j.n] = 1 } catch {} } } }

function Get-EdgeWindow {
  $classCond = New-Object System.Windows.Automation.PropertyCondition($AE::ClassNameProperty, 'Chrome_WidgetWin_1')
  $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $classCond)
  $best = $null
  foreach ($w in $wins) {
    $p = Get-Process -Id $w.Current.ProcessId -ErrorAction SilentlyContinue
    $r = $w.Current.BoundingRectangle
    if ($p -and $p.ProcessName -eq 'msedge' -and $r.Width -gt 1000) { $best = $w }
  }
  return $best
}
function Get-Doc($win) {
  $c = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Document)
  $docs = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $c)
  if ($docs.Count -gt 0) { return $docs[0] }
  return $null
}
function Get-PageText($doc) {
  try {
    $tp = $doc.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern)
    return $tp.DocumentRange.GetText(300000)
  } catch { return '' }
}
function Test-VerifyPage($text) {
  if ($text -match '(?:\u5B8C\u6210\u9A8C\u8BC1|\u62D6\u52A8|\u6ED1\u5757|\u5B89\u5168\u9A8C\u8BC1|\u9A8C\u8BC1\u7801|\u64CD\u4F5C\u8FC7\u4E8E\u9891\u7E41|\u8BF7\u7A0D\u540E\u518D\u8BD5)') { return $true }
  return $false
}
function Get-QuestionNumber($text) {
  $m = [regex]::Match($text, '(\d+)/' + $Total + '\u3001')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  return -1
}
function Get-BodySig($text) {
  $m = [regex]::Match($text, '(\d+)/' + $Total + '\u3001')
  if (-not $m.Success) { return '' }
  $tail = $text.Substring($m.Index + $m.Length)
  $lines = $tail -split "`n" | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -First 26
  $s = ($lines -join ' ') -replace '\s+', ''
  if ($s.Length -gt 180) { $s = $s.Substring(0, 180) }
  return $s
}
function Parse-Question($text) {
  $m = [regex]::Match($text, '(\d+)/' + $Total + '\u3001')
  if (-not $m.Success) { return $null }
  $n = [int]$m.Groups[1].Value
  $tail = $text.Substring($m.Index + $m.Length)
  $lines = $tail -split "`n"
  $clean = @()
  foreach ($l in $lines) {
    $v = $l.Trim()
    if ($v.Length -eq 0) { continue }
    $clean += $v
    if ($clean.Count -ge 120) { break }
  }
  $end = -1
  for ($i=0; $i -lt $clean.Count; $i++) {
    if ($clean[$i] -eq $prevLabel -or $clean[$i] -eq $cardLabel) { $end = $i; break }
  }
  if ($end -lt 0) { $end = [Math]::Min($clean.Count, 60) }
  $block = @()
  for ($i=0; $i -lt $end; $i++) { $block += $clean[$i] }
  if ($block.Count -eq 0) { return $null }

  $head = $text.Substring(0, $m.Index)
  $hl = $head -split "`n"
  $qtype = ''
  for ($j = $hl.Count - 1; $j -ge 0; $j--) { $v = $hl[$j].Trim(); if ($v.Length -gt 0) { $qtype = $v; break } }

  $qtext = ''
  $startIdx = 0
  if ($block[0] -match '^[A-H]$') {
    $startIdx = 0
  } else {
    $qtext = $block[0]
    $startIdx = 1
  }
  $opts = @()
  $i = $startIdx
  while ($i -lt $block.Count) {
    $cur = $block[$i]
    if ($cur -match '^[A-H]$') {
      $cparts = @()
      $j = $i + 1
      while ($j -lt $block.Count -and $block[$j] -notmatch '^[A-H]$') {
        $cparts += $block[$j]
        $j++
      }
      $opts += @($cur, ($cparts -join ' '))
      $i = $j
    } else {
      if ($qtext.Length -eq 0) { $qtext = $cur } else { $qtext = $qtext + ' ' + $cur }
      $i++
    }
  }

  $answer = ''
  $analysis = ''
  $ai = -1
  for ($i=0; $i -lt $clean.Count; $i++) {
    if ($clean[$i].StartsWith($ansLabel)) { $ai = $i; break }
  }
  if ($ai -ge 0) {
    $rest = $clean[$ai].Substring($ansLabel.Length)
    $letters = ''
    foreach ($ch in $rest.ToCharArray()) { $s = [string]$ch; if ($s -match '^[A-H]$') { $letters += $s } }
    $answer = $letters
    for ($i=$ai+1; $i -lt $clean.Count; $i++) {
      if ($clean[$i] -eq $anaLabel) {
        $parts = @()
        for ($j=$i+1; $j -lt $clean.Count; $j++) {
          $v = $clean[$j]
          if ($v.StartsWith($deepLabel) -or $v -eq $cardLabel -or $v -eq $prevLabel) { break }
          if ($v -eq $nanLabel -or $v -eq $duLabel -or $v -eq $laiLabel -or $v -eq $yuanLabel) { break }
          $parts += $v
          if ($parts.Count -ge 40) { break }
        }
        $analysis = ($parts -join "`n")
        break
      }
    }
  }

  return [pscustomobject]@{ N=$n; QType=$qtype; Q=$qtext; Options=$opts; Answer=$answer; Analysis=$analysis }
}

$edge = Get-EdgeWindow
if (-not $edge) { Write-Output "NO_EDGE"; exit 1 }
$doc = Get-Doc $edge
if (-not $doc) { Write-Output "NO_DOC"; exit 1 }

$count = 0
$lastN = -1
$lastSig = ''
$stall = 0
$retry = 0
$started = Get-Date
while ($count -lt $MaxCount) {
  $text = Get-PageText $doc
  if ($text.Length -lt 100) { Start-Sleep -Milliseconds 500; $stall++; if ($stall -gt 10) { break }; continue }
  $q = Parse-Question $text
  if ($q -eq $null) {
    if (Test-VerifyPage $text) { Write-Output 'ALERT_VERIFY_PAGE'; break }
    Start-Sleep -Milliseconds 500; $stall++; if ($stall -gt 5) { break }; continue
  }
  $sig = Get-BodySig $text

  # a question only counts once the body text really changed (SPA renders async)
  if ($q.N -eq $lastN -or $sig -eq $lastSig) {
    $confirmed = $false
    for ($w=0; $w -lt 40; $w++) {
      Start-Sleep -Milliseconds 200
      $t2 = Get-PageText $doc
      $q2 = Parse-Question $t2
      if ($q2 -eq $null) { continue }
      $sig2 = Get-BodySig $t2
      if ($q2.N -ne $lastN -and $sig2 -ne $lastSig -and $sig2.Length -ge 8) {
        # read again to confirm it is stable
        Start-Sleep -Milliseconds 300
        $t3 = Get-PageText $doc
        $q3 = Parse-Question $t3
        $sig3 = Get-BodySig $t3
        if ($q3 -ne $null -and $q3.N -eq $q2.N -and $sig3 -eq $sig2) {
          $q = $q3
          $sig = $sig3
          $confirmed = $true
        }
        break
      }
    }
    if (-not $confirmed) {
      $retry++
      Write-Output ("RETRY_RENDER lastN=" + $lastN + " curN=" + $q.N + " attempt=" + $retry)
      if ($retry -gt 4) {
        Write-Output ("ALERT_NO_RENDER lastN=" + $lastN + " curN=" + $q.N + " siglen=" + $sig.Length)
        break
      }
      $nc2 = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $nextLabel)
      $ncPrev = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $prevLabel)
      $btn2 = $edge.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $nc2)
      $btnP = $edge.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $ncPrev)
      if ($btnP) { try { $btnP.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
      Start-Sleep -Milliseconds 700
      if ($btn2) { try { $btn2.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
      Start-Sleep -Milliseconds 1200
      continue
    }
    $retry = 0
  }

  if ($q.Q.Length -lt 6 -or $q.Options.Count -lt 6 -or $q.Answer.Length -lt 1 -or $sig.Length -lt 8) {
    Write-Output ("ALERT_BAD_RECORD n=" + $q.N + " qlen=" + $q.Q.Length + " opts=" + $q.Options.Count + " ans=" + $q.Answer)
    break
  }

  if ($q.N -ne $lastN) {
    if ($lastN -gt 0 -and $q.N -ne ($lastN + 1)) { Write-Output ("GAP " + $lastN + "->" + $q.N) }
    if ($q.N -ge $StartFrom) {
      if (-not $have.ContainsKey($q.N)) {
        $line = '{"n":' + $q.N + ',"qtype":' + (ConvertTo-Json $q.QType -Compress) + ',"q":' + (ConvertTo-Json $q.Q -Compress) + ',"options":' + (ConvertTo-Json $q.Options -Compress) + ',"answer":' + (ConvertTo-Json $q.Answer -Compress) + ',"analysis":' + (ConvertTo-Json $q.Analysis -Compress) + '}'
        [System.IO.File]::AppendAllText($OutFile, $line + "`n", $utf8)
        $count++
        $el = [int]((Get-Date) - $started).TotalSeconds
        Write-Output ("SAVED n=" + $q.N + " ans=" + $q.Answer + " opts=" + ($q.Options.Count/2) + " ana=" + $q.Analysis.Length + " t=" + $el)
      }
    }
    $lastN = $q.N
    $lastSig = $sig
    $stall = 0
  }
  if ($q.N -ge $Total) { Write-Output "REACHED_END"; break }
  $nc = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $nextLabel)
  $btn = $edge.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $nc)
  if (-not $btn) { Write-Output "NO_NEXT_BTN"; break }
  try { $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { Write-Output ("INVOKE_ERR " + $_.Exception.Message); break }
  $changed = $false
  for ($k=0; $k -lt 60; $k++) {
    Start-Sleep -Milliseconds 150
    $t3 = Get-PageText $doc
    $n3 = Get-QuestionNumber $t3
    if ($n3 -gt 0 -and $n3 -ne $lastN) { $changed = $true; break }
  }
  if (-not $changed) { Write-Output ("STALL_AT n=" + $lastN); $stall++; if ($stall -ge 2) { break } }
  if ($changed) { Start-Sleep -Milliseconds $StepDelayMs }
}
Write-Output ("DONE count=" + $count + " lastN=" + $lastN)
