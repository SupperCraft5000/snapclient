# Stands in for a board: serves html/app.html and answers its requests with sample data.
#   pwsh -NoProfile -File test/app_ui/mock.ps1        then open http://localhost:8099/
#   -Amp         a board with a TAS5805M (Louder, Audio Brick)
#   -AmpBroken   the same, but the amplifier doesn't answer
#   -NoAuth      built without the device password (also without Python in the path)
#   -Closed      no password set, and the time to set one is over
param($Page = (Join-Path $PSScriptRoot '../../components/ui_http_server/html/app.html'), [switch]$Amp, [switch]$AmpBroken, [switch]$NoAuth, [switch]$Closed)
$l=[System.Net.HttpListener]::new();$l.Prefixes.Add('http://localhost:8099/');$l.Start()
$sha='a'*64
# Device password: the board's side of components/web_auth/README.md
$ui=Split-Path (Split-Path $Page);$noble=Join-Path ([IO.Path]::GetTempPath()) "noble_$PID.js.gz"
if(!$NoAuth){$py=Get-Command python3,python -ErrorAction SilentlyContinue|Select-Object -First 1;if($py){& $py $ui/third_party/bundle_noble.py $noble};if(!(Test-Path $noble)){Write-Host 'no Python: without device password';$NoAuth=$true}}
$prime=[regex]::Match([IO.File]::ReadAllText("$ui/html/auth.js"),"(?s)SRP_N = BigInt\('0x' \+(.*?)\);").Groups[1].Value -replace "[^0-9A-F]"
function Big([string]$h){[Numerics.BigInteger]::Parse("0$h",'HexNumber')}
function Bin([string]$h){if($h.Length%2){$h="0$h"};,[Convert]::FromHexString($h)}
function Hex($n){$h=$n.ToString('x').TrimStart('0');if($h.Length%2){$h="0$h"};$h}
function Sha([string]$h){[Convert]::ToHexString([Security.Cryptography.SHA512]::HashData((Bin $h))).ToLower()}
function Txt([string]$t){[Convert]::ToHexString([Text.Encoding]::UTF8.GetBytes($t)).ToLower()}
function Rnd($n){[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes($n)).ToLower()}
$bn=Big $prime;$g5='05'.PadLeft(768,'0');$salt='';$v=$null;$srp=$null;$ses=@{}
# body of a signed request, or $null if the signature is wrong
function Open-Request($q,[byte[]]$raw){
 $id,$seq,$tag=($q.Headers['X-Auth']??'') -split '\.';if(!$id -or !$ses[$id] -or [long]$seq -le $ses[$id].seq){return $null}
 $ota=$q.Url.AbsolutePath -eq '/api/ota/upload';$iv=[byte[]]::new(12);$be=[BitConverter]::GetBytes([uint64]$seq);[array]::Reverse($be);$be.CopyTo($iv,4)
 $aad=[Text.Encoding]::UTF8.GetBytes("snapclient-auth-v1`n$($q.HttpMethod)`n$($q.RawUrl)`n$(if($ota){'H'}else{'B'})`n$($raw.Length)")
 [byte[]]$ct=if($ota){@()}else{$raw};if(!$ct){$ct=[byte[]]::new(0)};$pt=[byte[]]::new($ct.Length)
 try{$a=[Security.Cryptography.AesGcm]::new($ses[$id].key,16);$a.Decrypt($iv,$ct,(Bin $tag),$pt,$aad)}catch{Write-Host "bad tag: $_";return $null}
 $ses[$id].seq=[long]$seq;return [Text.Encoding]::UTF8.GetString($pt)}
