#_sdf1 Ollama LAN testing harness
#_ver 0.2
#_class user,common,testing harness,powershell,claude,1,none

<#
    OLLAMA-EX: a testing harness for an unauthenticated Ollama server on the LAN.

    -Lists the models installed on the server and lets you pick one
    -Sends single-use prompts (no chat history; every prompt is independent)
    -Shows each reply in MACROSS's screenResultsForm window, with timing/token stats

    Server address, in order of preference:
        1. the -spiritia value (e.g. "4s" in the main menu, or valkyrie -o)
        2. the AI server URL from MACROSS's configuration ($dyrl_CONF.hrn, decoded with gerwalk)
        3. $env:OLLAMA_HOST
        4. the last server used (remembered in $dyrl_TMP\OLLAMA-EX.host)
        5. $OT_DEFAULT below
    You can always change it at the prompt.

    NOTE: traffic is plain HTTP with no authentication. Don't send anything to the
    server that shouldn't cross your LAN in cleartext. Model output is treated as
    untrusted: screenResultsForm never renders HTML, runs scripts or opens links.

    This script is provided as a demonstration template for MACROSS's "aiAsk" function.
#>

### START COPY
param(
    $deculture,
    $pythonsrc=$null,
    $spiritia=$null
)
if( $pythonsrc ){
    $Global:CALLER = $pythonsrc
    foreach( $core in (Get-ChildItem "$(($env:TEMPENV -Split ';')[0])\corefuncs\*.ps1" |
    Where-Object{$_.Name -ne 'configurations.ps1'})){ . $core.fullname }
    spaceFold
}
## END COPY


if($HELP){
    cls
    "`n`n"
    w '
    OLLAMA-EX is a testing harness for an Ollama server on your LAN.

    It lists the server''s models, lets you pick one, and sends one-off
    prompts. Every prompt stands alone; nothing from earlier prompts is
    sent to the model. Replies open in a results window.

    At the prompt screen you can type a multi-line prompt and finish it
    with a line containing only a period ( . ). Start a prompt with
    @ followed by a file path to send that file''s contents instead.

    Add an "s" plus a server address to your menu selection to skip the
    server question, e.g. "4s 10.0.0.5:11434".

    Hit ENTER to close.' y
    Read-Host
    Return
}

## This diamond needs MACROSS's display and REST functions
if(@(Get-Command screenResultsForm,aiAsk -ErrorAction SilentlyContinue).Count -lt 2){
    Write-Host "`n OLLAMA-EX must be run from MACROSS (screenResultsForm or aiAsk is not loaded).`n" -f Yellow
    Return
}


############################  SETTINGS  ############################
$OT_DEFAULT  = 'http://localhost:11434'     ## Change this to your LAN server
## Settings that change while running live in one hashtable, because MACROSS dot-sources
## diamonds inside a function and $Script: would point at MACROSS's own scope.
$OT = @{
    host    = $null                         ## Set by otConnect_
    timeout = 300                           ## Seconds to wait for a reply (large models load slowly)
    temp    = $null                         ## Temperature; $null uses the model's default
    ctx     = $null                         ## Context window (num_ctx); $null uses the model's default
    system  = ''                            ## Optional system prompt
}
$OT_HOSTFILE = if($dyrl_TMP){ Join-Path $dyrl_TMP 'OLLAMA-EX.host' }else{ $null }
$OT_SAVEDIR  = if($dyrl_OUTFILES){ Join-Path $dyrl_OUTFILES 'ollama' }else{ Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'ollama' }
####################################################################


## Normalize "host", "host:port" or "http://host:port" into a base URL
function otHost_([string]$h){
    $h = "$h".Trim().TrimEnd('/')
    if(-not $h){ Return $null }
    if($h -notmatch '^[a-z]+://'){ $h = "http://$h" }
    try{ $u = [Uri]$h }catch{ Return $null }
    if($u.Scheme -notin @('http','https') -or -not $u.Host){ Return $null }
    $port = if($h -match '://[^/]+:\d+'){ $u.Port }else{ 11434 }
    Return "$($u.Scheme)://$($u.Host):$port"
}

## Call the Ollama API (version, tags, show) through MACROSS's restCall. No retries: this
## is interactive, so failures are reported right away. Throws with the server's error message.
function otCall_([string]$method,[string]$path,$body=$null,[int]$to=15){
    restCall -uri "$($OT.host)$path" -method $method -body $body -timeout $to -retry 0 -errPath 'error'
}

