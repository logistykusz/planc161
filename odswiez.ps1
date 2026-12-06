# Pobiera plan zajęć (Logistyka inż., 1 rok, C161) i ogłoszenia DOS Cukrowa, zapisuje data.json obok skryptu.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$grupa = 'C161'
$planUrl = 'https://planyzajec-efz.usz.edu.pl/planKierunek?Kieruek=Logistyka+in%C5%BC.+%28Li%29&rok=1+rokI'
$wp = 'https://dos.usz.edu.pl/wp-json/wp/v2/posts'

function Get-Text($url) {
  $wc = New-Object Net.WebClient
  $wc.Encoding = [Text.Encoding]::UTF8
  $wc.Headers.Add('User-Agent', 'Mozilla/5.0 plan-studenta')
  $wc.DownloadString($url)
}
function Convert-HtmlToText($h) {
  $t = $h -replace '(?i)<br\s*/?>', "`n" -replace '(?i)</p>', "`n" -replace '<[^>]+>', ''
  $t = [Net.WebUtility]::HtmlDecode($t)
  (($t -split "`n") | ForEach-Object { ($_ -replace '\s+', ' ').Trim() } | Where-Object { $_ }) -join "`n"
}

# --- plan ---
$raw = Get-Text $planUrl
$dni = 'Poniedziałek','Wtorek','Środa','Czwartek','Piątek'
$zajecia = @()
foreach ($tr in ($raw -split '(?i)<tr')) {
  if ($tr -notmatch '(?i)<th[^>]*>\s*(\d{1,2}\.\d{2})-(\d{1,2}\.\d{2})') { continue }
  $od = $matches[1]; $do = $matches[2]
  $tds = ($tr -split '(?i)<td') | Select-Object -Skip 1
  if ($tds.Count -ne 10) { continue }
  for ($i = 0; $i -lt 10; $i++) {
    $td = $tds[$i]
    $inputs = [regex]::Matches($td, '(?i)<input class="linkClass"[^>]*value="([^"]*)"') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) }
    $front = ($td -split '(?i)</td>')[0]
    $front = $front -replace '^[^>]*>', ''
    $front = $front -replace '(?is)<form.*?</form>', '' -replace '(?i)<input[^>]*>', ''
    $txt = Convert-HtmlToText $front
    if (-not $txt) { continue }
    $zajecia += [ordered]@{
      dzien = [int][math]::Floor($i / 2) + 1   # 1 = poniedziałek
      tydzien = if ($i % 2 -eq 0) { 'n' } else { 'p' }
      od = $od; do = $do
      tekst = $txt
      prowadzacy = if ($inputs.Count -ge 1) { $inputs[0] } else { '' }
      sala = if ($inputs.Count -ge 2) { $inputs[1] } else { '' }
      grupa = if ($inputs.Count -ge 3) { $inputs[2] } else { '' }
    }
  }
}
if ($zajecia.Count -lt 5) { throw "Plan: znaleziono tylko $($zajecia.Count) zajęć - strona mogła się zmienić." }
$aktualizacja = ''
try {
  $glowna = Get-Text 'https://planyzajec-efz.usz.edu.pl/plan'
  if ($glowna -match 'Aktualizacja planu:\s*([0-9.: ]+)') { $aktualizacja = $matches[1].Trim() }
} catch {}

# --- ogłoszenia ---
$poz = Get-Text "$wp`?search=$grupa&categories=361&after=2026-09-01T00:00:00&per_page=50&_fields=id,date,title,content,link"
$dos = Get-Text "$wp`?categories=364&per_page=8&_fields=id,date,title,content,link"
$conv = {
  param($json)
  $arr = $json | ConvertFrom-Json
  ,@($arr | ForEach-Object {
    [ordered]@{
      data = $_.date
      tytul = Convert-HtmlToText $_.title.rendered
      tresc = Convert-HtmlToText $_.content.rendered
      link = $_.link
    }
  })
}

$out = [ordered]@{
  pobrano = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
  aktualizacjaPlanu = $aktualizacja
  grupa = $grupa
  zajecia = $zajecia
  zmiany = & $conv $poz
  dos = & $conv $dos
}
$json = $out | ConvertTo-Json -Depth 6
$path = Join-Path $PSScriptRoot 'data.json'
[IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding $false))
"OK: $($zajecia.Count) zajęć, $($out.zmiany.Count) ogłoszeń dla $grupa, $($out.dos.Count) ogłoszeń DOS -> $path"
