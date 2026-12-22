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
Write-Output 'Composer rules OK'