## Ollama provider profile for aiAsk (see "macrossHelp aiAsk"). Ollama has no auth; the body
## maps aiAsk's generic options to Ollama's own (num_ctx etc.), and the paths say where the
## reply and token counts are in /api/generate's response.
function profOllama_([string]$base,[string]$model){
    @{
        name = 'ollama'; base = $base; path = '/api/generate'; model = $model
        auth = $null
        body = {
            param($prompt,$system,$opts,$P)
            $b = @{ model = $P.model; prompt = $prompt; stream = $false }
            if($system){ $b.system = $system }
            $o = @{}
            if($null -ne $opts.temperature){ $o.temperature = [double]$opts.temperature }
            if($null -ne $opts.ctx){ $o.num_ctx = [int]$opts.ctx }
            if($o.Count){ $b.options = $o }
            $b
        }
        text = 'response'; think = 'thinking'; stop = 'done_reason'
        tokIn = 'prompt_eval_count'; tokOut = 'eval_count'; err = 'error'
    }
}

## The AI server URL configured at setup (config key "hrn", base64 encoded). Returns
## $null when it isn't set ('none') or doesn't decode to an http(s) address.
function otConfHost_(){
    $enc = if($dyrl_CONF){ $dyrl_CONF.hrn }else{ $null }
    if(-not $enc -or $enc -eq 'none'){ Return $null }
    try{ gerwalk $enc; $url = "$dyrl_PT" }catch{ Return $null }
    if($url -eq 'none'){ Return $null }
    Return (otHost_ $url)
}

## Ask for (and test) the server address
function otConnect_(){
    $guess = $null
    $conf = otConfHost_
    if($spiritia){ $guess = $spiritia }
    elseif($conf){ $guess = $conf }
    elseif($env:OLLAMA_HOST){ $guess = $env:OLLAMA_HOST }
    elseif($OT_HOSTFILE -and (Test-Path $OT_HOSTFILE)){ $guess = (Get-Content $OT_HOSTFILE -First 1) }
    if(-not $guess){ $guess = $OT_DEFAULT }
    $guess = otHost_ $guess

    while($true){
        w "`n Ollama server [" g -i; w "$guess" c -i -n; w ']  (ENTER to accept, "q" to quit): ' g -i -n
        $a = (Read-Host).Trim()
        if($a -eq 'q'){ Return $false }
        $try = if($a){ otHost_ $a }else{ $guess }
        if(-not $try){ w " That isn't a valid address. Use host, host:port or http://host:port" y; Continue }
        $OT.host = $try
        try{
            $v = otCall_ 'GET' '/api/version'
            w " Connected to $($OT.host) (Ollama $($v.version))" g
            if($OT_HOSTFILE){ try{ Set-Content -Path $OT_HOSTFILE -Value $OT.host -ErrorAction Stop }catch{} }
            if($OT.host -like 'http://*'){ w ' Traffic to this server is unencrypted HTTP.' y }
            Return $true
        }
        catch{
            w " Could not reach ${try}: $($_.Exception.Message)" r
            $guess = $try
        }
    }
}

## List the installed models and have the user pick one. Returns the model name or $null.
function otPickModel_(){
    try{ $tags = otCall_ 'GET' '/api/tags' }
    catch{ w " $($_.Exception.Message)" r; Return $null }
    $models = @($tags.models | Sort-Object name)
    if(-not $models.Count){ w " The server has no models installed (try 'ollama pull <model>' on it)." y; Return $null }

    Write-Host ""
    w ('  #   {0,-40} {1,8} {2,7} {3,-8} {4}' -f 'MODEL','SIZE','PARAMS','QUANT','FAMILY') c -u
    $i = 0
    foreach($m in $models){
        $i++
        $gb = '{0:N1}GB' -f ($m.size / 1GB)
        $d = $m.details
        w ('{0,3}   {1,-40} {2,8} {3,7} {4,-8} {5}' -f $i,$m.name,$gb,$d.parameter_size,$d.quantization_level,$d.family) g
    }
    while($true){
        w "`n Select a model (1-$i), or ENTER to cancel: " g -i
        $a = (Read-Host).Trim()
        if(-not $a){ Return $null }
        if($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $i){ Return $models[[int]$a - 1].name }
        $hit = @($models | ?{ $_.name -eq $a })
        if($hit.Count){ Return $hit[0].name }
        w ' Invalid selection.' y
    }
}

