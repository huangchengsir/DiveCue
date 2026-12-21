[CmdletBinding(DefaultParameterSetName='Health')]
param(
    [Parameter(Mandatory,ParameterSetName='Ask',Position=0)][string]$Prompt,
    [Parameter(Mandatory,ParameterSetName='Get')][string]$Get,
    [Parameter(ParameterSetName='Ask')][string]$Id=[guid]::NewGuid().ToString('N'),
    [Parameter(ParameterSetName='Ask')][switch]$Wait,
    [Parameter(ParameterSetName='Health')][switch]$Health,
    [switch]$Connection
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$sessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId
$file=Join-Path $env:LOCALAPPDATA "SkydiveRelay\session-$sessionId.bin"
if(!(Test-Path -LiteralPath $file)){throw 'No local session. Start DiveCue first.'}
$plain=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($file),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
$session=[Text.Encoding]::UTF8.GetString($plain).Split([char]10)
$url=$session[0]
$key=$session[1]
if($url -cnotmatch '\Ahttp://127\.0\.0\.1:[0-9]{1,5}\z' -or $key -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Invalid session.'}
$options=@{Headers=@{Authorization="Bearer $key"};MaximumRedirection=0;TimeoutSec=5;UseBasicParsing=$true}
if($Connection){return [pscustomobject]@{Url=$url;Headers=$options.Headers}}
if($PSCmdlet.ParameterSetName -eq 'Health'){return Invoke-RestMethod @options -Uri "$url/health"}
if($PSCmdlet.ParameterSetName -eq 'Get'){
    if($Get -notmatch '\A[a-zA-Z0-9_-]{1,40}\z'){throw 'Invalid task ID.'}
    return Invoke-RestMethod @options -Uri "$url/tasks/$Get"
}
$body=@{id=$Id;action='ask';prompt=$Prompt}|ConvertTo-Json -Compress
$result=Invoke-RestMethod @options -Method Post -Uri "$url/tasks" -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
if(!$Wait){return $result}
$deadline=[DateTime]::UtcNow.AddMinutes(5)
while($result.state -in 'queued','running'){
    if([DateTime]::UtcNow -gt $deadline){throw "Still pending. Query -Get $Id. Do not resubmit."}
    Start-Sleep -Milliseconds 500
    $result=Invoke-RestMethod @options -Uri "$url/tasks/$Id"
}
return $result