$general='{"hostname":"amped","mdns_enabled":true,"server_host":"","server_port":0,"wifi_tx_power":80,"dsp_available":true,"status_available":false,"eth_available":false,"pair_available":true,"web_ota_enabled":true,"udp_logger":false}'
$dsp='{"active_flow":3,"volume_curve_db_range":40,"flows":[{"id":"dspfStereo","name":"Stereo","description":"","enum_value":0,"parameters":[]},{"id":"dspfEQBassTreble","name":"EQ","description":"","enum_value":3,"parameters":[{"key":"fc_1","name":"Bass Frequency","unit":"Hz","min":20,"max":500,"default":100,"step":5,"current":100},{"key":"gain_1","name":"g","unit":"dB","min":-15,"max":15,"default":0,"step":1,"current":4},{"key":"fc_3","name":"t","unit":"Hz","min":2000,"max":16000,"default":8000,"step":100,"current":8000},{"key":"gain_3","name":"g","unit":"dB","min":-15,"max":15,"default":0,"step":1,"current":-3}]}]}'
$dev='{"board":"Custom","dac":"PCM51XX","board_name":"amped-esp32s3-plus","chip":"ESP32-S3","cpu_mhz":240,"mac":"02:00:00:00:00:01","build_date":"Dec 25 2026"}'
if($Amp -or $AmpBroken){$general=$general.Replace('"dsp_available"','"dac_available":true,"eq_available":true,"dsp_available"')}
$dacv=[ordered]@{state=3;digital_volume=48;analog_gain=12;dac_mode=0;mod_mode=0;sw_freq=0;bd_freq=0;mixer_mode=1;faults=@(@{name='Clock fault';active=$true},@{name='Over temperature warning';active=$true},@{name='PVDD undervoltage';active=$false})}
$eqv=[ordered]@{eq_mode=1;eq_ui_mode=0;eq_profile_left=0;eq_profile_right=0;channel_gain_left=0;channel_gain_right=0}
0..14|%{$eqv["eq_gain_l_$_"]=0;$eqv["eq_gain_r_$_"]=0}
# as on the board, some values have another name when they are written
$wname=@{modulation_mode='mod_mode';eq_profile_l='eq_profile_left';eq_profile_r='eq_profile_right';channel_gain_l='channel_gain_left';channel_gain_r='channel_gain_right'}
$pair='{"id":"x","name":"amped","on_wifi":true,"role":"none","followers":[]}'
while($l.IsListening){
 $c=$l.GetContext();$q=$c.Request;$r=$c.Response;$p=$q.Url.AbsolutePath;$m=$q.HttpMethod
 $raw=[byte[]]@();if($m -eq 'POST'){$ms=[IO.MemoryStream]::new();$q.InputStream.CopyTo($ms);$raw=$ms.ToArray()}
 $code=200;$type='text/plain';$out='ok';$file=$null;$body=if($raw.Length -lt 100000){[Text.Encoding]::UTF8.GetString($raw)}else{''}
 $signed=$m -eq 'POST' -and $p -notin '/api/auth/claim','/api/auth/start','/api/auth/verify'
 if($signed -and !$NoAuth){$body=Open-Request $q $raw}
 if($signed -and !$NoAuth -and !$v){$code=403;$out='no device password set'}
 elseif($signed -and !$NoAuth -and $null -eq $body){$code=401;$out='session expired'}
 elseif($p -eq '/scene'){$out=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'scene.html'));$type='text/html; charset=utf-8'}
 elseif($p -eq '/'){$out=[IO.File]::ReadAllText($Page);$type='text/html; charset=utf-8'}
 elseif($p -eq '/auth.js'){$out=[IO.File]::ReadAllText("$ui/html/auth.js");$type='application/javascript'}
 elseif($p -eq '/noble.js' -and !$NoAuth){$file=[IO.File]::ReadAllBytes($noble);$r.AppendHeader('Content-Encoding','gzip');$type='application/javascript'}
 elseif($p -like '/api/auth*' -and $NoAuth){$code=404;$out='not found'}
 elseif($p -eq '/api/auth'){$type='application/json';$out=@{password_set=!!$v;claim_open=!$v -and !$Closed;claim_left_s=500;user='admin'}|ConvertTo-Json -Compress}
 elseif($p -eq '/api/auth/claim'){if($v){$code=409;$out='a device password is set'}elseif($Closed){$code=403;$out='closed'}else{$j=$body|ConvertFrom-Json;$salt=$j.salt;$v=Big $j.verifier;$out='{}'}}
 elseif($p -eq '/api/auth/start'){$j=$body|ConvertFrom-Json;$priv=Big (Rnd 32);$mul=Big (Sha "$prime$g5");$pub=Hex (($mul*$v+[Numerics.BigInteger]::ModPow(5,$priv,$bn))%$bn)
  $u=Big (Sha ($j.A.PadLeft(768,'0')+$pub.PadLeft(768,'0')));$key=Sha (Hex ([Numerics.BigInteger]::ModPow((Big $j.A)*[Numerics.BigInteger]::ModPow($v,$u,$bn),$priv,$bn)))
  $hn=Bin (Sha $prime);$hg=Bin (Sha $g5);0..63|%{$hn[$_]=$hn[$_] -bxor $hg[$_]};$m1=Sha ([Convert]::ToHexString($hn)+(Sha (Txt 'admin'))+$salt+$j.A+$pub+$key)
  $srp=@{key=$key;m1=$m1;m2=Sha ($j.A+$m1+$key)};$type='application/json';$out="{`"salt`":`"$salt`",`"B`":`"$pub`"}"}
 elseif($p -eq '/api/auth/verify'){if(($body|ConvertFrom-Json).M -ne $srp.m1){$code=401;$out='wrong password'}else{$id=Rnd 8
  $ses[$id]=@{seq=0;key=[Security.Cryptography.HKDF]::DeriveKey('SHA256',(Bin $srp.key),32,(Bin $id),[Text.Encoding]::UTF8.GetBytes('snapclient web auth v1'))};$type='application/json';$out="{`"sid`":`"$id`",`"M2`":`"$($srp.m2)`"}"}}
 elseif($p -eq '/api/auth/logout'){$ses=@{};$out='{}'}
 elseif($p -eq '/api/auth/password'){$j=$body|ConvertFrom-Json;$salt=$j.salt;$v=Big $j.verifier;$out='{}'}
 elseif($p -eq '/api/factory_reset'){$v=$null;$ses=@{}}
 elseif($p -eq '/api/ota/upload'){$sha=$script:next;$out='{"success": true}'}
 elseif($AmpBroken -and $p -eq '/api/dac/settings'){$code=500;$out='{"error": "Failed to retrieve DAC settings"}'}
 elseif($p -in '/api/dac/settings','/api/eq/settings'){$t=if($p -like '*dac*'){$dacv}else{$eqv}
  if($m -eq 'POST'){Write-Host $p $body;foreach($e in ($body|ConvertFrom-Json).PSObject.Properties){$k=if($wname[$e.Name]){$wname[$e.Name]}else{$e.Name};if($t.Contains($k) -and $e.Name -notin $wname.Values){$t[$k]=$e.Value}}}
  $type='application/json';$out=$t|ConvertTo-Json -Compress -Depth 4}
 elseif($p -eq '/post'){Write-Host $q.RawUrl}
 elseif($p -eq '/restart'){$ses=@{}}
 else{$type='application/json';switch($p+$q.Url.Query){
  '/api/live'{$h=(0..59|%{"[$(-58-($_*7%11)),$(if($_ -in 20,41){2}else{0})]"}) -join ',';$out='{"up":93784,"connected":true,"playing":true,"volume":45,"muted":false,"buffer_ms":870,"buffer_max":1000,"reset":3,"dropouts":4,"heap":141000,"heap_min":90000,"psram":6500000,"power_save":true,"server":"192.0.2.5","server_port":1704,"version":"v1.0","ip":"192.0.2.20","ethernet":false,"ssid":"Home","rssi":-61,"channel":6,"history":['+$h+']}'}
  '/capabilities?tab=general'{$out=$general} '/capabilities?tab=dsp'{$out=$dsp} '/capabilities?tab=device'{$out=$dev}
  '/api/pair'{$out=$pair} '/api/pair/devices'{$out='{"server":true,"devices":[{"id":"y","name":"left","ip":"192.0.2.21","pair_support":true}]}'}
  '/api/ota/status'{$out='{"version":"v1.0","board_name":"amped-esp32s3-plus","sha256":"'+$sha+'","rollback":""}'}
  default{$code=404;$out='{}'}}}
 $script:next='b'*64
 [byte[]]$b=if($file){$file}else{[Text.Encoding]::UTF8.GetBytes($out)};$r.StatusCode=$code;$r.ContentType=$type;try{$r.OutputStream.Write($b);$r.Close()}catch{}
}