## Collect a multi-line prompt; "." alone on a line ends it, "@path" loads a file
function otReadPrompt_(){
    w "`n Enter your prompt. End with a line containing only '.'  (or '@C:\path\file.txt' to load a file)" g
    $lines = New-Object System.Collections.ArrayList
    while($true){
        $l = Read-Host ' '
        if($lines.Count -eq 0 -and $l -match '^\s*@(.+)$'){
            $f = $Matches[1].Trim().Trim('"')
            if(Test-Path -LiteralPath $f -PathType Leaf){
                w " Loaded $f" g
                Return (Get-Content -LiteralPath $f -Raw -Encoding UTF8)
            }
            w " File not found: $f" y; Continue
        }
        if($l -eq '.'){ Break }
        [void]$lines.Add($l)
    }
    Return ((@($lines) -join "`n").Trim())
}

## Show model details from /api/show
function otModelInfo_([string]$model){
    try{ $s = otCall_ 'POST' '/api/show' @{ model = $model } }
    catch{ w " $($_.Exception.Message)" r; Return }
    $d = $s.details
    $md = "# $model`n`n| Property | Value |`n|---|---|`n"
    $md += "| Family | $($d.family) |`n| Parameters | $($d.parameter_size) |`n| Quantization | $($d.quantization_level) |`n| Format | $($d.format) |`n"
    if($s.capabilities){ $md += "| Capabilities | $(@($s.capabilities) -join ', ') |`n" }
    if($s.model_info){
        $s.model_info.PSObject.Properties | ?{ $_.Name -match '\.(context_length|embedding_length|block_count)$' } | %{
            $md += "| $($_.Name) | $($_.Value) |`n"
        }
    }
    if($s.parameters){ $md += "`n## Default parameters`n``````text`n$($s.parameters)`n```````n" }
    if($s.system){ $md += "`n## Built-in system prompt`n``````text`n$($s.system)`n```````n" }
    if($s.license){ $md += "`n## License (first lines)`n``````text`n$((($s.license -split "`n") | Select -First 12) -join "`n")`n```````n" }
    screenResultsForm -t $md -h "Ollama model info - $model" -f markdown
}

## Send one standalone prompt and display the reply
function otSend_([string]$model,[string]$prompt){
    $P = profOllama_ $OT.host $model
    w "`n Waiting for $model (timeout $($OT.timeout)s)..." c
    ## aiAsk logs failures (restCall) and every call's size/tokens; no errLog needed here
    try{ $a = aiAsk -p $P -prompt $prompt -system $OT.system -opts @{ temperature = $OT.temp; ctx = $OT.ctx } -timeout $OT.timeout }
    catch{ w " $($_.Exception.Message)" r; Return $null }

    ## aiAsk already split out reasoning (the thinking field or <think> tags). Load time and
    ## tokens/sec are Ollama-only, so they come from the raw response.
    $reply = "$($a.text)"
    $think = "$($a.think)"
    $r = $a.raw

    $ns = 1e9
    $tps = if($r.eval_duration){ '{0:N1}' -f ($a.tokOut / ($r.eval_duration / $ns)) }else{ 'n/a' }
    $stats = "| Stat | Value |`n|---|---|`n" +
        "| Server | $($OT.host) |`n| Model | $model |`n" +
        "| Wall time | $('{0:N2}' -f $a.seconds)s |`n" +
        "| Load time | $('{0:N2}' -f ($r.load_duration / $ns))s |`n" +
        "| Prompt tokens | $($a.tokIn) |`n| Reply tokens | $($a.tokOut) |`n" +
        "| Tokens/sec | $tps |`n| Done reason | $($a.stop) |`n" +
        "| Temperature | $(if($null -ne $OT.temp){ $OT.temp }else{ 'default' }) |`n" +
        "| num_ctx | $(if($null -ne $OT.ctx){ $OT.ctx }else{ 'default' }) |"

    $quote = { param($t) (("$t".Trim() -split "`r?`n") | %{ "> $_" }) -join "`n" }
    $md = "$($reply.Trim())`n`n---`n## Run details`n$stats`n"
    if($OT.system){ $md += "`n### System prompt`n$(& $quote $OT.system)`n" }
    $md += "`n### Prompt`n$(& $quote $prompt)`n"
    if($think.Trim()){ $md += "`n### Model reasoning`n$(& $quote $think)`n" }

    $tok = if($a.tokOut){ "$($a.tokOut) tokens, " }else{ '' }
    w " Reply received ($tok$('{0:N1}' -f $a.seconds)s). Close the results window to continue." g
    screenResultsForm -t $md -h "Ollama - $model" -f markdown

    Return [pscustomobject]@{ model = $model; system = $OT.system; prompt = $prompt; reply = $reply.Trim(); stats = $r }
}

