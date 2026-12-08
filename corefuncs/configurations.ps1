## MACROSS configuration management


$pa0_ = @{
    p1_='cGFzc3dvcmQ='
    p2_='UGFzc3dvcmQ='
    a1_='YWRtaW4gcGFzc3dvcmQ='
    a2_='YWRtaW4gdXNlcnM='
    a3_='dXNlcm5hbWVz'
}
$pa0_.keys | %{
    gerwalk $pa0_.$_
    Set-Variable -Name $_ -Value $dyrl_PT
}; rv pa0_

## Every user account in an AD group, including members of nested groups, as samAccountNames
## for the config form's Access tab (GPO lookups). Needs the RSAT ActiveDirectory module. The names are stored
## without a domain (setUser matches them to the bare acct name); kngResolve_ adds the domain
## when it looks up their SIDs.
function findUsers($gpnm){
    $n = "$gpnm".Trim() -replace '^.+\\'          ## allow DOMAIN\group
    $q = $n -replace "'","''"
    try{
        $g = Get-ADGroup -Filter "Name -eq '$q' -or SamAccountName -eq '$q'" -ErrorAction Stop | Select -First 1
        if(-not $g){ Return $null }
        $l = @(Get-ADGroupMember -Identity $g -Recursive -ErrorAction Stop |
            ?{ $_.objectClass -eq 'user' } | %{ $_.SamAccountName })
    }
    catch{
        w " $($_.Exception.Message)" y
        Return @()
    }
    if($l.Count -lt 1){ Return $null }
    Return @($l | Sort -Unique)
}

## The six tier lists (config keys), in display order
function confTierKeys_(){ @('tr1','tr2','tr3','ta1','ta2','ta3') }
function confTierLabel_([string]$k){ "Tier $($k.Substring(2)) $(if($k -like 'ta*'){ 'admins' }else{ 'users' })" }

