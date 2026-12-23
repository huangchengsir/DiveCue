param([string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
# Exercise the compiled host's recognition rules without starting a worker or sending input.
$binary=(Resolve-Path -LiteralPath (Join-Path $OutDir 'DiveCueHost.exe')).Path
$type=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($binary)).GetType('SkydiveBridge.Composer',$true)
function Test-ComposerRule([string]$Name, [object[]]$Values, $Expected) {
    $rule=$type.GetMethod($Name,[Reflection.BindingFlags]'Static,NonPublic')
    if($rule.Invoke($null,$Values) -cne $Expected){throw "$Name failed: $Values"}
}
Test-ComposerRule IsSend @('SendButton','') $true
Test-ComposerRule IsSend @('SendMessageButton','') $true
Test-ComposerRule IsSend @('Voice','麦克风') $false
Test-ComposerRule IsSend @('','提交任务') $true
Test-ComposerRule IsSend @('','发送消息（Enter）') $true
Test-ComposerRule IsSend @('','Send task (Enter)') $true
Test-ComposerRule IsSend @('SavedDraft','继续编辑') $false
Test-ComposerRule IsSend @('','Send feedback') $false
Test-ComposerRule EnterHint @('TaskText','Enter to share your screen and send. Shift+Enter for a new line.') $true
Test-ComposerRule EnterHint @('TaskText','按 Enter 键发送。') $true
Test-ComposerRule EnterHint @('Other','Enter to send') $false
Test-ComposerRule EnterHint @('TaskText','Ctrl+Enter to send') $false
Test-ComposerRule SelectSend @($true,$true,$true,$true,$true,100L) 'wait'
Test-ComposerRule SelectSend @($true,$true,$true,$true,$true,750L) 'invoke'
Test-ComposerRule SelectSend @($true,$false,$true,$true,$true,900L) 'send_disabled'
Test-ComposerRule SelectSend @($true,$true,$false,$true,$true,950L) 'enter'
Test-ComposerRule SelectSend @($true,$true,$false,$false,$true,950L) 'space'
Test-ComposerRule SelectSend @($true,$true,$false,$false,$false,950L) 'button_not_invokable'
Test-ComposerRule SelectSend @($false,$false,$false,$true,$false,950L) 'enter'
Test-ComposerRule SelectSend @($false,$false,$false,$false,$false,950L) 'send_not_available'
Test-ComposerRule CanUndoDraft @($true,$false,$false,0) $true
Test-ComposerRule CanUndoDraft @($false,$false,$false,-1) $true
foreach($count in -1,1,2){ Test-ComposerRule CanUndoDraft @($true,$false,$false,$count) $false }
Test-ComposerRule CanUndoDraft @($true,$true,$false,0) $false
Test-ComposerRule CanUndoDraft @($true,$false,$true,0) $false
$type=$type.Assembly.GetType('SkydiveBridge.Desktop',$true)
foreach($err in 0,87,170,1237){
    Test-ComposerRule CanRetryEnter @([uint32]0,$err) $true
    Test-ComposerRule CanRetryEnter @([uint32]1,$err) $false
    Test-ComposerRule CanRetryEnter @([uint32]2,$err) $false
}
foreach($err in 5,6,50,998){
    Test-ComposerRule CanRetryEnter @([uint32]0,$err) $false
}
$pair=$type.GetMethod('KeyPair',[Reflection.BindingFlags]'Static,NonPublic')
foreach($scan in $false,$true){
    $keys=$pair.Invoke($null,@([uint16]13,[uint16]28,$scan))
    $flags=if($scan){8}else{0}
    $virtual=if($scan){0}else{13}
    if($keys.Length -ne 2 -or [Runtime.InteropServices.Marshal]::SizeOf($keys[0]) -ne 40){throw 'Invalid x64 INPUT layout'}
    for($i=0;$i -lt 2;$i++){
        foreach($entry in @{Type=1;Key=$virtual;Scan=28;Flags=($flags+2*$i)}.GetEnumerator()){
            $value=$keys[$i].GetType().GetField($entry.Key,[Reflection.BindingFlags]'Instance,NonPublic').GetValue($keys[$i])
            if($value -ne $entry.Value){throw "Invalid key field $($entry.Key)"}
        }
    }
}
$flags=[Reflection.BindingFlags]'Static,NonPublic'
$report=[Activator]::CreateInstance($type.Assembly.GetType('SkydiveBridge.Result',$true),$true)
$type.GetMethod('DescribeSelf',$flags).Invoke($null,@($report,'sender'))
$delivery=$report.GetType().GetField('Delivery',[Reflection.BindingFlags]'Instance,NonPublic').GetValue($report)
if($delivery.Count -ne 1 -or $delivery[0] -notmatch "^\d+ sender $PID \d+ [01] [01]$"){throw 'Token diagnostics failed'}
Write-Output $delivery[0]
$hostType=$type.Assembly.GetType('SkydiveBridge.DiveCueHost',$true)
$parser=$hostType.GetMethod('DesktopJob',$flags)
foreach($sample in @('desktop ZGVtbw== -','MANUAL desktop ZGVtbw== -','MANUAL edge ZGVtbw== -','desktop notepad -')){
    $job=$parser.Invoke($null,@($sample))
    foreach($prop in 'ManualEnter','Notepad'){
        $expected=if($prop -eq 'ManualEnter'){$sample.StartsWith('MANUAL ')}else{$sample -eq 'desktop notepad -'}
        $actual=$job.GetType().GetProperty($prop,[Reflection.BindingFlags]'Instance,NonPublic').GetValue($job)
        if($actual -ne $expected){throw "Unexpected $prop on $sample"}
    }
}
Write-Output 'Composer rules, query-only token checks, command modes and x64 input pairs OK'