## Save the last result as a .chat file (viewable with "chats" in the main menu)
function otSave_($last){
    if(-not $last){ w ' Nothing to save yet.' y; Return }
    $msgs = @()
    if($last.system){ $msgs += @{ role = 'system'; content = $last.system } }
    $msgs += @{ role = 'user'; content = $last.prompt }
    $msgs += @{ role = 'assistant'; content = $last.reply }
    try{
        if(-not (Test-Path $OT_SAVEDIR)){ New-Item -ItemType Directory -Path $OT_SAVEDIR -Force | Out-Null }
        $safe = ($last.model -replace '[^\w.-]+','_')
        $out = Join-Path $OT_SAVEDIR "$(Get-Date -Format 'yyyyMMdd-HHmmss')_$safe.chat"
        $json = ConvertTo-Json -InputObject @{ model = $last.model; messages = $msgs } -Depth 5
        [IO.File]::WriteAllText($out, $json, (New-Object Text.UTF8Encoding($false)))
        w " Saved to $out" g
    }
    catch{ w " Could not save: $($_.Exception.Message)" r }
}

## Set temperature, num_ctx and timeout
function otOptions_(){
    w "`n Leave blank to keep the current value; enter 'd' to use the model default." g
    $a = (Read-Host " Temperature [$(if($null -ne $OT.temp){ $OT.temp }else{ 'default' })]").Trim()
    if($a -eq 'd'){ $OT.temp = $null }
    elseif($a -match '^\d*\.?\d+$'){ $OT.temp = [double]$a }
    $a = (Read-Host " Context window num_ctx [$(if($null -ne $OT.ctx){ $OT.ctx }else{ 'default' })]").Trim()
    if($a -eq 'd'){ $OT.ctx = $null }
    elseif($a -match '^\d+$'){ $OT.ctx = [int]$a }
    $a = (Read-Host " Timeout in seconds [$($OT.timeout)]").Trim()
    if($a -match '^\d+$' -and [int]$a -gt 0){ $OT.timeout = [int]$a }
}



#############################  MAIN  ###############################
cls
"`n"
w ' OLLAMA-EX - single-use prompts to an Ollama server on your LAN' c -u

if(-not (otConnect_)){ Return }
$OT_MODEL = otPickModel_
if(-not $OT_MODEL){ Return }

## Data handed over by another diamond (or via -o) can be attached to prompts
$OT_CONTEXT = $null
$handoff = if($deculture){ $deculture }elseif($PROTOCULTURE){ $PROTOCULTURE }else{ $null }
if($handoff){
    $show = "$handoff"; if($show.Length -gt 200){ $show = $show.Substring(0,200) + '...' }
    w "`n $(if($CALLER){ "$CALLER" }else{ 'MACROSS' }) passed this value:" g
    w " $show" c
    w ' Attach it to the end of each prompt as context? (y/n) ' g -i
    if((Read-Host) -match '^y'){ $OT_CONTEXT = "$handoff" }
}

$OT_LAST = $null
while($true){
    "`n"
    w " Server: $($OT.host)   Model: " g -i; w "$OT_MODEL" y -i -n
    if($OT.system){ w '   [system prompt set]' m -i -n }
    if($OT_CONTEXT){ w '   [context attached]' m -i -n }
    ''
    w ' ENTER = new prompt   m = change model   i = model info   s = system prompt' g
    w ' o = options   v = save last reply as .chat   q = quit' g
    $c = (Read-Host ' ').Trim().ToLower()

    if($c -eq 'q'){ Break }
    elseif($c -eq 'm'){
        $new = otPickModel_
        if($new){ $OT_MODEL = $new }
    }
    elseif($c -eq 'i'){ otModelInfo_ $OT_MODEL }
    elseif($c -eq 's'){
        w "`n Current system prompt: $(if($OT.system){ $OT.system }else{ '(none)' })" g
        w " Type a new system prompt, 'c' to clear it, or ENTER to keep it:" g
        $a = Read-Host ' '
        if($a -eq 'c'){ $OT.system = '' }
        elseif($a.Trim()){ $OT.system = $a.Trim() }
    }
    elseif($c -eq 'o'){ otOptions_ }
    elseif($c -eq 'v'){ otSave_ $OT_LAST }
    elseif($c -eq ''){
        $p = otReadPrompt_
        if(-not $p){ w ' Empty prompt; nothing sent.' y; Continue }
        if($OT_CONTEXT){ $p = "$p`n`n--- Context ---`n$OT_CONTEXT" }
        $res = otSend_ $OT_MODEL $p
        if($res){ $OT_LAST = $res }
    }
    else{ w ' Unknown option.' y }
}

w "`n Exiting OLLAMA-EX.`n" g