## Per-tier values in one config key: 'tgp' (each tier's GPO, so the form can re-pull its members)
## and 'tmu' (names added to a GPO tier by hand; they stay in the tier when they're not in the GPO).
## Stored as "'tr1'='SOC1';'ta2'='SOC Admins'" or "none"; decoded to @{tr1='SOC1';ta2='SOC Admins'}.
## Every tier key (tr1..ta3) is still the complete list of that tier's members, which is all
## setUser and the config's domain slots read.
function confTierMap_([string]$text){
    $h = @{}
    foreach($m in [regex]::Matches("$text","'(t[ar][1-3])'='((?:[^']|'')*)'")){
        $h[$m.Groups[1].Value] = $m.Groups[2].Value -replace "''","'"
    }
    Return $h
}
function confTierText_([hashtable]$map){
    $l = @(confTierKeys_ | ?{ "$($map[$_])".Trim() } | %{ "'$_'='$("$($map[$_])".Trim() -replace "'","''")'" })
    if($l.Count){ Return ($l -join ';') }
    Return 'none'
}
## A config hashtable's decoded value ('' if it's missing)
function confVal_($h,[string]$k){
    if(-not $h -or -not $h[$k]){ Return '' }
    try{ gerwalk $h[$k]; Return "$dyrl_PT" }catch{ Return '' }
}
function returnDefault($ix,[switch]$bdis){
    if($bdis){
        $r = @("bm9fbmVlZDRibGFja2xpc3Qu",'0')
    }
    else{
        $conf = @{
            'dbg'=@("$(setLocal -i)",'1');
            'cre'='none';
            'hrn'='none';
            'con'="$dyrl_RESOURCES";
            'log'="$dyrl_RESOURCES\logs";
            'fwd'='none'
        }
        $r = $conf[$ix]
    }
    Return $r
}

## Initial setup: startUp runs this when there is no config. Everything is entered in the config
## form (setup mode); MACROSS closes when it's done.
function runStart(){
    $Global:dyrl_LOG = 'none'
    screenResults "$(' '*30)MACROSS INITIAL SETUP"
    screenResults -e
    w "`n Fill in each tab of the setup form, then click SAVE.`n" g
    confForm_ -setup
}
## "config" in the main menu: the config form, unlocked with the admin password ($actual, from
## xEntry). confForm_ checks the password itself (it must open the config's password slot).
function runModify($actual){
    if(-not $actual){ Return }      ## (ENTER at the prompt = cancel)
    confForm_ $actual
}


################################################################################################
##                                CONFIG FORM
##
## One window for everything in the config: initial setup (confForm_ -setup, from runStart) and
## every later change ("config" in the main menu, or diamondAudit -approve / -plugins for those tabs).
##   Settings         python/AI/content/log paths, log server, debug restriction, strict python,
##                    custom keys for diamonds (add, change, remove)
##   Security         admin password; team passphrase (set, change, or replace the team key)
##   Access           access control on/off ('uac'); the six tier lists with optional GPOs ('tgp'),
##                    GPO lookups, and names added by hand ('tmu')
##   Diamond scripts  the approved diamond scripts ('apr')
##   Plugins          the approved python plugins in corefuncs\plugins ('apl'; see aplGate_)
##
## The config key 'apr' lists the approved diamond scripts as "NAME:SHA256,NAME:SHA256,..." (or
## "none"); see aprParse_ and aprGate_ in validation.ps1 for how launches are checked.
## Approval changes take effect right away. Any other change closes MACROSS, because settings,
## access tiers and keys are loaded and locked at startup.
################################################################################################

## Strict python checks on? (config key 'str': '1' or '0'; configs from before it existed are strict)
function confStrict_($h=$dyrl_CONF){
    if(-not $h -or -not $h['str']){ Return $true }
    try{ gerwalk $h['str']; Return ("$dyrl_PT".Trim() -ne '0') }catch{ Return $true }
}
## Config keys the Settings tab never shows as custom settings: reserved values, access control,
## the team key and the approvals (they have their own tabs). dbg/bl0/str are its checkboxes.
function confFormSkip_(){ @('di1','di2','uac','bl0','dbg','str','tr1','tr2','tr3','ta1','ta2','ta3','tgp','tmu','tpk','tsk','apr','apl','krp') }

## KAWAMORI ROTATION AFTER TIER REMOVALS
## Someone removed from a tier may still hold an enrollment (or a copied .mori) for the shared
## keys, so when a config save removes anyone from a tier and keys exist, every shared key is
## rotated right after the save (new data key, all enrollments cut off, access re-granted from the
## new tier lists). Config key 'krp' ("<stamp>|<removed names>") marks a rotation that hasn't
## finished; while it's set, opening the config form runs the rotation again first.

## Every shared kawamori key file (.mori, not personal -own files) in the central and local kawa
## folders. A key in both folders is listed twice: each copy has its own data key.
function confKeyFiles_(){
    foreach($d in (kngDirs_ $dyrl_CONTENT $dyrl_RESOURCES)){
        if(-not $d -or -not (Test-Path -LiteralPath $d)){ Continue }
        foreach($fi in @(Get-ChildItem -File -LiteralPath $d -Filter '*.mori' -ErrorAction SilentlyContinue)){
            try{ $k = kngRead_ $fi.FullName }catch{ $k = $null }
            if($k -and -not $k.own){ $k }
        }
    }
}
## Rotate every shared key with the session's config (tier lists, team key). Keys are opened the
## usual way (domain access, enrollment, or the team passphrase, asked once). Returns the failures.
function confRotate_(){
    $dirs = kngDirs_ $dyrl_CONTENT $dyrl_RESOURCES
    $keys = @(confKeyFiles_)
    $bad = New-Object System.Collections.ArrayList
    $pc = $null; $n = 0; $act = 'Rotating kawamori keys'
    w "`n Rotating $($keys.Count) kawamori key file(s):" c
    try{
        foreach($k in $keys){
            $n++
            Write-Progress -Id 1 -Activity $act -Status "Key $n of $($keys.Count): $($k.id)" -PercentComplete ([int](100 * ($n - 1) / $keys.Count))
            $rt = if($k.tiers){ [int[]]@($k.tiers) }else{ [int[]]@(1,2,3) }
            $rp = if($k.extra){ [string[]]@($k.extra) }else{ [string[]]@() }
            kngSay_ "[$($k.id)] $($k._file)" Cyan
            try{
                $g = kngRewrapOne_ $k $dirs $dyrl_RESOURCES $rt $rp -rotate -passcache ([ref]$pc) -progress 1
                kngReport_ $g
            }
            catch{
                [void]$bad.Add("$($k.id) ($($k._file)): $($_.Exception.Message)")
                kngSay_ "Not rotated: $($_.Exception.Message)" Yellow
            }
        }
    }
    finally{
        kngWipe_ $pc
        Write-Progress -Id 1 -Activity $act -Completed
    }
    kngLog_ $(if($bad.Count){ 'WARN' }else{ 'INFO' }) "Rotation after tier removals: $($keys.Count - $bad.Count) of $($keys.Count) key file(s) rotated by $(kngMyName_)$(if($bad.Count){ "; failed: $($bad -join '; ')" })"
    Return ,$bad
}
## Run the rotation for config $h (raw, as saved) and clear 'krp' when every key was rotated.
## $pw = the admin password (to save the cleared marker). Returns $true when nothing is pending.
function confRotateNow_($h,[string]$pw){
    ## the kawamori helpers read the tier lists and team key from the session's config
    Remove-Variable -Force dyrl_CONF,N_ -Scope Global -ErrorAction SilentlyContinue
    startUp
    if(-not $dyrl_CONF){ w ' The config could not be loaded, so the keys were not rotated.' r; Return $false }
    $bad = confRotate_
    if($bad.Count){
        w "`n $($bad.Count) key file(s) were NOT rotated:" r
        foreach($b in $bad){ w "   $b" y }
        w ' The rotation stays pending: it runs again the next time the config form is opened.' y
        try{ errLog WARN 'MACROSS.config' "Kawamori rotation after tier removals is incomplete ($($bad.Count) key file(s) failed)" -forward }catch{ }
        Return $false
    }
    [void]$h.Remove('krp')
    try{ confSave_ $h $pw $pw }
    catch{ w " Every key was rotated, but the config could not be updated: $($_.Exception.Message)" y; Return $false }
    w "`n Every kawamori key was rotated. Enrolled accounts must enroll again (main menu: enroll)." g
    Return $true
}

## Config form text size ("-"/"+" buttons, Ctrl -/+/0), remembered per user in
## %LOCALAPPDATA%\MACROSS\conf.zoom (separate from screenResultsForm's srf.zoom)
function confZoomFile_(){ if($env:LOCALAPPDATA){ Join-Path $env:LOCALAPPDATA 'MACROSS\conf.zoom' } }
function confZoomGet_(){
    try{
        $zf = confZoomFile_
        if($zf -and (Test-Path -LiteralPath $zf -PathType Leaf)){
            $z = [double]"$(Get-Content -LiteralPath $zf -First 1)".Trim()
            if($z -ge 0.5 -and $z -le 3){ Return $z }
        }
    }catch{}
    Return 1.0
}
function confZoomSave_([double]$z){
    try{
        $zf = confZoomFile_
        if(-not $zf){ Return }
        $d = Split-Path $zf
        if(-not (Test-Path -LiteralPath $d)){ New-Item -ItemType Directory -Path $d -Force | Out-Null }
        Set-Content -LiteralPath $zf -Value ([string]$z)
    }catch{}
}

function confForm_([string]$adminpw,[ValidateSet('settings','security','access','diamonds','plugins')][string]$tab='settings',[switch]$setup){
    $cur = [ordered]@{}
    if($setup){
        $h = @{}
        foreach($k in @('cre','hrn','con','log','fwd')){ $cur[$k] = [string](returnDefault $k) }
        $p = confPaths_
        $where = $(if($p.central){ $p.central }else{ $p.local })
    }
    else{
        if(-not $adminpw){ $adminpw = xEntry }
        $h = if($adminpw){ confLoad_ $adminpw -raw }else{ $null }   ## -raw: no machine overrides, so they aren't saved into the config
        if(-not $h){
            try{ errLog WARN 'MACROSS.config' "Config form refused for $USR on $dyrl_HN0 ($a1_)" -forward }catch{ }
            w " That $p1_ is not correct. Nothing was changed." y
            w ' Hit ENTER to continue.' g; Read-Host | Out-Null     ## (the main menu clears the screen next)
            Return
        }
        $where = "$dyrl_CONFSRC"
        ## A key rotation left pending by an earlier save (users removed from tiers) runs first
        if($h['krp']){
            $kp = "$(confVal_ $h 'krp')" -split '\|',2
            w "`n A kawamori key rotation is still pending: removed from the tiers of a key ($($kp[-1]))." y
            w ' Every shared key is rotated now, before the config form opens.' y
            [void](confRotateNow_ $h $adminpw)
            w ' Hit ENTER to continue to the config form.' g; Read-Host | Out-Null
        }
        foreach($k in @($h.Keys | Sort)){
            if($k -notIn (confFormSkip_)){ $cur[$k] = confVal_ $h $k }
        }
    }
    $tiers = @{}
    foreach($k in (confTierKeys_)){
        $tiers[$k] = @((confVal_ $h $k) -split ',' | %{ $_.Trim() } | ?{ $_ -and $_ -ne 'none' })
    }
    $in = @{
        setup   = [bool]$setup
        tab     = $tab
        where   = $where
        adminpw = $adminpw
        cur     = $cur
        dbg     = $(if($setup){ $true }else{ (confVal_ $h 'dbg') -eq '1' })
        strict  = $(if($setup){ $true }else{ confStrict_ $h })
        uac     = ((confVal_ $h 'uac') -eq '1')
        tiers   = $tiers
        gpo     = (confTierMap_ (confVal_ $h 'tgp'))
        man     = (confTierMap_ (confVal_ $h 'tmu'))
        tsk     = $h['tsk']         ## (as stored: the team private key, sealed with the team passphrase)
        old     = (aprParse_ (aprText_ $h))
        oldP    = (aprParse_ (aplText_ $h))
    }
    ## Shared kawamori key files and the tiers each one grants to (see KAWAMORI ROTATION above)
    $kf = @(if(-not $setup){ confKeyFiles_ })
    $in.keys = $kf.Count
    $in.keyTiers = @(foreach($x in $kf){ ,([int[]]@(if($x.tiers){ $x.tiers }else{ 1,2,3 })) })
    w ' Checking the diamonds folder...' g
    $in.rows = @(aprScan_ $in.old)
    w ' Checking the plugins folder...' g
    $in.rowsP = @(aplScan_ $in.oldP)

    $r = @(confFormUi_ $in) | ?{ $_ -is [hashtable] } | Select -Last 1   ## (ignore any stray output)
    if($null -eq $r){
        if($setup){
            w "`n Setup was cancelled; nothing was saved. Run MACROSS.ps1 to start the setup again.`n" y
            Remove-Variable dyrl_* -Force -Scope Global -ErrorAction SilentlyContinue
            Exit
        }
        w ' Nothing was changed.' y; Return
    }

    if($setup){
        $h['di1'] = gerwalk -e "$(Get-Random -Min 11111 -Max 99999)"
        $h['di2'] = gerwalk -e "$(Get-Random -Min 11111 -Max 99999)"
    }
    foreach($k in @($r.set.Keys)){ $h[$k] = gerwalk -e "$($r.set[$k])" }
    foreach($k in @($r.raw.Keys)){ $h[$k] = $r.raw[$k] }          ## team key values (already encoded)
    foreach($k in @($r.del)){ [void]$h.Remove($k) }
    $chg = aprDiff_ $in.old $r.apr
    if($setup -or $chg.Count){
        $v = if($r.apr.Count){ (@($r.apr.Keys) | Sort | %{ "$($_):$($r.apr[$_])" }) -join ',' }else{ 'none' }
        $h['apr'] = gerwalk -e $v
    }
    $chgP = aprDiff_ $in.oldP $r.apl
    if($setup -or $chgP.Count){
        $v = if($r.apl.Count){ (@($r.apl.Keys) | Sort | %{ "$($_):$($r.apl[$_])" }) -join ',' }else{ 'none' }
        $h['apl'] = gerwalk -e $v
    }
    $pw = $(if($r.pw){ $r.pw }else{ $adminpw })
    if(@($r.rotate).Count){ $h['krp'] = gerwalk -e "$(confStamp_)|$(@($r.rotate) -join ', ')" }   ## cleared once every key is rotated
    w "`n Encrypting and saving the configuration..." g
    try{ confSave_ $h $pw $adminpw }
    catch{
        w "`n The changes were NOT saved: $($_.Exception.Message)" r
        if($setup){
            w ' Hit ENTER to exit, then run MACROSS.ps1 to start the setup again.' g; Read-Host | Out-Null
            Remove-Variable dyrl_* -Force -Scope Global -ErrorAction SilentlyContinue
            Exit
        }
        Return
    }

    if(-not $setup){
        foreach($k in @($r.set.Keys)){
            if($k -ne 'bl0'){ try{ errLog INFO 'MACROSS.config' "Config $k was updated by $USR" }catch{ } }
        }
        foreach($k in @($r.del)){ try{ errLog INFO 'MACROSS.config' "Config $k was removed by $USR" }catch{ } }
        if($r.pw){ try{ errLog INFO 'MACROSS.config' "The $a1_ was changed by $USR" -forward }catch{ } }
        if($r.team -eq 'changed'){ try{ errLog INFO 'MACROSS.config' "Team passphrase changed by $env:USERDOMAIN\$env:USERNAME" }catch{ } }
        if($r.team -eq 'new'){ try{ errLog WARN 'MACROSS.config' "New team key created by $env:USERDOMAIN\$env:USERNAME; keys need kawamori all -rewrap" -forward }catch{ } }
        foreach($c in $chg){
            $x = $c -replace '^\S+ '
            try{ errLog INFO 'MACROSS.diamondAudit' "Approved diamond list changed by $USR`: $c`tsha256=$(if($r.apr.Contains($x)){ $r.apr[$x] }else{ 'none' })" -forward }catch{ }
        }
        foreach($c in $chgP){
            $x = $c -replace '^\S+ '
            try{ errLog INFO 'MACROSS.pluginAudit' "Approved plugin list changed by $USR`: $c`tsha256=$(if($r.apl.Contains($x)){ $r.apl[$x] }else{ 'none' })" -forward }catch{ }
        }
    }
    w "`n Saved:" g
    foreach($s in $r.summary){ w "   $s" g }
    if($r.team -eq 'new' -and $in.tsk){
        w "`n After MACROSS restarts, run:  kawamori all -rewrap" y
        w ' (from an account that can open the keys: a tier member, or an enrolled account).' y
    }
    if($setup){
        w "`n`n Setup is complete. Run the MACROSS.ps1 script to start MACROSS.`n" g
        pyPinNote_; w ''       ## the python checker hashes for validation.ps1
        Remove-Variable dyrl_* -Force -Scope Global -ErrorAction SilentlyContinue
        Exit
    }
    if(@($r.rotate).Count){
        try{ errLog WARN 'MACROSS.config' "Removed from kawamori key tiers by $USR`: $(@($r.rotate) -join ', '); rotating every shared key" -forward }catch{ }
        [void](confRotateNow_ $h $pw)
    }
    if($r.restart){
        ## Settings, access tiers and keys are locked in at startup, so start fresh
        w "`n MACROSS loads its settings at startup, so it will close now. Run MACROSS.ps1 to start it again." y
        w ' Hit ENTER to exit.' g; Read-Host | Out-Null
        Remove-Variable dyrl_* -Force -Scope Global -ErrorAction SilentlyContinue
        Exit
    }
    ## Approvals only: reload so this session uses the new list
    Remove-Variable -Force dyrl_CONF,N_ -Scope Global -ErrorAction SilentlyContinue
    startUp
    w " $($r.apr.Count) diamond script(s) and $($r.apl.Count) python plugin(s) approved. Hit ENTER to continue." g
    Read-Host | Out-Null
}

## The form itself. $in comes from confForm_ (current values, decoded; see there).
## Returns @{ set = changed settings (plaintext); raw = team key values (already encoded);
## del = removed keys; apr / apl = new diamond / plugin approvals; pw = new admin password or $null; team = 'none',
## 'changed' or 'new'; restart = $true unless only approvals changed; summary = list }, or $null
## if cancelled. Nothing is saved here.
function confFormUi_($in){
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $st = @{ result = $null; bulk = $false }       ## (event handlers can't assign this function's variables)
    $setup = [bool]$in.setup
    $cur = $in.cur; $dbg = [bool]$in.dbg; $strict = [bool]$in.strict; $rows = @($in.rows); $old = $in.old
    $rowsP = @($in.rowsP); $oldP = $in.oldP
    $rowsP = @($in.rowsP); $oldP = $in.oldP
    $hasTeam = [bool]$in.tsk
    $title = $(if($setup){ 'MACROSS Initial Setup' }else{ 'MACROSS Configuration' })
    $main = @('cre','hrn','con','log','fwd')
    $desc = @{
        cre = @('Default python','Path to a preferred python.exe (diamonds with .lang "python0" use it), or "none"')
        hrn = @('AI URL','Base URL of your AI service/API, or "none"')
        con = @('Content path','Share/folder for content and enrichment files; default is local corefuncs\resources')
        log = @('Logs folder','Where MACROSS writes its logs; "none" disables logging')
        fwd = @('Log server','SIEM/log collector as <hostname|ip>:port, or "none"')
    }
    $small = [System.Drawing.Font]::new('Consolas',8.25)
    $mono = [System.Drawing.Font]::new('Consolas',10)
    $note9 = [System.Drawing.Font]::new('Consolas',9)
    $big = [System.Drawing.Font]::new('Tahoma',11,[System.Drawing.FontStyle]::Bold)
    $shade = [System.Drawing.Color]::FromArgb(170,0,0,0)      ## behind text, so it reads over the background image

    ## Background and logo (from the original setup wizard)
    $img = @{}
    foreach($nm in @('background','icon')){
        try{ $img[$nm] = [System.Drawing.Image]::FromStream([IO.MemoryStream]::new([Convert]::FromBase64String((Get-Content -Raw "$dyrl_MACROSS\corefuncs\resources\$nm.bimg")))) }
        catch{ $img[$nm] = $null }
    }

    $mkLabel = {
        param($parent,$text,$x,$y,$w,$h,$color='YELLOW',$font=$null)
        $l = New-Object System.Windows.Forms.Label
        $l.Location = New-Object System.Drawing.Point($x,$y)
        $l.Size = New-Object System.Drawing.Size($w,$h)
        $l.ForeColor = $color
        $l.BackColor = $shade
        if($font){ $l.Font = $font }
        $l.Text = $text
        $parent.Controls.Add($l)
        $l
    }
    $mkButton = {
        param($parent,$text,$x,$y,$w)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text
        $b.Location = New-Object System.Drawing.Point($x,$y)
        $b.Size = New-Object System.Drawing.Size($w,30)
        $b.ForeColor = 'YELLOW'
        $b.BackColor = 'BLUE'
        $parent.Controls.Add($b)
        $b
    }
    $mkBox = {
        param($parent,$x,$y,$w,[bool]$secret=$false)
        $b = New-Object System.Windows.Forms.TextBox
        $b.Location = New-Object System.Drawing.Point($x,$y)
        $b.Size = New-Object System.Drawing.Size($w,22)
        $b.Font = $mono
        $b.UseSystemPasswordChar = $secret
        $parent.Controls.Add($b)
        $b
    }
    $mkPage = {
        param($tc,$text)
        $p = New-Object System.Windows.Forms.TabPage
        $p.Text = $text
        $p.UseVisualStyleBackColor = $false
        $p.BackColor = 'BLACK'
        if($img.background){ $p.BackgroundImage = $img.background; $p.BackgroundImageLayout = 'Stretch' }
        $tc.TabPages.Add($p)
        $p
    }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title
    $f.Font = [System.Drawing.Font]::new('Tahoma',9.5)
    $f.ForeColor = 'WHITE'
    $f.BackColor = 'BLACK'
    if($img.background){ $f.BackgroundImage = $img.background; $f.BackgroundImageLayout = 'Stretch' }
    $f.ClientSize = New-Object System.Drawing.Size(1310,700)
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false
    $f.StartPosition = 'CenterScreen'

    if($img.icon){
        $logo = New-Object System.Windows.Forms.PictureBox
        $logo.Location = New-Object System.Drawing.Point(10,6)
        $logo.Size = New-Object System.Drawing.Size(120,42)
        $logo.SizeMode = 'Zoom'
        $logo.BackColor = 'Transparent'
        $logo.Image = $img.icon
        $f.Controls.Add($logo)
    }
    if($setup){
        $htxt = "INITIAL SETUP: fill in each tab, then click SAVE. The Settings tab and the Security tab ($a1_ and team passphrase) are required.`nThe config will be created in: $($in.where)"
    }
    else{
        $htxt = "Config: $($in.where)`nSaving changes to Settings, Security or Access closes MACROSS (they're loaded at startup). Diamond and plugin approvals apply right away."
    }
    [void](& $mkLabel $f $htxt 145 8 1155 40 'YELLOW' $note9)

    $tabs = New-Object System.Windows.Forms.TabControl
    $tabs.Location = New-Object System.Drawing.Point(10,56)
    $tabs.Size = New-Object System.Drawing.Size(1290,600)
    $f.Controls.Add($tabs)
    $tSet = & $mkPage $tabs 'Settings'
    $tSec = & $mkPage $tabs 'Security'
    $tAcc = & $mkPage $tabs 'Access'
    $tDia = & $mkPage $tabs 'Diamond scripts'
    $tPlg = & $mkPage $tabs 'Plugins'
    switch($in.tab){
        'security'{ $tabs.SelectedTab = $tSec }
        'access'  { $tabs.SelectedTab = $tAcc }
        'diamonds'{ $tabs.SelectedTab = $tDia }
        'plugins' { $tabs.SelectedTab = $tPlg }
    }

    ##############  Settings tab  ##############
    [void](& $mkLabel $tSet ('"none" turns a setting off; "keep" restores a path''s default.' +
        "`nCustom settings are for your own diamonds (they read them from `$dyrl_CONF); " +
        $(if($setup){ 'add them with "Add setting".' }else{ '"Remove" deletes one when you SAVE.' })) 6 6 1270 36 'YELLOW' $small)
    $pnl = New-Object System.Windows.Forms.Panel
    $pnl.Location = New-Object System.Drawing.Point(6,46)
    $pnl.Size = New-Object System.Drawing.Size(1270,470)
    $pnl.AutoScroll = $true
    $pnl.BackColor = 'Transparent'
    $tSet.Controls.Add($pnl)
    $fields = New-Object System.Collections.ArrayList
    $sy = @{ y = 6 }

    $addRow = {
        param($k,$kind)
        $y = $sy.y
        $fd = @{ key = $k; kind = $kind; keybox = $null; box = $null; removed = $false }
        if($kind -eq 'new'){
            [void](& $mkLabel $pnl 'New index:' 6 ($y + 3) 90 20)
            $kb = New-Object System.Windows.Forms.TextBox
            $kb.Location = New-Object System.Drawing.Point(100,$y)
            $kb.Size = New-Object System.Drawing.Size(70,22)
            $kb.MaxLength = 3
            $kb.Font = $mono
            $pnl.Controls.Add($kb)
            $fd.keybox = $kb
            $note = '3 lower-case letters/digits, then the value'
        }
        else{
            $lt = if($desc[$k]){ "$($desc[$k][0]) ($k)" }else{ "Custom ($k)" }
            [void](& $mkLabel $pnl $lt 6 ($y + 3) 175 20)
            $note = if($desc[$k]){ $desc[$k][1] }else{ 'Custom configuration value (for your diamonds)' }
        }
        $tb = New-Object System.Windows.Forms.TextBox
        $tb.Location = New-Object System.Drawing.Point(185,$y)
        $tb.Size = New-Object System.Drawing.Size(560,22)
        $tb.Font = $mono
        if($kind -ne 'new'){ $tb.Text = "$($cur[$k])" }
        $pnl.Controls.Add($tb)
        $fd.box = $tb
        $nx = 755
        if($kind -eq 'new' -or -not $desc[$k]){
            ## custom settings can be removed (a new row's button just drops it)
            $rb = New-Object System.Windows.Forms.Button
            $rb.Text = 'Remove'
            $rb.Location = New-Object System.Drawing.Point(755,($y - 1))
            $rb.Size = New-Object System.Drawing.Size(75,24)
            $rb.ForeColor = 'YELLOW'
            $rb.BackColor = 'MAROON'
            $rb.Tag = $fd
            $rb.Add_Click({
                param($s,$e)
                $d = $s.Tag
                $d.removed = -not $d.removed
                $d.box.Enabled = -not $d.removed
                if($d.keybox){ $d.keybox.Enabled = -not $d.removed }
                $s.Text = $(if($d.removed){ 'Undo' }else{ 'Remove' })
            })
            $pnl.Controls.Add($rb)
            $nx = 840
        }
        [void](& $mkLabel $pnl $note $nx ($y + 1) (1235 - $nx) 28 'SILVER' $small)
        [void]$fields.Add($fd)
        $sy.y = $y + 32
        $tb
    }
    foreach($k in $main){ [void](& $addRow $k 'text') }
    $cb = New-Object System.Windows.Forms.CheckBox
    $cb.Location = New-Object System.Drawing.Point(185,$sy.y)
    $cb.Size = New-Object System.Drawing.Size(560,24)
    $cb.ForeColor = 'YELLOW'
    $cb.BackColor = $shade
    $cb.Text = "Restrict full debugging access with the $a1_"
    $cb.Checked = $dbg
    $pnl.Controls.Add($cb)
    [void](& $mkLabel $pnl 'Debugging (dbg)' 6 ($sy.y + 3) 175 20)
    [void]$fields.Add(@{ key = 'dbg'; kind = 'check'; box = $cb })
    $sy.y += 32
    $cs = New-Object System.Windows.Forms.CheckBox
    $cs.Location = New-Object System.Drawing.Point(185,$sy.y)
    $cs.Size = New-Object System.Drawing.Size(560,24)
    $cs.ForeColor = 'YELLOW'
    $cs.BackColor = $shade
    $cs.Text = 'Refuse unapproved python diamonds that can reach protected functions'
    $cs.Checked = $strict
    $pnl.Controls.Add($cs)
    [void](& $mkLabel $pnl 'Strict python (str)' 6 ($sy.y + 3) 175 20)
    [void](& $mkLabel $pnl 'Uncheck on a single-user/home network to only log them' 755 ($sy.y + 4) 480 16 'SILVER' $small)
    [void]$fields.Add(@{ key = 'str'; kind = 'check'; box = $cs })
    $sy.y += 36
    foreach($k in @($cur.Keys)){ if($k -notIn $main){ [void](& $addRow $k 'text') } }

    $bNew = & $mkButton $tSet 'Add setting' 6 524 130
    $bNew.Add_Click({
        $pnl.AutoScrollPosition = New-Object System.Drawing.Point(0,0)    ## (rows are placed from the top)
        $tb = & $addRow '' 'new'
        & $zoomApply                            ## (the new row at the current text size)
        $fields[$fields.Count - 1].keybox.Focus()
        $pnl.ScrollControlIntoView($tb)
    })

    ##############  Security tab  ##############
    $sec = @{}
    [void](& $mkLabel $tSec "Admin $p1_" 6 8 600 22 'YELLOW' $big)
    [void](& $mkLabel $tSec $(if($setup){ "Needed to open this form later, and to restore a computer's access to the config. Keep it somewhere safe." }
        else{ "Leave both boxes empty to keep the current $p1_." }) 6 34 1260 18 'SILVER' $small)
    [void](& $mkLabel $tSec $(if($setup){ "Admin $p1_" }else{ "New admin $p1_" }) 6 63 200 20)
    $sec.ap1 = & $mkBox $tSec 210 60 300 $true
    [void](& $mkLabel $tSec 'Confirm' 6 95 200 20)
    $sec.ap2 = & $mkBox $tSec 210 92 300 $true
    $sec.ast = & $mkLabel $tSec '' 525 63 740 50 'ORANGE' $note9

    $y = 150
    [void](& $mkLabel $tSec 'Team passphrase' 6 $y 600 22 'YELLOW' $big)
    [void](& $mkLabel $tSec ("Protected keys (kawamori) are created with a team key, so analysts never choose a passphrase themselves. The team passphrase is only`n" +
        "needed to enroll local/non-AD accounts and to recover keys: 12+ characters, different from the $a1_.") 6 ($y + 26) 1260 32 'SILVER' $small)
    $y += 66
    if($hasTeam){
        foreach($rd in @(
            @('rbKeep','Keep the current team key and passphrase'),
            @('rbChg','Change the team passphrase (same key: existing keys keep working)'),
            @('rbNew','Create a NEW team key (forgotten passphrase, or someone who knew it has left; run "kawamori all -rewrap" after MACROSS restarts)'))){
            $rb = New-Object System.Windows.Forms.RadioButton
            $rb.Location = New-Object System.Drawing.Point(6,$y)
            $rb.Size = New-Object System.Drawing.Size(1260,24)
            $rb.ForeColor = 'YELLOW'
            $rb.BackColor = $shade
            $rb.Text = $rd[1]
            $tSec.Controls.Add($rb)
            $sec[$rd[0]] = $rb
            $y += 26
        }
        $sec.rbKeep.Checked = $true
        $y += 10
        [void](& $mkLabel $tSec 'Current passphrase' 6 ($y + 3) 200 20)
        $sec.tpc = & $mkBox $tSec 210 $y 300 $true
        $y += 32
    }
    elseif(-not $setup){
        [void](& $mkLabel $tSec "No team key has been set up yet, so protected keys can't be created. Leave these empty to skip it for now." 6 $y 1260 18 'ORANGE' $small)
        $y += 26
    }
    [void](& $mkLabel $tSec $(if($hasTeam){ 'New passphrase' }else{ 'Team passphrase' }) 6 ($y + 3) 200 20)
    $sec.tp1 = & $mkBox $tSec 210 $y 300 $true
    [void](& $mkLabel $tSec 'Confirm passphrase' 6 ($y + 35) 200 20)
    $sec.tp2 = & $mkBox $tSec 210 ($y + 32) 300 $true
    $sec.tst = & $mkLabel $tSec '' 525 ($y + 3) 740 50 'ORANGE' $note9

    ## 'keep' (no change / skipped), 'change' (same key, new passphrase) or 'new' (new team key)
    $teamMode = {
        if($sec.rbChg -and $sec.rbChg.Checked){ 'change' }
        elseif($sec.rbNew -and $sec.rbNew.Checked){ 'new' }
        elseif($sec.rbKeep){ 'keep' }
        elseif($setup -or "$($sec.tp1.Text)$($sec.tp2.Text)"){ 'new' }
        else{ 'keep' }
    }
    ## @(ok, message)
    $chkAdmin = {
        $a = "$($sec.ap1.Text)"; $b = "$($sec.ap2.Text)"
        if(-not $setup -and -not $a -and -not $b){ Return @($true,"The current $p1_ is kept.") }
        if(-not $a){ Return @($false,"Enter the $a1_.") }
        if($a -cne $b){ Return @($false,'Type it again in "Confirm".') }
        Return @($true,'OK. Keep it somewhere safe.')
    }
    $chkTeam = {
        $m = & $teamMode
        if($m -eq 'keep'){
            Return @($true,$(if($hasTeam){ 'The team key is not changed.' }else{ "Skipped: keys can't be created until a team passphrase is set." }))
        }
        $p = "$($sec.tp1.Text)"
        $adm = $(if($sec.ap1.Text){ "$($sec.ap1.Text)" }else{ "$($in.adminpw)" })
        if($m -eq 'change' -and -not $sec.tpc.Text){ Return @($false,'Enter the current team passphrase.') }
        if($p.Length -lt 12){ Return @($false,"12+ characters ($($p.Length) so far).") }
        if($adm -and $p -ceq $adm){ Return @($false,"Must be different from the $a1_.") }
        if($p -cne $sec.tp2.Text){ Return @($false,'Type it again in "Confirm passphrase".') }
        Return @($true,'OK. Keep it somewhere safe.')
    }
    $showSec = {
        $m = & $teamMode
        if($sec.tpc){ $sec.tpc.Enabled = ($m -eq 'change') }
        if($sec.rbKeep){ $sec.tp1.Enabled = ($m -ne 'keep'); $sec.tp2.Enabled = ($m -ne 'keep') }
        $a = & $chkAdmin
        $sec.ast.Text = $a[1]; $sec.ast.ForeColor = $(if($a[0]){ 'LIGHTGREEN' }else{ 'ORANGE' })
        $t = & $chkTeam
        $sec.tst.Text = $t[1]; $sec.tst.ForeColor = $(if($t[0]){ 'LIGHTGREEN' }else{ 'ORANGE' })
    }
    foreach($bx in @($sec.ap1,$sec.ap2,$sec.tpc,$sec.tp1,$sec.tp2)){ if($bx){ $bx.Add_TextChanged($showSec) } }
    foreach($rb in @($sec.rbKeep,$sec.rbChg,$sec.rbNew)){ if($rb){ $rb.Add_CheckedChanged($showSec) } }
    & $showSec

    ##############  Access tab  ##############
    $cbU = New-Object System.Windows.Forms.CheckBox
    $cbU.Location = New-Object System.Drawing.Point(6,6)
    $cbU.Size = New-Object System.Drawing.Size(1260,24)
    $cbU.ForeColor = 'YELLOW'
    $cbU.BackColor = $shade
    $cbU.Text = 'Turn on access control: only the users in these tiers can run MACROSS'
    $cbU.Checked = [bool]$in.uac
    $tAcc.Controls.Add($cbU)
    [void](& $mkLabel $tAcc ("Each tier is one list: GPO members, other domain accounts and local accounts together. To use a GPO, enter its name and click 'Look up'.`n" +
        "Blue = added by hand: kept in the tier even when not in the GPO. Orange = in the tier, but no longer in the GPO (starts unchecked).`n" +
        "Green = new in the GPO since the last save (starts unchecked). Only checked names are saved in the tier.") 6 34 1270 48 'SILVER' $small)
    $tt = New-Object System.Windows.Forms.TabControl
    $tt.Location = New-Object System.Drawing.Point(6,88)
    $tt.Size = New-Object System.Drawing.Size(1270,476)
    $tAcc.Controls.Add($tt)

    ## Source of a name in a tier list: label, color, note
    $srcInfo = @{
        gpo    = @('GPO','WHITE','')
        new    = @('new in GPO','LIGHTGREEN','Not in this tier yet')
        manual = @('added by hand','LIGHTSKYBLUE','')
        left   = @('not in GPO','ORANGE','In this tier, but no longer in the GPO')
    }
    $setSrc = {
        param($it,[string]$src)
        $it.Tag = $src
        $it.SubItems[1].Text = $srcInfo[$src][0]
        $it.SubItems[2].Text = $srcInfo[$src][2]
        $it.ForeColor = $srcInfo[$src][1]
    }
    $addItem = {
        param($lv,[string]$name,[string]$src,[bool]$on)
        $it = New-Object System.Windows.Forms.ListViewItem($name)
        [void]$it.SubItems.Add('')
        [void]$it.SubItems.Add('')
        & $setSrc $it $src
        $it.Checked = $on
        [void]$lv.Items.Add($it)
    }
    $acc = @{}
    $setCount = {
        param($k)
        $t = $acc[$k]
        $t.page.Text = "$(confTierLabel_ $k) ($($t.lv.CheckedItems.Count))"
    }
    $setNote = {
        param($t,$text,$color='SILVER')
        $t.note.Text = $text; $t.note.ForeColor = $color
    }
    ## Fill a tier's list from a GPO lookup. Names added by hand keep their state; current members
    ## still in the GPO stay checked; members who left the GPO and new GPO members start unchecked.
    ## A GPO that's new for the tier (or changed) starts with all its members checked.
    $rebuild = {
        param($t,$mem,[string]$gn)
        $fresh = ($gn -ne $t.saved)
        $man = [ordered]@{}
        foreach($it in @($t.lv.Items)){ if($it.Tag -eq 'manual'){ $man[$it.Text.ToLower()] = @($it.Text,$it.Checked) } }
        $was = @{}; foreach($nm in $t.names){ $was[$nm.ToLower()] = $true }
        $inG = @{}; foreach($m in $mem){ $inG["$m".ToLower()] = $true }
        $st.bulk = $true
        $t.lv.BeginUpdate()
        try{
            $t.lv.Items.Clear()
            foreach($m in @($mem | Sort)){
                $lk = "$m".ToLower()
                if($man.Contains($lk)){ & $addItem $t.lv $man[$lk][0] 'manual' $man[$lk][1] }
                elseif($fresh -or $was.ContainsKey($lk)){ & $addItem $t.lv "$m" 'gpo' $true }
                else{ & $addItem $t.lv "$m" 'new' $false }
            }
            foreach($lk in @($man.Keys)){ if(-not $inG.ContainsKey($lk)){ & $addItem $t.lv $man[$lk][0] 'manual' $man[$lk][1] } }
            foreach($nm in @($t.names | Sort)){
                $lk = $nm.ToLower()
                if(-not $inG.ContainsKey($lk) -and -not $man.Contains($lk)){ & $addItem $t.lv $nm 'left' $false }
            }
        }
        finally{ $t.lv.EndUpdate(); $st.bulk = $false }
        & $setCount $t.key
    }
    $lookup = {
        param($s,$e)
        $t = $acc[$s.Tag]
        $gn = "$($t.gpo.Text)".Trim()
        if(-not $gn){ & $setNote $t 'Enter a GPO name first.' 'ORANGE'; Return }
        if(-not (Get-Command Get-ADGroupMember -ErrorAction SilentlyContinue)){
            & $setNote $t 'GPO lookups need the RSAT ActiveDirectory module, which is not installed on this computer. You can still add names by hand.' 'ORANGE'
            Return
        }
        & $setNote $t "Looking up $gn..."
        $t.note.Refresh()
        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        try{ $mem = @(findUsers $gn | ?{ $_ }) }finally{ $f.Cursor = [System.Windows.Forms.Cursors]::Default }
        if(-not $mem.Count){ & $setNote $t "No users found in `"$gn`" (check the name; the console shows any error). Nothing was changed." 'ORANGE'; Return }
        & $rebuild $t $mem $gn
        $t.looked = $gn
        $nn = @($t.lv.Items | ?{ $_.Tag -eq 'new' }).Count
        $nl = @($t.lv.Items | ?{ $_.Tag -eq 'left' }).Count
        & $setNote $t "$($mem.Count) users in `"$gn`". New in the GPO: $nn. No longer in the GPO: $nl." 'LIGHTGREEN'
    }
    $setAll = {
        param($s,[bool]$on)
        $t = $acc[$s.Tag]
        $st.bulk = $true
        $t.lv.BeginUpdate()
        try{ foreach($it in @($t.lv.Items)){ $it.Checked = $on } }
        finally{ $t.lv.EndUpdate(); $st.bulk = $false }
        & $setCount $t.key
    }
    ## Names typed in the add box (commas or new lines between them). A name already in the list is
    ## marked as added by hand, so it's kept even if it leaves the GPO.
    $addNames = {
        param($s,$e)
        $t = $acc[$s.Tag]
        $bad = New-Object System.Collections.ArrayList
        $n = 0
        foreach($x in @("$($t.add.Text)" -split '[,;\r\n]+')){
            $nm = ("$x".Trim() -replace '^.*\\').Trim()       ## MACROSS matches bare account names
            if(-not $nm){ Continue }
            if($nm -eq 'none' -or $nm -match '[/\[\]:;|=,+*?<>@"]'){ [void]$bad.Add($nm); Continue }
            $it = @($t.lv.Items | ?{ $_.Text -eq $nm }) | Select -First 1
            if($it){ & $setSrc $it 'manual'; $it.Checked = $true }
            else{ & $addItem $t.lv $nm 'manual' $true }
            $n++
        }
        $t.add.Text = ''
        & $setCount $t.key
        if($bad.Count){ & $setNote $t "Not added (not a valid account name): $($bad -join ', ')" 'ORANGE' }
        elseif($n){ & $setNote $t "Added by hand: $n name(s)." 'LIGHTGREEN' }
    }

    foreach($k in (confTierKeys_)){
        $pg = & $mkPage $tt (confTierLabel_ $k)
        $t = @{ key = $k; page = $pg; saved = "$($in.gpo[$k])"; looked = "$($in.gpo[$k])"; names = @($in.tiers[$k]) }
        [void](& $mkLabel $pg 'GPO:' 6 11 45 20)
        $t.gpo = & $mkBox $pg 55 8 380
        $t.gpo.Text = $t.saved
        $b = & $mkButton $pg 'Look up' 445 5 110
        $b.Tag = $k
        $b.Add_Click($lookup)
        $t.note = & $mkLabel $pg '' 565 4 690 36 'SILVER' $small

        $lv = New-Object System.Windows.Forms.ListView
        $lv.Location = New-Object System.Drawing.Point(6,42)
        $lv.Size = New-Object System.Drawing.Size(1250,318)
        $lv.View = 'Details'
        $lv.CheckBoxes = $true
        $lv.FullRowSelect = $true
        $lv.HideSelection = $false
        $lv.BackColor = 'BLACK'
        $lv.ForeColor = 'WHITE'
        $lv.Font = $mono
        [void]$lv.Columns.Add('Name',320)
        [void]$lv.Columns.Add('Source',160)
        [void]$lv.Columns.Add('Note',740)
        $lv.Tag = $k
        $pg.Controls.Add($lv)
        $t.lv = $lv

        $b = & $mkButton $pg 'Check all' 6 368 110
        $b.Tag = $k
        $b.Add_Click({ param($s,$e) & $setAll $s $true })
        $b = & $mkButton $pg 'Uncheck all' 122 368 110
        $b.Tag = $k
        $b.Add_Click({ param($s,$e) & $setAll $s $false })
        $t.add = & $mkBox $pg 250 372 420
        $t.add.Tag = $k
        $t.add.Add_KeyDown({ param($s,$e) if($e.KeyCode -eq 'Return'){ $e.SuppressKeyPress = $true; & $addNames $s $e } })
        $b = & $mkButton $pg 'Add user(s)' 680 368 130
        $b.Tag = $k
        $b.Add_Click($addNames)
        [void](& $mkLabel $pg ('Add: separate several names with commas. "DOMAIN\" is removed (MACROSS matches bare account names). Adding a name' +
            "`nthat's already listed marks it as added by hand, so it stays in the tier even if it leaves the GPO.") 6 406 1250 36 'SILVER' $small)

        $acc[$k] = $t
        $mset = @{}
        foreach($x in ("$($in.man[$k])" -split ',')){ if($x.Trim()){ $mset[$x.Trim().ToLower()] = $true } }
        foreach($nm in $t.names){
            & $addItem $lv $nm $(if(-not $t.saved -or $mset.ContainsKey($nm.ToLower())){ 'manual' }else{ 'gpo' }) $true
        }
        if($t.saved){ & $setNote $t "Saved members of `"$($t.saved)`". Click 'Look up' to compare them with the GPO's current members." }
        $lv.Add_ItemChecked({ param($s,$e) if(-not $st.bulk){ & $setCount $s.Tag } })
        & $setCount $k
    }

    ##############  Diamond scripts and Plugins tabs  ##############
    ## Both tabs are an approval grid made by $mkApr. Their event handlers reach their own grid
    ## through the sender (a button's Tag is its grid; a grid's Tag is @{kind; old; tip}), because
    ## a handler only sees this function's variables, not the ones $mkApr had while building.

    ## Status and colors from the row's current values
    $status = {
        param($row)
        $gi = $row.DataGridView.Tag
        $ok = [bool]$row.Cells['ok'].Value
        $a = "$($row.Cells['apr'].Value)".Trim()
        $c = "$($row.Cells['cur'].Value)"
        $py = ($gi.kind -eq 'plugin') -or "$($row.Cells['lang'].Value)" -eq 'python'
        $blocked = $strict -and $py -and "$($row.Cells['prot'].Value)" -eq 'yes'
        if($row.Tag){
            if(-not $c){ $s = 'unreadable'; $fc = 'ORANGE' }
            elseif($ok -and $a -eq $c){ $s = 'approved'; $fc = 'LIGHTGREEN'; $blocked = $false }
            elseif($ok){ $s = 'CHANGED'; $fc = 'ORANGE' }
            else{ $s = 'not approved'; $fc = 'ORANGE' }
            if($blocked){ $fc = 'TOMATO' }
        }
        elseif($ok){ $s = 'no file'; $fc = 'SILVER' }
        else{ $s = 'removed'; $fc = 'GRAY' }
        $row.Cells['status'].Value = $s
        $row.Cells['status'].Style.ForeColor = $fc
        $row.Cells['name'].Style.ForeColor = $fc
    }

    ## $kind = 'diamond' or 'plugin'; $rows from aprScan_/aplScan_; $old = the saved approvals
    $mkApr = {
        param($page,$rows,$old,[string]$kind,[string]$intro)
        $what = $(if($kind -eq 'plugin'){ 'plugin' }else{ 'script' })
        [void](& $mkLabel $page ($(if($setup){ "Every $what already installed is approved; uncheck any you don't want. " }else{ '' }) + $intro +
            "Review the code before approving it (`"View code`"). Approval changes apply as soon as you SAVE.") 6 6 1270 46 'YELLOW' $note9)

        $gd = New-Object System.Windows.Forms.DataGridView
        $gd.Location = New-Object System.Drawing.Point(6,56)
        $gd.Size = New-Object System.Drawing.Size(1270,400)
        $gd.AllowUserToAddRows = $false
        $gd.AllowUserToDeleteRows = $false
        $gd.AllowUserToResizeRows = $false
        $gd.RowHeadersVisible = $false
        $gd.SelectionMode = 'FullRowSelect'
        $gd.MultiSelect = $true
        $gd.BackgroundColor = 'BLACK'
        $gd.GridColor = 'DIMGRAY'
        $gd.BorderStyle = 'None'
        $gd.EnableHeadersVisualStyles = $false
        $gd.ColumnHeadersDefaultCellStyle.BackColor = 'NAVY'
        $gd.ColumnHeadersDefaultCellStyle.ForeColor = 'YELLOW'
        $gd.ColumnHeadersHeightSizeMode = 'AutoSize'
        $gd.DefaultCellStyle.BackColor = 'BLACK'
        $gd.DefaultCellStyle.ForeColor = 'WHITE'
        $gd.DefaultCellStyle.SelectionBackColor = 'DARKSLATEBLUE'
        $gd.DefaultCellStyle.SelectionForeColor = 'WHITE'
        $gd.ShowCellToolTips = $true
        $gd.Tag = @{ kind = $kind; old = $old; tip = $null }
        $page.Controls.Add($gd)

        $ca = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
        $ca.Name = 'ok'; $ca.HeaderText = 'Approve'; $ca.Width = 65; $ca.SortMode = 'NotSortable'
        [void]$gd.Columns.Add($ca)
        $gd.AutoSizeRowsMode = 'AllCells'                ## (rows follow the text size)
        $cols = if($kind -eq 'plugin'){
            @(@('name','Plugin (path in the plugins folder)',230,$false),@('status','Status',100,$true),@('prot','Protected',75,$true),
              @('apr','Approved SHA256',397,$false),@('cur','Current SHA256 (file)',397,$true))
        }
        else{
            @(@('name','Diamond',150,$false),@('lang','Type',80,$true),@('status','Status',100,$true),@('prot','Protected',75,$true),
              @('apr','Approved SHA256',397,$false),@('cur','Current SHA256 (file)',397,$true))
        }
        foreach($c in $cols){
            $col = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
            $col.Name = $c[0]; $col.HeaderText = $c[1]; $col.Width = $c[2]; $col.ReadOnly = $c[3]
            $col.SortMode = 'NotSortable'
            if($c[0] -in @('apr','cur')){ $col.DefaultCellStyle.Font = $small }
            [void]$gd.Columns.Add($col)
        }

        foreach($r in @($rows)){
            $row = $gd.Rows[$gd.Rows.Add()]
            $row.Tag = $r.Path                  ## $null when the file is missing
            $aok = [bool]$r.Approved; $ahash = "$($r.Approved)"
            if($setup -and $r.Path -and $r.SHA256){ $aok = $true; $ahash = "$($r.SHA256)" }    ## (setup approves what's installed)
            $row.Cells['ok'].Value = $aok
            $row.Cells['name'].Value = "$($r.Name)"
            $row.Cells['name'].ReadOnly = [bool]$r.Path
            if($kind -ne 'plugin'){ $row.Cells['lang'].Value = "$($r.Lang)" }
            $row.Cells['prot'].Value = $(if($null -eq $r.Protect){ '' }elseif($r.Protect){ 'yes' }else{ 'no' })
            $row.Cells['prot'].Style.ForeColor = $(if($row.Cells['prot'].Value -eq 'yes'){ 'LIGHTGREEN' }else{ 'TOMATO' })
            if(@($r.Why).Count){ $row.Cells['prot'].ToolTipText = (@($r.Why) -join "`n") }
            $row.Cells['apr'].Value = $ahash
            $row.Cells['cur'].Value = "$($r.SHA256)"
            & $status $row
        }

        $gd.Tag.tip = & $mkLabel $page '' 6 460 1270 48 'SILVER' $small

        ## Checkboxes only report a change once the edit is committed
        $gd.Add_CurrentCellDirtyStateChanged({
            param($s,$e)
            if($s.IsCurrentCellDirty -and $s.CurrentCell -is [System.Windows.Forms.DataGridViewCheckBoxCell]){
                [void]$s.CommitEdit('CurrentCellChange')
            }
        })
        $gd.Add_CellValueChanged({
            param($s,$e)
            if($e.RowIndex -lt 0){ Return }
            $row = $s.Rows[$e.RowIndex]
            ## Approving a file with no approved hash yet approves its current contents
            if($s.Columns[$e.ColumnIndex].Name -eq 'ok' -and [bool]$row.Cells['ok'].Value -and
               -not "$($row.Cells['apr'].Value)".Trim() -and "$($row.Cells['cur'].Value)"){
                $row.Cells['apr'].Value = "$($row.Cells['cur'].Value)"
            }
            & $status $row
        })
        ## Show pyscan's reasons for the selected row
        $gd.Add_SelectionChanged({
            param($s,$e)
            $tip = $s.Tag.tip
            $row = $s.CurrentRow
            if(-not $row){ $tip.Text = ''; Return }
            $why = "$($row.Cells['prot'].ToolTipText)"
            $where = if($row.Tag){ "$($row.Tag)" }elseif($s.Tag.kind -eq 'plugin'){ 'No file in the plugins folder.' }else{ 'No file in the diamonds folder.' }
            if($why){ $tip.Text = "$where`nProtected because: $($why -replace "`n",' | ')" }
            else{ $tip.Text = $where }
        })

        $bUse = & $mkButton $page 'Use current hash' 6 514 150
        $bAdd = & $mkButton $page 'Add entry' 166 514 110
        $bDel = & $mkButton $page 'Remove selected' 286 514 140
        $bView = & $mkButton $page 'View code' 436 514 110
        foreach($b in @($bUse,$bAdd,$bDel,$bView)){ $b.Tag = $gd }

        ## Approve the selected files as they are now
        $bUse.Add_Click({
            param($s,$e)
            foreach($row in @($s.Tag.SelectedRows)){
                $c = "$($row.Cells['cur'].Value)"
                if($row.Tag -and $c){ $row.Cells['apr'].Value = $c; $row.Cells['ok'].Value = $true }
            }
        })
        ## A hand-entered approval (e.g. a file that will be copied in later)
        $bAdd.Add_Click({
            param($s,$e)
            $gx = $s.Tag
            $row = $gx.Rows[$gx.Rows.Add()]
            $row.Tag = $null
            $row.Cells['ok'].Value = $true
            $row.Cells['prot'].Value = ''
            & $status $row
            $gx.ClearSelection()
            $gx.CurrentCell = $row.Cells['name']
            [void]$gx.BeginEdit($true)
        })
        ## Unapprove the selected rows (hand-entered rows that were never saved are dropped)
        $bDel.Add_Click({
            param($s,$e)
            $gx = $s.Tag
            foreach($row in @($gx.SelectedRows)){
                $nm = "$($row.Cells['name'].Value)".Trim()
                if(-not $row.Tag -and -not ($nm -and $gx.Tag.old.Contains($nm))){ $gx.Rows.Remove($row) }
                else{ $row.Cells['ok'].Value = $false }
            }
        })
        $bView.Add_Click({
            param($s,$e)
            $row = $s.Tag.CurrentRow
            if($row -and $row.Tag){ Start-Process notepad.exe -ArgumentList "`"$($row.Tag)`"" }
        })
        Return $gd
    }

    $g = & $mkApr $tDia $rows $old 'diamond' ("Check 'Approve' to allow a script; its approved hash must match the file.`nUnapproved python that can reach protected " +
        $(if($strict){ "functions (Protected = yes, shown in red) is refused at launch; other unapproved scripts run, but are logged.`n" }
          else{ "functions (Protected = yes) would be refused in strict mode, which is OFF (Settings tab): they run, but are logged.`n" }))
    $gp = & $mkApr $tPlg $rowsP $oldP 'plugin' ("Python files in $dyrl_PLUGINS. Diamonds that use a plugin (or runPlugin) check it first. " +
        $(if($strict){ "An unapproved plugin that can reach protected`nfunctions (Protected = yes, shown in red) is refused, and so is the diamond using it; other unapproved plugins run, but are logged.`n" }
          else{ "Unapproved plugins that can reach protected`nfunctions (Protected = yes) would be refused in strict mode, which is OFF (Settings tab): they run, but are logged.`n" }))

    ##############  Save / cancel  ##############
    $bSave = & $mkButton $f 'SAVE' 1050 664 120
    $bCancel = & $mkButton $f 'CANCEL' 1180 664 120
    $bCancel.Add_Click({
        if($setup){
            $q = [System.Windows.Forms.MessageBox]::Show('Cancel the setup? Nothing is saved, and MACROSS will close.',$title,'YesNo','Question')
            if("$q" -ne 'Yes'){ Return }
        }
        $f.Close()
    })
    $bSave.Add_Click({
        [void]$g.EndEdit(); [void]$gp.EndEdit()
        $bad = New-Object System.Collections.ArrayList     ## @(tab page, message)
        $warn = New-Object System.Collections.ArrayList
        $sum = New-Object System.Collections.ArrayList
        $set = @{}; $raw = @{}; $del = New-Object System.Collections.ArrayList

        ## Settings
        foreach($fd in $fields){
            if($fd.kind -eq 'check' -and $fd.key -eq 'str'){
                if($setup -or $fd.box.Checked -ne $strict){
                    $set['str'] = $(if($fd.box.Checked){ '1' }else{ '0' })
                    [void]$sum.Add("strict python checks $(if($fd.box.Checked){ 'on' }else{ 'off' })")
                }
                Continue
            }
            if($fd.kind -eq 'check'){
                if($setup -or $fd.box.Checked -ne $dbg){
                    $d = if($fd.box.Checked){ returnDefault dbg }else{ returnDefault -b }
                    $set['dbg'] = [string]$d[1]; $set['bl0'] = [string]$d[0]
                    [void]$sum.Add("debug restriction $(if($fd.box.Checked){ 'on' }else{ 'off' })")
                }
                Continue
            }
            $k = if($fd.kind -eq 'new'){ "$($fd.keybox.Text)".Trim() }else{ $fd.key }
            if($fd.removed){
                if($fd.kind -ne 'new'){ [void]$del.Add($k); [void]$sum.Add("removed $k") }
                Continue
            }
            $v = "$($fd.box.Text)".Trim()
            if($fd.kind -eq 'new'){
                if(-not $k -and -not $v){ Continue }        ## unused new row
                if($k -cnotMatch '^[a-z0-9]{3}$'){ [void]$bad.Add(@($tSet,"'$k': a setting's index must be 3 lower-case letters or digits")); Continue }
                if($k -in (confFormSkip_) -or $k -in $main -or $cur.Contains($k) -or $set.ContainsKey($k)){ [void]$bad.Add(@($tSet,"'$k' is already used")); Continue }
            }
            if($v -eq 'keep' -and $k -in $main){ $v = [string](returnDefault $k) }
            if($v -eq ''){ [void]$bad.Add(@($tSet,"$k`: enter a value (or `"none`")")); Continue }
            if($k -eq 'fwd' -and $v -ne 'none' -and $v -notMatch '^[\w\.\-]+:\d{1,5}$'){
                [void]$bad.Add(@($tSet,'Log server must be <hostname|ip>:port (e.g. siem.corp.local:514), or "none"')); Continue
            }
            if($setup -or $fd.kind -eq 'new' -or $v -cne "$($cur[$k])"){ $set[$k] = $v; [void]$sum.Add("$k = $v") }
        }

        ## Security
        $a = & $chkAdmin
        if(-not $a[0]){ [void]$bad.Add(@($tSec,$a[1])) }
        $tm = & $teamMode
        $tc = & $chkTeam
        if(-not $tc[0]){ [void]$bad.Add(@($tSec,"Team passphrase: $($tc[1])")) }
        $pw = $null
        if($sec.ap1.Text){ $pw = "$($sec.ap1.Text)"; [void]$sum.Add($(if($setup){ "$a1_ set" }else{ "$a1_ changed" })) }
        if($tm -eq 'change'){ [void]$sum.Add('team passphrase changed (same team key)') }
        elseif($tm -eq 'new'){ [void]$sum.Add($(if($hasTeam){ 'NEW team key (run "kawamori all -rewrap" after MACROSS restarts)' }else{ 'team key created' })) }

        ## Access
        $gpoMap = @{}; $manMap = @{}; $everyone = @{}
        ## names per tier number (user + admin list), before and after: a key grants to its tiers' lists
        $oldT = @{ 1 = @{}; 2 = @{}; 3 = @{} }; $newT = @{ 1 = @{}; 2 = @{}; 3 = @{} }
        foreach($k in (confTierKeys_)){
            $t = $acc[$k]
            $gn = "$($t.gpo.Text)".Trim()
            if($gn -and $gn -ne $t.looked){ [void]$bad.Add(@($tAcc,"$(confTierLabel_ $k): click 'Look up' for the GPO `"$gn`" (or clear the GPO box).")); Continue }
            $on = @($t.lv.Items | ?{ $_.Checked })
            $names = New-Object System.Collections.ArrayList
            $seen = @{}
            foreach($it in $on){
                $lk = $it.Text.ToLower()
                if(-not $seen.ContainsKey($lk)){ $seen[$lk] = $true; $everyone[$lk] = $true; [void]$names.Add($it.Text) }
            }
            if($gn){
                $gpoMap[$k] = $gn
                $manMap[$k] = (@($on | ?{ $_.Tag -eq 'manual' } | %{ $_.Text }) -join ',')
            }
            $val = $(if($names.Count){ $names -join ',' }else{ 'none' })
            $was = @($t.names)
            $wasV = $(if($was.Count){ $was -join ',' }else{ 'none' })
            $tn = [int]$k.Substring(2)
            foreach($nm in $was){ $oldT[$tn][$nm.ToLower()] = $nm }
            foreach($nm in $names){ $newT[$tn][$nm.ToLower()] = $nm }
            if($setup -or $val -cne $wasV){
                $set[$k] = $val
                $plus = @($names | ?{ $_ -notIn $was }).Count
                $minus = @($was | ?{ $_ -notIn $names }).Count
                if(-not $setup -or $names.Count){ [void]$sum.Add("$(confTierLabel_ $k): $($names.Count) name(s)$(if(-not $setup){ " (+$plus, -$minus)" })") }
            }
        }
        $tgpV = confTierText_ $gpoMap
        if($setup -or $tgpV -cne (confTierText_ $in.gpo)){
            $set['tgp'] = $tgpV
            if(-not $setup -or $gpoMap.Count){ [void]$sum.Add("tier GPOs: $(if($gpoMap.Count){ (@(confTierKeys_ | ?{ $gpoMap[$_] } | %{ "$_ = $($gpoMap[$_])" })) -join ', ' }else{ 'none' })") }
        }
        $tmuV = confTierText_ $manMap
        if($setup -or $tmuV -cne (confTierText_ $in.man)){ $set['tmu'] = $tmuV }
        $uacOn = $cbU.Checked
        if($setup -or $uacOn -ne [bool]$in.uac){
            $set['uac'] = $(if($uacOn){ '1' }else{ '0' })
            [void]$sum.Add("access control $(if($uacOn){ 'ON' }else{ 'off' })")
        }
        if($uacOn -and -not $everyone.Count){
            [void]$bad.Add(@($tAcc,'Access control is on, but every tier is empty: nobody could run MACROSS. Add users, or turn access control off.'))
        }
        elseif($uacOn -and -not $everyone.ContainsKey("$env:USERNAME".ToLower())){
            [void]$warn.Add("You ($env:USERNAME) are not in any tier, so you won't be able to run MACROSS after saving.")
        }
        elseif(-not $uacOn -and $everyone.Count -and $setup){
            [void]$warn.Add('Access control is off: the tier lists are saved, but anyone can run MACROSS.')
        }

        ## Approvals (diamonds 'apr', plugins 'apl')
        $news = @{}
        foreach($ap in @(@('diamond',$g,$tDia,$old,'^[\w\.\-]+$',"diamond names can only use letters, numbers, '.', '-' and '_'"),
                         @('plugin',$gp,$tPlg,$oldP,'^[\w\.\-]+(\\[\w\.\-]+)*\.py$',"plugins are .py paths inside the plugins folder (letters, numbers, '.', '-', '_' and '\')"))){
            $new = [ordered]@{}
            foreach($row in $ap[1].Rows){
                if(-not [bool]$row.Cells['ok'].Value){ Continue }
                $n = "$($row.Cells['name'].Value)".Trim()
                $ah = "$($row.Cells['apr'].Value)".Trim()
                if($n -notMatch $ap[4]){ [void]$bad.Add(@($ap[2],"'$n': $($ap[5])")); Continue }
                if($ah -notMatch '^[0-9a-fA-F]{64}$'){ [void]$bad.Add(@($ap[2],"$n`: the approved SHA256 must be 64 hexadecimal characters")); Continue }
                if($new.Contains($n)){ [void]$bad.Add(@($ap[2],"$n is listed more than once")); Continue }
                $new[$n] = $ah.ToUpper()
            }
            if($setup){ [void]$sum.Add("$($new.Count) $(if($ap[0] -eq 'plugin'){ 'python plugin(s)' }else{ 'diamond script(s)' }) approved") }
            else{ foreach($c in (aprDiff_ $ap[3] $new)){ [void]$sum.Add("$c ($($ap[0]))") } }
            $news[$ap[0]] = $new
        }

        if($bad.Count){
            $tabs.SelectedTab = $bad[0][0]
            [void][System.Windows.Forms.MessageBox]::Show((@($bad | %{ "[$($_[0].Text)] $($_[1])" }) -join "`n"),$title,'OK','Warning')
            Return
        }
        if(-not $sum.Count){
            [void][System.Windows.Forms.MessageBox]::Show('There are no changes to save.',$title,'OK','Information')
            Return
        }

        ## The current team passphrase is checked before anything is confirmed
        $priv = $null
        if($tm -eq 'change'){
            $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            $ob = kngUtf8_ "$($sec.tpc.Text)"
            try{ $priv = kngTeamOpen_ $ob $in.tsk }finally{ kngWipe_ $ob; $f.Cursor = [System.Windows.Forms.Cursors]::Default }
            if(-not $priv){
                $tabs.SelectedTab = $tSec
                [void][System.Windows.Forms.MessageBox]::Show('That is not the current team passphrase. Forgot it? Choose "Create a NEW team key".',$title,'OK','Warning')
                Return
            }
        }
        $restart = [bool]($set.Count -or $del.Count -or $pw -or $tm -ne 'keep')
        ## Anyone who loses access to an existing shared key (in its tiers before, not after) means
        ## every key is rotated; moving someone between tiers a key still covers doesn't count
        $lost = [ordered]@{}
        if(-not $setup){
            foreach($kt in @($in.keyTiers)){
                $before = @{}; $after = @{}
                foreach($tn in @($kt)){
                    foreach($x in $oldT[[int]$tn].Keys){ $before[$x] = $oldT[[int]$tn][$x] }
                    foreach($x in $newT[[int]$tn].Keys){ $after[$x] = $true }
                }
                foreach($x in $before.Keys){ if(-not $after.ContainsKey($x)){ $lost[$x] = $before[$x] } }
            }
        }
        $rotate = @($lost.Values | Sort)
        $msg = $(if($setup){ 'Create the MACROSS config with these settings?' }else{ 'Save these changes to the MACROSS config?' }) + "`n`n$($sum -join "`n")"
        if($warn.Count){ $msg += "`n`nWARNING:`n$($warn -join "`n")" }
        if($rotate.Count){
            $msg += ("`n`nKAWAMORI KEYS WILL BE ROTATED. No longer in the tiers of an existing key: $($rotate -join ', ').`n" +
                "$($in.keys) shared key file(s) exist. Right after saving, each one gets a new data key and its access is re-granted " +
                "from the new tier lists; every enrollment is cut off (local/non-AD accounts must enroll again). You need to be able to " +
                'open each key (domain access, an enrollment, or the team passphrase). If any key fails, the rotation stays pending ' +
                'and runs again the next time the config form is opened.')
            if($tm -eq 'new'){ $msg += "`nThe team key is also being replaced, so the keys can't be opened with a team passphrase during this rotation." }
        }
        if(-not $setup -and $restart){ $msg += "`n`nMACROSS will close after saving, to load the new settings." }
        $q = [System.Windows.Forms.MessageBox]::Show($msg,$title,'YesNo',$(if($warn.Count){ 'Warning' }else{ 'Question' }))
        if("$q" -ne 'Yes'){ if($priv){ kngWipe_ $priv }; Return }

        $team = 'none'
        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        try{
            if($tm -ne 'keep'){
                $nb = kngUtf8_ "$($sec.tp1.Text)"
                try{
                    if($tm -eq 'change'){ $raw['tsk'] = kngTeamSeal_ $priv $nb; $team = 'changed' }
                    else{ $tk = kngTeamCreate_ $nb; $raw['tpk'] = $tk.tpk; $raw['tsk'] = $tk.tsk; $team = 'new' }
                }
                finally{ kngWipe_ $nb }
            }
        }
        catch{
            [void][System.Windows.Forms.MessageBox]::Show("The team key could not be updated: $($_.Exception.Message)",$title,'OK','Error')
            Return
        }
        finally{ if($priv){ kngWipe_ $priv }; $f.Cursor = [System.Windows.Forms.Cursors]::Default }

        $st.result = @{ set = $set; raw = $raw; del = @($del); apr = $news.diamond; apl = $news.plugin; pw = $pw; team = $team; restart = $restart; summary = @($sum); rotate = $rotate }
        $f.Close()
    })

    ##############  Text size  ##############
    ## Each control's 100% font and bounds (and list/grid column widths) are kept in $zb the first
    ## time $zoomApply sees it; every size is then set from those, so nothing drifts. Controls added
    ## later (Add setting) are picked up by the next $zoomApply. Sizes that don't fit the screen are skipped.
    [void](& $mkLabel $f 'Text size:' 10 670 75 20 'YELLOW')
    $bZm = & $mkButton $f '-' 90 664 40
    $bZp = & $mkButton $f '+' 135 664 40
    $zLbl = & $mkLabel $f '' 182 670 60 20 'SILVER'
    $zb = @{}
    $zm = @{ k = 1.0; w = $f.ClientSize.Width; h = $f.ClientSize.Height; steps = @(0.8,0.9,1.0,1.1,1.25,1.4,1.5,1.75,2.0) }
    $wa = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
    $zm.max = [math]::Min(($wa.Width - ($f.Width - $zm.w)) / $zm.w, ($wa.Height - ($f.Height - $zm.h)) / $zm.h)
    $zm.ok = @($zm.steps | ?{ $_ -le $zm.max + 0.001 })
    if(-not $zm.ok.Count){ $zm.ok = @($zm.steps[0]) }
    ## Painting cost (it matters on VDIs): the background picture is stretched once per size into a
    ## cached bitmap ($bgFit) instead of on every paint (every shaded label repaints the background
    ## behind it), the tabs are hidden while sizes change (one redraw instead of one per control),
    ## the form and pages are double-buffered, and fonts are reused ($fontK). Without these a size
    ## step took several seconds.
    $fonts = @{}
    $fontK = {
        param($bf,[double]$k)
        $key = "$($bf.FontFamily.Name)|$([math]::Round($bf.Size * $k,2))|$($bf.Style)"
        if(-not $fonts.ContainsKey($key)){ $fonts[$key] = New-Object System.Drawing.Font($bf.FontFamily,[single]($bf.Size * $k),$bf.Style) }
        $fonts[$key]
    }
    $bgCache = @{}
    $bgFit = {
        param($ctl)
        if(-not $img.background){ Return }
        $sz = $ctl.ClientSize
        if($sz.Width -lt 1 -or $sz.Height -lt 1){ Return }
        $key = "$($sz.Width)x$($sz.Height)"
        if(-not $bgCache.ContainsKey($key)){
            $bm = New-Object System.Drawing.Bitmap($sz.Width,$sz.Height)
            $gr = [System.Drawing.Graphics]::FromImage($bm)
            try{ $gr.InterpolationMode = 'HighQualityBicubic'; $gr.DrawImage($img.background,0,0,$sz.Width,$sz.Height) }
            finally{ $gr.Dispose() }
            $bgCache[$key] = $bm
        }
        if(-not [object]::ReferenceEquals($ctl.BackgroundImage,$bgCache[$key])){
            $ctl.BackgroundImageLayout = 'None'
            $ctl.BackgroundImage = $bgCache[$key]
        }
    }
    $pages = @(@($tabs.TabPages) + @($tt.TabPages))
    $dbp = [System.Windows.Forms.Control].GetProperty('DoubleBuffered',[System.Reflection.BindingFlags]'NonPublic,Instance')
    foreach($c in (@($f,$pnl) + $pages)){ try{ $dbp.SetValue($c,$true,$null) }catch{} }
    $bgAll = { foreach($c in (@($f) + $pages)){ & $bgFit $c } }

    $zoomApply = {
        $k = $zm.k
        $resize = ($k -ne $zm.shown)
        $foc = $f.ActiveControl
        $pnl.AutoScrollPosition = New-Object System.Drawing.Point(0,0)      ## (positions are from the top)
        if($resize){ $tabs.Visible = $false }
        $f.SuspendLayout()
        try{
            ## parents before children (a child's inherited font is its parent's); the insides of
            ## lists/grids and the tab pages are sized by their parents
            $todo = New-Object System.Collections.Stack
            $todo.Push($f)
            while($todo.Count){
                $c = $todo.Pop()
                if(-not $zb.ContainsKey($c)){
                    $bf = $c.Font
                    if($c.Parent -and $zb.ContainsKey($c.Parent) -and $c.Font.Equals($c.Parent.Font)){ $bf = $zb[$c.Parent][0] }
                    $zb[$c] = @($bf,$c.Bounds)
                }
                $zc = $zb[$c]
                $c.Font = & $fontK $zc[0] $k
                if($c -isNot [System.Windows.Forms.Form] -and $c -isNot [System.Windows.Forms.TabPage]){
                    $r = $zc[1]
                    $c.Bounds = New-Object System.Drawing.Rectangle([int]($r.X * $k),[int]($r.Y * $k),[int]($r.Width * $k),[int]($r.Height * $k))
                }
                if($c -is [System.Windows.Forms.ListView] -or $c -is [System.Windows.Forms.DataGridView]){
                    foreach($col in $c.Columns){
                        if(-not $zb.ContainsKey($col)){
                            $zb[$col] = @($col.Width,$(if($col -is [System.Windows.Forms.DataGridViewColumn]){ $col.DefaultCellStyle.Font }else{ $null }))
                        }
                        $col.Width = [int]($zb[$col][0] * $k)
                        if($zb[$col][1]){ $col.DefaultCellStyle.Font = & $fontK $zb[$col][1] $k }
                    }
                    Continue
                }
                foreach($x in $c.Controls){ $todo.Push($x) }
            }
            foreach($gx in @($g,$gp)){
                ## a whole SHA256 in the hash columns (text width doesn't scale exactly with the size)
                $hw = [System.Windows.Forms.TextRenderer]::MeasureText(('0' * 64),$gx.Columns['cur'].DefaultCellStyle.Font).Width + 12
                foreach($hc in @('apr','cur')){ if($gx.Columns[$hc].Width -lt $hw){ $gx.Columns[$hc].Width = $hw } }
                ## ...taking the room from the Diamond/Plugin column (down to 90 x size), so there's no side scrolling
                $over = 0; foreach($gc in $gx.Columns){ $over += $gc.Width }
                $over -= $gx.ClientSize.Width - [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth - 2
                if($over -gt 0){ $gx.Columns['name'].Width = [math]::Max([int](90 * $k),$gx.Columns['name'].Width - $over) }
            }
            $f.ClientSize = New-Object System.Drawing.Size([int]($zm.w * $k),[int]($zm.h * $k))
        }
        finally{
            $f.ResumeLayout()
            if($resize){
                $tabs.Visible = $true
                & $bgAll
                if($foc -and $foc.CanFocus){ [void]$foc.Focus() }
            }
            $zm.shown = $k
        }
        $zLbl.Text = "$([int][math]::Round($k * 100))%"
        $bZm.Enabled = [bool](@($zm.ok | ?{ $_ -lt $k - 0.001 }).Count)
        $bZp.Enabled = [bool](@($zm.ok | ?{ $_ -gt $k + 0.001 }).Count)
    }
    ## Next size up (+1) or down (-1), or 100% (0); re-centered on the screen and remembered
    $zoomStep = {
        param([int]$dir)
        if($dir -gt 0){ $n = @($zm.ok | ?{ $_ -gt $zm.k + 0.001 })[0] }
        elseif($dir -lt 0){ $n = @($zm.ok | ?{ $_ -lt $zm.k - 0.001 })[-1] }
        else{ $n = @($zm.ok | ?{ $_ -le 1.0 })[-1]; if(-not $n){ $n = $zm.ok[0] } }
        if(-not $n -or $n -eq $zm.k){ Return }
        $zm.k = $n
        & $zoomApply
        $f.Location = New-Object System.Drawing.Point([int]($wa.X + [math]::Max(0,($wa.Width - $f.Width) / 2)),[int]($wa.Y + [math]::Max(0,($wa.Height - $f.Height) / 2)))
        confZoomSave_ $n
    }
    $bZm.Add_Click({ & $zoomStep -1 })
    $bZp.Add_Click({ & $zoomStep 1 })
    $f.KeyPreview = $true
    $f.Add_KeyDown({
        param($s,$e)
        if(-not $e.Control){ Return }
        $kc = "$($e.KeyCode)"
        if($kc -in 'Oemplus','Add'){ & $zoomStep 1; $e.SuppressKeyPress = $true }
        elseif($kc -in 'OemMinus','Subtract'){ & $zoomStep -1; $e.SuppressKeyPress = $true }
        elseif($kc -in 'D0','NumPad0'){ & $zoomStep 0; $e.SuppressKeyPress = $true }
    })
    ## Start at the remembered size (or the largest that fits this screen)
    $want = confZoomGet_
    $zm.k = @($zm.ok | ?{ $_ -le $want + 0.001 })[-1]
    if(-not $zm.k){ $zm.k = $zm.ok[0] }
    & $zoomApply
    $f.Add_Shown($bgAll)                ## (the pages have their final sizes once the window is up)

    [void]$f.ShowDialog()
    $f.Dispose()
    foreach($i in @(@($img.Values) + @($bgCache.Values) + @($fonts.Values))){ if($i){ $i.Dispose() } }
    Return $st.result
}


################################################################################################
##                                CONFIG PROTECTION v2
##
## macross.conf (and a central copy, if site.ps1 sets one) is stored as:
##     ### MACROSS CONFIG v2 ###
##     { JSON: data = the settings, encrypted once with a random key (AES-256 + HMAC tamper check),
##             slots = copies of that key, each unlockable a different way }
##
##   machine  Windows DPAPI, machine scope: any account on this computer, no AD or profile
##            needed. Always present in a local config (and in the local cache of a central one).
##   domain   DPAPI-NG to the tier groups from site.ps1 plus any domain accounts in the tier
##            lists: tier members can read it from any domain computer (survives VDI rebuilds).
##   pass     the MACROSS admin password (PBKDF2). Always present; used for config changes and
##            for recovery (e.g. after a machine rebuild, the next start asks for it once and
##            adds a new machine slot).
##   signkey  optional: the admin's RSA signing key, locked with the admin password. When
##            site.ps1 has an AdminPubKey, configs without a valid admin signature are refused.
##
## The admin password check is "can it unlock the pass slot" -- no password hash is stored.
##
## Uses the crypto helpers in kawamoriNG.ps1.
################################################################################################

function confHeader_(){ '### MACROSS CONFIG v2 ###' }

## "Last saved" stamp, covered by the admin signature. Plain digits (UTC yyyyMMddHHmmssfffffff)
## on purpose: PowerShell 7's ConvertFrom-Json turns ISO date strings into DateTime objects,
## which would change the signed text when the file is read back.
function confStamp_(){ [DateTime]::UtcNow.ToString('yyyyMMddHHmmssfffffff') }

## Where things live. site.ps1 ($dyrl_SITE) can set a central ConfigPath.
function confPaths_(){
    $local = $dyrl_CONFIG[0]
    $central = $null
    if($Global:dyrl_SITE -and $dyrl_SITE.ConfigPath){ $central = "$($dyrl_SITE.ConfigPath)" }
    [pscustomobject]@{
        local     = $local
        central   = $central
        cache     = "$local.cache"
        overrides = Join-Path (Split-Path $local) 'macross.local.json'
    }
}
function confIsV2_([string]$file){
    try{
        $sr = New-Object IO.StreamReader($file)
        try{ Return ($sr.ReadLine() -eq (confHeader_)) }finally{ $sr.Dispose() }
    }
    catch{ Return $false }
}
function confExists_(){
    $p = confPaths_
    if($p.central){ Return ((Test-Path -PathType Leaf $p.central) -or (Test-Path -PathType Leaf $p.cache) -or (Test-Path -PathType Leaf $p.local)) }
    Return (Test-Path -PathType Leaf $p.local)
}
function confRead_([string]$file){
    $raw = [IO.File]::ReadAllText($file)
    $parts = $raw -split "`r?`n",2
    if($parts[0].Trim() -ne (confHeader_) -or $parts.Count -lt 2){ throw "$file is not a v2 MACROSS config" }
    $o = $parts[1] | ConvertFrom-Json
    $o | Add-Member -NotePropertyName '_file' -NotePropertyValue $file -Force
    Return $o
}
## Copy only the main content of a file (never its alternate data streams)
function confBackup_([string]$file,[string]$tag){
    if(-not (Test-Path -PathType Leaf $file)){ Return $null }
    $b = "$file.$tag-$(Get-Date -Format 'yyMMdd-HHmmss').backup"
    [IO.File]::WriteAllText($b,[IO.File]::ReadAllText($file))
    Return $b
}
## Replace a file completely (deleting it first also removes any alternate data streams)
function confWrite_($obj,[string]$file){
    $dir = Split-Path $file
    if($dir -and -not (Test-Path $dir)){ New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = $obj | Select-Object * -ExcludeProperty '_file' | ConvertTo-Json -Depth 8
    $tmp = "$file.tmp-$PID"
    [IO.File]::WriteAllText($tmp,"$(confHeader_)`n$json`n",[Text.UTF8Encoding]::new($false))
    if(Test-Path -LiteralPath $file){ Remove-Item -LiteralPath $file -Force }
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

## Settings <-> plaintext. Settings are MACROSS' usual 3-letter keys -> base64 values.
function confToBytes_([hashtable]$h){ kngUtf8_ ($h | ConvertTo-Json -Compress) }
function confFromBytes_([byte[]]$b){
    $h = @{}
    ([Text.Encoding]::UTF8.GetString($b) | ConvertFrom-Json).PSObject.Properties | %{ $h[$_.Name] = "$($_.Value)" }
    Return $h
}

## Domain accounts/groups that get a domain slot: site.ps1 tier groups + domain entries in the tier lists
function confPrincipals_([hashtable]$h){
    $names = New-Object System.Collections.ArrayList
    if($Global:dyrl_SITE -and $dyrl_SITE.TierGroups){
        foreach($g in @($dyrl_SITE.TierGroups.Values)){ if("$g".Trim()){ [void]$names.Add("$g".Trim()) } }
    }
    foreach($k in 'tr1','tr2','tr3','ta1','ta2','ta3'){
        if($h[$k]){
            try{ $v = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($h[$k])) }catch{ $v = '' }
            foreach($nm in ($v -split ',')){ $nm = $nm.Trim(); if($nm -and $nm -ne 'none'){ [void]$names.Add($nm) } }
        }
    }
    $seen = @{}
    foreach($nm in $names){
        if($seen.ContainsKey($nm.ToLower())){ Continue }
        $seen[$nm.ToLower()] = $true
        $r = kngResolve_ $nm
        if($r -and $r.kind -eq 'domain'){
            if($seen.ContainsKey($r.sid)){ Continue }     ## same account under another name
            $seen[$r.sid] = $true
            $r
        }
    }
}

function confMachineSlot_($obj,[byte[]]$dek){
    $blob = kngMachineProtect_ $dek (kngUtf8_ (kngAad_ $obj 'machine'))
    [pscustomobject][ordered]@{ type='machine'; host=[Environment]::MachineName; created=(Get-Date -Format 's'); blob=(kngB64_ $blob) }
}

## Seal/open arbitrary bytes with the admin password (used for the signing key)
function confPassSeal_($obj,[byte[]]$bytes,[byte[]]$pw,[string]$part){
    $salt = kngRandom_ 16; $iter = 600000
    $pk = kngPassKey_ $pw $salt $iter
    try{ $box = kngSeal_ $pk $bytes (kngAad_ $obj $part) }finally{ kngWipe_ $pk }
    [pscustomobject][ordered]@{ type=$part; salt=(kngB64_ $salt); iter=$iter; iv=$box.iv; ct=$box.ct; mac=$box.mac }
}
function confPassOpen_($obj,$slot,[byte[]]$pw,[string]$part){
    $pk = kngPassKey_ $pw (kngUnB64_ $slot.salt) ([int]$slot.iter)
    try{ kngOpen_ $pk $slot (kngAad_ $obj $part) }finally{ kngWipe_ $pk }
}

## Admin signature over the encrypted settings (RSA-SHA256)
function confSigBytes_($obj){ kngUtf8_ "MACROSS-CONFIG-v2|$($obj.updated)|$($obj.data.iv)|$($obj.data.ct)|$($obj.data.mac)" }
function confSign_($obj,[string]$privXml){
    $rsa = [Security.Cryptography.RSA]::Create()
    try{
        $rsa.FromXmlString($privXml)
        $s = $rsa.SignData((confSigBytes_ $obj),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
        [pscustomobject][ordered]@{ alg='RSA-SHA256'; value=(kngB64_ $s) }
    }
    finally{ $rsa.Dispose() }
}
## $true if no signature is required, or the signature is valid
function confSigOk_($obj){
    if(-not ($Global:dyrl_SITE -and $dyrl_SITE.AdminPubKey)){ Return $true }
    if(-not $obj.sig -or -not $obj.sig.value){ Return $false }
    $rsa = [Security.Cryptography.RSA]::Create()
    try{
        $rsa.FromXmlString("$($dyrl_SITE.AdminPubKey)")
        Return $rsa.VerifyData((confSigBytes_ $obj),(kngUnB64_ $obj.sig.value),
            [Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    }
    catch{ Return $false }
    finally{ $rsa.Dispose() }
}

## Get the data key. With -password: only the pass slot (this is how the admin password is
## verified). Otherwise: domain slot, then this computer's machine slot, then (with -prompt)
## ask for the admin password. $how is set to domain/machine/pass.
function confUnlock_($obj,[string]$password,[switch]$prompt,[ref]$how,[ref]$why){
    $reasons = New-Object System.Collections.ArrayList
    if($why){ $why.Value = $reasons }
    if($password){
        $pw = kngUtf8_ $password
        try{ $dek = kngTryPass_ $obj $pw }finally{ kngWipe_ $pw }
        if($dek){ if($how){ $how.Value = 'pass' }; ,$dek }
        Return
    }
    ## A slot that opens but whose key fails the tamper check means the file was altered:
    ## report that ($how = 'altered') instead of asking for the admin password.
    $altered = $false
    $all = @($obj.slots)
    foreach($s in (kngMyDomainSlots_ $all)){
        try{
            $dek = kngNGUnprotect_ (kngUnB64_ $s.blob)
            if(kngVerify_ $dek $obj.data (kngAad_ $obj 'data')){ if($how){ $how.Value = 'domain' }; ,$dek; Return }
            $altered = $true
        }
        catch{ [void]$reasons.Add("domain slot: $($_.Exception.Message)") }
    }
    $me = [Environment]::MachineName
    $mine = @($all | ?{ $_.type -eq 'machine' -and "$($_.host)" -eq $me })
    if(-not $mine.Count){
        $others = @($all | ?{ $_.type -eq 'machine' } | %{ "$($_.host)" })
        [void]$reasons.Add("no machine slot for $me (machine slots: $(if($others.Count){ $others -join ', ' }else{ 'none' }); slot types in file: $((@($all | %{ "$($_.type)" }) -join ',')))")
    }
    foreach($s in $mine){
        try{
            $dek = kngMachineUnprotect_ (kngUnB64_ $s.blob) (kngUtf8_ (kngAad_ $obj 'machine'))
            if(kngVerify_ $dek $obj.data (kngAad_ $obj 'data')){ if($how){ $how.Value = 'machine' }; ,$dek; Return }
            $altered = $true
        }
        catch{ [void]$reasons.Add("machine slot for ${me}: $($_.Exception.Message)") }
    }
    if($altered){ if($how){ $how.Value = 'altered' }; Return }
    if(-not $prompt){ Return }
    w "`n This computer can't open the MACROSS config on its own (new or rebuilt computer?)." y
    w "   Config: $($obj._file)" a
    foreach($r in $reasons){ w "   ($r)" a }
    try{ errLog WARN 'MACROSS.config' "Config needed the admin password on $me ($env:USERDOMAIN\$env:USERNAME): $($reasons -join '; ')" }catch{ }
    w " Enter the MACROSS admin password once to restore access (ENTER to cancel)." y
    for($i = 1; $i -le 3; $i++){
        $ss = Read-Host "  Admin password (attempt $i of 3)" -AsSecureString
        $pw = kngUtf8_ ([Net.NetworkCredential]::new('',$ss).Password)
        if($pw.Length -eq 0){ Break }
        try{ $dek = kngTryPass_ $obj $pw }finally{ kngWipe_ $pw }
        if($dek){ if($how){ $how.Value = 'pass' }; ,$dek; Return }
        w ' That password did not unlock the config.' y
    }
}

## Write the settings. New data key every save; slots are rebuilt from the current tier
## groups/lists. $password becomes the admin password (pass slot); $oldpass is only needed
## when the password is being changed and a signing key exists.
function confSave_([hashtable]$h,[string]$password,[string]$oldpass){
    if(-not $password){ throw 'The admin password is required to save the MACROSS config.' }
    $p = confPaths_
    $target = if($p.central){ $p.central }else{ $p.local }
    $existing = $null
    if((Test-Path -PathType Leaf $target) -and (confIsV2_ $target)){ $existing = confRead_ $target }

    $obj = [pscustomobject][ordered]@{
        v=2; id='macross.conf'; created=$(if($existing){ $existing.created }else{ Get-Date -Format 's' })
        updated=(confStamp_); by="$env:USERDOMAIN\$env:USERNAME"
        data=$null; slots=@(); signkey=$null; sig=$null; _file=$target
    }
    $dek = kngRandom_ 32
    $pt = confToBytes_ $h
    $pw = kngUtf8_ $password
    $slots = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    try{
        $obj.data = kngSeal_ $dek $pt (kngAad_ $obj 'data')
        [void]$slots.Add((kngPassSlot_ $obj $dek $pw))

        $dom = @(confPrincipals_ $h)
        if($dom.Count){
            ## one slot per account/group; see kngDomainSlots_
            $ds = kngDomainSlots_ $dom $dek
            foreach($s in $ds.slots){ [void]$slots.Add($s) }
            foreach($f in $ds.failed){ [void]$notes.Add("No domain slot for $($f.name): $($f.why)") }
        }
        if(-not $p.central){
            try{ [void]$slots.Add((confMachineSlot_ $obj $dek)) }
            catch{ [void]$notes.Add("No machine slot: $($_.Exception.Message)") }
        }
        $obj.slots = @($slots)

        ## Admin signature (keep the existing signing key, re-locked with the current password)
        if($existing -and $existing.signkey){
            $old = if($oldpass){ kngUtf8_ $oldpass }else{ kngUtf8_ $password }
            try{ $priv = confPassOpen_ $existing $existing.signkey $old 'signkey' }
            catch{ throw 'The admin password did not unlock the config signing key; nothing was saved.' }
            finally{ kngWipe_ $old }
            try{
                $obj.signkey = confPassSeal_ $obj $priv $pw 'signkey'
                $obj.sig = confSign_ $obj ([Text.Encoding]::UTF8.GetString($priv))
            }
            finally{ kngWipe_ $priv }
        }
        elseif($Global:dyrl_SITE -and $dyrl_SITE.AdminPubKey){
            throw 'site.ps1 requires signed configs, but this config has no signing key. Remove AdminPubKey from site.ps1, save, then run confSigningKey.'
        }

        $bk = confBackup_ $target 'prev'
        confWrite_ $obj $target
        if($p.central){ confCache_ $obj $dek }
    }
    finally{ kngWipe_ $dek; kngWipe_ $pt; kngWipe_ $pw }
    foreach($n in $notes){ w " $n" y }
    if(-not $p.central -and -not @($obj.slots | ?{ $_.type -eq 'machine' }).Count){
        ## Without a machine slot this computer will ask for the admin password at every start
        w "`n WARNING: this computer could not be given its own access to the config (see above)." r
        w ' MACROSS will ask for the admin password at startup until that is fixed.' r
        try{ errLog ERROR 'MACROSS.config' "No machine slot created on $([Environment]::MachineName): $($notes -join '; ')" }catch{ }
        w ' Hit ENTER to continue.' g; Read-Host | Out-Null
    }
    if($bk){ w " Previous config saved as $bk" g }
    errLog INFO 'MACROSS.config' "Config saved to $target by $env:USERDOMAIN\$env:USERNAME (slots: $((@($obj.slots) | %{ $_.type }) -join ','); signed: $([bool]$obj.sig))"
}

## Local cached copy of the central config, with a machine slot for this computer
function confCache_($central,[byte[]]$dek){
    $p = confPaths_
    try{
        $c = $central | Select-Object * -ExcludeProperty '_file'
        $c.slots = @(@($central.slots | ?{ $_.type -ne 'machine' }) + (confMachineSlot_ $central $dek))
        confWrite_ $c $p.cache
    }
    catch{ w " Could not update the local config cache: $($_.Exception.Message)" y }
}

## Add (or replace) this computer's machine slot after an unlock with the admin password
function confAddMachineSlot_($obj,[byte[]]$dek){
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Stop'     ## surface every failure here
    try{
        $obj.slots = @(@($obj.slots | ?{ -not ($_.type -eq 'machine' -and $_.host -eq [Environment]::MachineName) }) + (confMachineSlot_ $obj $dek))
        confWrite_ $obj $obj._file
        $chk = confRead_ $obj._file
        if(-not @($chk.slots | ?{ $_.type -eq 'machine' -and $_.host -eq [Environment]::MachineName }).Count){
            throw "the file was written but has no machine slot when read back (slot types: $((@($chk.slots) | %{ "$($_.type)" }) -join ','))"
        }
        w ' Access restored for this computer.' g
    }
    catch{
        w "`n Could not save access for this computer: $($_.Exception.Message)" r
        w " (at $($_.InvocationInfo.ScriptName) line $($_.InvocationInfo.ScriptLineNumber))" a
        w ' Run confDiag from the debug menu for details. Hit ENTER to continue.' g
        try{ errLog ERROR 'MACROSS.config' "Machine slot repair failed on $([Environment]::MachineName): $($_.Exception.Message)" }catch{ }
        Read-Host | Out-Null
    }
    finally{ $ErrorActionPreference = $eap }
}

## Machine-specific settings that should not come from a central config (plain JSON, e.g.
## {"cre":"C:\\Tools\\python\\python.exe"}). Access-control keys can't be overridden.
function confOverrides_([hashtable]$h){
    $p = confPaths_
    if(-not (Test-Path -PathType Leaf $p.overrides)){ Return }
    try{
        $o = Get-Content -Raw $p.overrides | ConvertFrom-Json
        foreach($pr in $o.PSObject.Properties){
            if($pr.Name -in @('di1','di2','uac','bl0','dbg','tr1','tr2','tr3','ta1','ta2','ta3','tgp','tmu','tpk','tsk','apr','apl','str','krp')){ Continue }
            $h[$pr.Name] = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($pr.Value)"))
        }
    }
    catch{ w " Ignoring $($p.overrides): $($_.Exception.Message)" y }
}

## Load the settings (used by startUp). With $password, only the admin password slot is tried
## (that is how the config menu verifies the admin password). Returns a hashtable or $null.
## -raw skips this computer's overrides (for code that saves the result back, e.g. confForm_).
function confLoad_([string]$password,[switch]$raw){
    $p = confPaths_
    $src = $null; $file = $null
    if($p.central){
        if(Test-Path -PathType Leaf $p.central){ $src = 'central'; $file = $p.central }
        elseif(Test-Path -PathType Leaf $p.cache){
            $src = 'cache'; $file = $p.cache
            if(-not $Global:dyrl_CONFWARNED){
                w " The central MACROSS config ($($p.central)) can't be reached; using this computer's cached copy." y
                $Global:dyrl_CONFWARNED = $true
            }
        }
        else{ w " The central MACROSS config ($($p.central)) can't be reached and there is no cached copy." r; Return $null }
    }
    else{
        if(-not (Test-Path -PathType Leaf $p.local)){ Return $null }
        $src = 'local'; $file = $p.local
    }

    try{ $obj = confRead_ $file }
    catch{ w " The MACROSS config ($file) is damaged: $($_.Exception.Message)" r; Return $null }
    if(-not (confSigOk_ $obj)){
        w " The MACROSS config ($file) is not signed by the admin key in site.ps1 (changed outside MACROSS?). It will not be used." r
        try{ errLog ERROR 'MACROSS.config' "Rejected ${file}: missing or invalid admin signature" }catch{ }
        Return $null
    }
    $how = $null; $dek = $null
    ## Already unlocked earlier this session (any method)? Reuse that, so MACROSS' frequent reloads
    ## don't ask again. Kept protected with this account's DPAPI and cleared when MACROSS exits.
    if(-not $password -and $Global:dyrl_CONFSESS -and $dyrl_CONFSESS.file -eq $file -and $dyrl_CONFSESS.updated -eq "$($obj.updated)"){
        try{
            $d = kngUserUnprotect_ (kngUnB64_ $dyrl_CONFSESS.blob) (kngUtf8_ "MACROSS-CONFSESS|$file")
            if(kngVerify_ $d $obj.data (kngAad_ $obj 'data')){ $dek = $d; $how = 'session' }
        }
        catch{ }
    }
    if(-not $dek -and $password){ $dek = confUnlock_ $obj $password -how ([ref]$how) }
    if(-not $dek -and -not $password){
        ## 1) the config's own domain/machine slots, without prompting
        $dek = confUnlock_ $obj -how ([ref]$how)
        ## 2) central config this account can't open directly (e.g. local accounts): this computer's
        ##    cached copy has the same data and key until the central config changes, and has a
        ##    machine slot for this computer
        if(-not $dek -and $how -ne 'altered' -and $src -eq 'central' -and (Test-Path -PathType Leaf $p.cache)){
            try{
                $c = confRead_ $p.cache
                if("$($c.updated)" -eq "$($obj.updated)"){
                    $d = confUnlock_ $c
                    if($d -and (kngVerify_ $d $obj.data (kngAad_ $obj 'data'))){ $dek = $d; $how = 'machine' }
                }
                else{ w "`n The central MACROSS config was changed since this computer's cached copy was made." y }
            }
            catch{ }
        }
        ## 3) ask for the admin password (repairs this computer's access afterwards)
        if(-not $dek -and $how -ne 'altered'){ $dek = confUnlock_ $obj -prompt -how ([ref]$how) }
    }
    if(-not $dek){
        if($how -eq 'altered'){
            w " The MACROSS config ($file) appears to have been altered outside MACROSS. It will not be used." r
            w ' Restore it from a backup, or re-save it from the config menu on a computer that can still open it.' r
            try{ errLog ERROR 'MACROSS.config' "POSSIBLE TAMPERING: $file failed its integrity check ($env:USERDOMAIN\$env:USERNAME on $([Environment]::MachineName))" }catch{ }
        }
        elseif(-not $password){ w " The MACROSS config ($file) could not be unlocked." r }
        Return $null
    }
    try{
        $h = confFromBytes_ (kngOpen_ $dek $obj.data (kngAad_ $obj 'data'))
        if($how -eq 'pass' -and -not $password -and $src -ne 'central'){ confAddMachineSlot_ $obj $dek }
        if($how -ne 'session'){
            try{
                $Global:dyrl_CONFSESS = @{ file = $file; updated = "$($obj.updated)"
                    blob = (kngB64_ (kngUserProtect_ $dek (kngUtf8_ "MACROSS-CONFSESS|$file"))) }
            }
            catch{ }
        }
        if($src -eq 'central'){
            ## keep a cached copy for when the share is unreachable (only rewritten when it changes)
            $cached = $null
            if(Test-Path -PathType Leaf $p.cache){ try{ $cached = confRead_ $p.cache }catch{ } }
            if(-not $cached -or $cached.updated -ne $obj.updated -or
               -not @($cached.slots | ?{ $_.type -eq 'machine' -and $_.host -eq [Environment]::MachineName }).Count){
                confCache_ $obj $dek
            }
        }
    }
    finally{ kngWipe_ $dek }
    $Global:dyrl_CONFSRC = "$src ($file)"
    if(-not $raw){ confOverrides_ $h }
    Return $h
}

## Show where the config comes from and how it's protected (no settings are shown)
function confInfo(){   #mp
    <#
    ||shorthelp||
    Show which MACROSS config is in use and how it's protected (never shows settings).
    Usage:
        confInfo

    ||longhelp||
    Lists the local config, the central config and this computer's cached copy (when
    site.ps1 sets a central ConfigPath), which one was loaded this session, any
    macross.local.json overrides, when the config was last saved and by whom, its
    slots (machine slots and their computers, the domain slot's accounts/groups, the
    admin password slot), and whether it's signed.

    Start here when MACROSS asks for the admin password unexpectedly: it shows
    whether this computer has a machine slot, and which file is actually being used.

    ||examples||
    From the debug menu:

        confInfo

    #>
    $p = confPaths_
    w "`n MACROSS CONFIG" c
    w " Local:     $($p.local)$(if(Test-Path $p.local){ if(confIsV2_ $p.local){''}else{' (not a MACROSS config)'} }else{' (none)'})"
    if($p.central){
        w " Central:   $($p.central)$(if(Test-Path $p.central){''}else{' (not reachable)'})"
        w " Cache:     $($p.cache)$(if(Test-Path $p.cache){''}else{' (none)'})"
    }
    if($Global:dyrl_CONFSRC){ w " Loaded from: $dyrl_CONFSRC" g }
    if(Test-Path $p.overrides){ w " Overrides: $($p.overrides)" }
    $f = if($p.central -and (Test-Path $p.central)){ $p.central }elseif($p.central -and (Test-Path $p.cache)){ $p.cache }else{ $p.local }
    if((Test-Path $f) -and (confIsV2_ $f)){
        $o = confRead_ $f
        $when = try{ [DateTime]::ParseExact("$($o.updated)",'yyyyMMddHHmmssfffffff',$null).ToLocalTime().ToString('yyyy-MM-dd HH:mm') }catch{ "$($o.updated)" }
        w " Updated:   $when by $($o.by)"
        $ds = @($o.slots | ?{ $_.type -eq 'domain' })
        if($ds.Count){ w "   domain slots ($($ds.Count)): $(($ds | %{ $_.names }) -join ', ')" }
        foreach($s in @($o.slots)){
            switch($s.type){
                'machine' { w "   machine slot for $($s.host)" }
                'pass'    { w '   admin password slot' }
            }
        }
        $req = [bool]($Global:dyrl_SITE -and $dyrl_SITE.AdminPubKey)
        w " Signed:    $([bool]$o.sig)$(if($req){ "  (required by site.ps1; valid: $(confSigOk_ $o))" })"
    }
    w ''
}

## Create the admin signing key. Prints the public key to put in site.ps1 (as AdminPubKey);
## once it's there (and site.ps1 is re-signed), unsigned or altered configs are refused.
function confSigningKey(){   #mp
    <#
    ||shorthelp||
    Create the admin signing key for the MACROSS config (admin password required).
    Usage:
        confSigningKey

    ||longhelp||
    Creates an RSA signing key, locks its private half with the admin password inside
    the config, signs the config, and prints the public key. Paste that public key
    into site.ps1 as AdminPubKey and re-sign site.ps1. From then on MACROSS refuses
    any config that wasn't saved through MACROSS with the admin password, even by
    someone with write access to the config file or share.

    Every later save from the config menu re-signs the config automatically. Running
    this again replaces the key (asks first), and site.ps1 must then be updated.

    ||examples||
    From the debug menu:

        confSigningKey

    #>
    $p = confPaths_
    $f = if($p.central){ $p.central }else{ $p.local }
    if(-not ((Test-Path $f) -and (confIsV2_ $f))){ w " No readable MACROSS config at $f." y; Return }
    $obj = confRead_ $f
    if($obj.signkey){
        $a = Read-Host ' This config already has a signing key. Replace it? (y/N)'
        if($a -notlike 'y*'){ Return }
    }
    $ss = Read-Host ' Admin password' -AsSecureString
    $password = [Net.NetworkCredential]::new('',$ss).Password
    $dek = confUnlock_ $obj $password
    if(-not $dek){ w ' That password did not unlock the config.' y; Return }
    $rsa = kngRsaNew_ 3072
    try{
        $priv = kngUtf8_ $rsa.ToXmlString($true)
        $pub = $rsa.ToXmlString($false)
        $pw = kngUtf8_ $password
        $obj.updated = (confStamp_)
        $obj | Add-Member -NotePropertyName signkey -NotePropertyValue (confPassSeal_ $obj $priv $pw 'signkey') -Force
        $obj | Add-Member -NotePropertyName sig -NotePropertyValue (confSign_ $obj ([Text.Encoding]::UTF8.GetString($priv))) -Force
        confWrite_ $obj $f
        if($p.central){ confCache_ $obj $dek }
    }
    finally{ $rsa.Dispose(); kngWipe_ $priv; kngWipe_ $pw; kngWipe_ $dek }
    errLog INFO 'MACROSS.config' "Config signing key created by $env:USERDOMAIN\$env:USERNAME"
    w "`n Signing key created and the config is signed. Put this in site.ps1 as AdminPubKey, then re-sign site.ps1:`n" g
    Write-Host $pub
    w ''
}

## Troubleshooting: run each step of config loading/saving with errors visible. Shows setting
## NAMES only (never values) and never writes to the real config (tests use a temp file).
function confDiag(){   #mp
    <#
    ||shorthelp||
    Troubleshoot config loading/saving: runs each step and shows PASS/FAIL with errors.
    Usage:
        confDiag

    ||longhelp||
    Runs every step MACROSS uses to open and save its config, with error messages
    visible (MACROSS normally hides them), and reports PASS or FAIL for each:

        -the config file is v2 and readable (and which slots it has)
        -the settings are loaded this session, and whether the team key exists
        -this account can write to the config folder
        -the Windows encryption functions load (DPAPI / DPAPI-NG)
        -machine-scope DPAPI works, and a machine slot can be created
        -a config file with a machine slot survives being written and read back
        -RSA (team/signing keys), PBKDF2 (passphrases) and AES work
        -the domain slot opens for this account (when there is one)

    A FAIL line includes the error and the file/line it came from. It also prints
    the PowerShell and .NET versions, computer and account, which helps when
    reporting a problem.

    Safe to run: it never shows setting values and never changes the real config
    (the write test uses a temporary file).

    ||examples||
    From the debug menu:

        confDiag

    #>
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Stop'
    $script:diagFail = 0
    function step_($label,[scriptblock]$sb){
        try{
            $r = & $sb
            w "  PASS  $label$(if($r){ ": $r" })" g
        }
        catch{
            $script:diagFail++
            w "  FAIL  $label" r
            w "        $($_.Exception.Message)" y
            if($_.InvocationInfo.ScriptName){ w "        at $(Split-Path -Leaf $_.InvocationInfo.ScriptName) line $($_.InvocationInfo.ScriptLineNumber): $("$($_.InvocationInfo.Line)".Trim())" a }
        }
    }
    try{
        w "`n MACROSS CONFIG DIAGNOSTICS" c
        $fw = try{ [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription }catch{ ".NET CLR $([Environment]::Version)" }
        w "  PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)); $fw; $(if([Environment]::Is64BitProcess){'64'}else{'32'})-bit"
        w "  Computer: $([Environment]::MachineName)   Account: $env:USERDOMAIN\$env:USERNAME   Language mode: $($ExecutionContext.SessionState.LanguageMode)"
        w "  MACROSS error preference: $eap"
        $p = confPaths_
        w "  Config: $($p.local)$(if($p.central){ "   Central: $($p.central)" })"
        w ''

        $f = if($p.central -and (Test-Path $p.central)){ $p.central }elseif($p.central -and (Test-Path $p.cache)){ $p.cache }else{ $p.local }
        $obj = $null
        step_ 'config file is v2 and readable' { if(-not (confIsV2_ $f)){ throw "$f is missing or not v2" }; $script:dobj = confRead_ $f; "slots: $((@($dobj.slots) | %{ if($_.type -eq 'machine'){ "machine($($_.host))" }else{ "$($_.type)" } }) -join ', ')" }
        $obj = $script:dobj
        step_ 'settings loaded in this session' {
            if(-not $dyrl_CONF){ throw 'no config is loaded right now' }
            $k = @($dyrl_CONF.Keys | Sort-Object)
            "$($k.Count) settings; team key: $(if($dyrl_CONF.ContainsKey('tpk') -and $dyrl_CONF.ContainsKey('tsk')){'present'}else{'MISSING (set it in config > Security tab)'})"
        }
        step_ 'config folder writable by this account' {
            $dir = Split-Path $f
            $probe = Join-Path $dir ".diag-write-$PID"
            [IO.File]::WriteAllText($probe,'x'); Remove-Item -LiteralPath $probe -Force
            $ro = (Get-Item -LiteralPath $f -ErrorAction SilentlyContinue).IsReadOnly
            if($ro){ throw "$f is marked read-only" }
            $dir
        }
        step_ 'Windows API bindings' { $t = kngNative_; "$(@($t.GetMethods() | ?{ $_.IsStatic -and $_.DeclaringType -eq $t }).Count) functions" }
        step_ 'machine-scope DPAPI round trip' {
            $b = kngMachineProtect_ (kngUtf8_ 'diag') (kngUtf8_ 'x')
            if([Text.Encoding]::UTF8.GetString((kngMachineUnprotect_ $b (kngUtf8_ 'x'))) -ne 'diag'){ throw 'value came back different' }
            "$($b.Length)-byte blob"
        }
        step_ 'machine slot creation (as config save does)' {
            if(-not $obj){ throw 'skipped (no config object)' }
            $dek = kngRandom_ 32
            $s = confMachineSlot_ $obj $dek
            $back = kngMachineUnprotect_ (kngUnB64_ $s.blob) (kngUtf8_ (kngAad_ $obj 'machine'))
            if(-not (kngSame_ $back $dek)){ throw 'unwrapped key differs' }
            "type=$($s.type) host=$($s.host)"
        }
        step_ 'write + read back a config file with a machine slot (temp copy)' {
            if(-not $obj){ throw 'skipped (no config object)' }
            $dek = kngRandom_ 32
            $tmp = Join-Path ([IO.Path]::GetTempPath()) "macross-diag-$PID.conf"
            $c = $obj | Select-Object * -ExcludeProperty '_file'
            $c.slots = @(@($obj.slots | ?{ $_.type -ne 'machine' }) + (confMachineSlot_ $obj $dek))
            try{
                confWrite_ $c $tmp
                $r = confRead_ $tmp
                $types = (@($r.slots) | %{ "$($_.type)" }) -join ','
                if($types -notmatch 'machine'){ throw "machine slot lost on write/read (slot types: $types; raw slots JSON starts: $(((Get-Content -Raw $tmp) -split 'slots')[1].Substring(0,60)))" }
                "slot types after read-back: $types"
            }
            finally{ Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        }
        step_ 'RSA-3072 team key create/encrypt/decrypt' {
            $r = kngRsaNew_ 3072
            try{
                $x = $r.ToXmlString($true)
                $e = $r.Encrypt((kngUtf8_ 'diag'),[Security.Cryptography.RSAEncryptionPadding]::OaepSHA1)
                $d = $r.Decrypt($e,[Security.Cryptography.RSAEncryptionPadding]::OaepSHA1)
                if([Text.Encoding]::UTF8.GetString($d) -ne 'diag'){ throw 'round trip failed' }
                "$($r.GetType().Name), $($r.KeySize) bits"
            }
            finally{ $r.Dispose() }
        }
        step_ 'PBKDF2-SHA256 (passphrases)' { $k = kngPassKey_ (kngUtf8_ 'diag') (kngRandom_ 16) 1000; "$($k.Length)-byte key" }
        step_ 'AES + tamper check' { $k = kngRandom_ 32; $b = kngSeal_ $k (kngUtf8_ 'diag') 'x'; [Text.Encoding]::UTF8.GetString((kngOpen_ $k $b 'x')) }
        if($obj -and @($obj.slots | ?{ $_.type -eq 'domain' }).Count){
            step_ 'domain slot opens for this account' {
                $s = @(kngMyDomainSlots_ $obj.slots)[0]
                if(-not $s){ throw 'no domain slot lists this account or any group in its logon token' }
                $dek = kngNGUnprotect_ (kngUnB64_ $s.blob)
                if(-not (kngVerify_ $dek $obj.data (kngAad_ $obj 'data'))){ throw 'opened, but failed the tamper check' }
                'ok'
            }
        }
        w "`n  $(if($script:diagFail){ "$($script:diagFail) step(s) failed; please send this output." }else{ 'All steps passed.' })`n" $(if($script:diagFail){ 'y' }else{ 'g' })
    }
    finally{ $ErrorActionPreference = $eap; Remove-Variable dobj,diagFail -Scope Script -ErrorAction SilentlyContinue }
}

## Give this computer its own access to the config (machine slot), with every step shown.
## Needs the admin password. Use it when MACROSS keeps asking for the admin password at startup.
function confRepair(){   #mp
    <#
    ||shorthelp||
    Give this computer its own access to the config again (admin password required).
    Usage:
        confRepair

    ||longhelp||
    Adds (or replaces) this computer's machine slot, so MACROSS can open its config
    at startup without asking for the admin password. Use it after a computer or VM
    is rebuilt, re-imaged or renamed, or whenever MACROSS keeps asking for the admin
    password at startup. It shows the slots before and after, and any error.

    With a central config (site.ps1 ConfigPath), it repairs this computer's cached
    copy, which is what local accounts open the central config through. Domain
    accounts in the tier lists or groups don't need it: they use the domain slot.

    MACROSS also does this automatically when the admin password is entered at
    startup; confRepair is the same thing as a separate, visible step.

    ||examples||
    From the debug menu:

        confRepair

    #>
    $p = confPaths_
    $f = if($p.central){ $p.cache }else{ $p.local }
    if($p.central){ w " (Central config: repairing this computer's cached copy, $f)" c }
    if(-not ((Test-Path -LiteralPath $f) -and (confIsV2_ $f))){ w " $f is missing or not a v2 config." y; Return }
    $show = { param($o) (@($o.slots) | %{ if($_.type -eq 'machine'){ "machine($($_.host))" }else{ "$($_.type)" } }) -join ', ' }
    $obj = confRead_ $f
    w "`n Config:   $f" g
    w " Computer: $([Environment]::MachineName)" g
    w " Slots before: $(& $show $obj)" g
    $dek = $null
    for($i = 1; $i -le 3 -and -not $dek; $i++){
        $ss = Read-Host "  Admin password (attempt $i of 3, ENTER to cancel)" -AsSecureString
        $pw = [Net.NetworkCredential]::new('',$ss).Password
        if(-not $pw){ Return }
        $dek = confUnlock_ $obj $pw
        if(-not $dek){ w ' That password did not unlock the config.' y }
    }
    if(-not $dek){ Return }
    try{ confAddMachineSlot_ $obj $dek }finally{ kngWipe_ $dek }
    w " Slots after:  $(& $show (confRead_ $f))`n" g
}

