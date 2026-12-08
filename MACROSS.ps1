#_sdf1 Front end for MACROSS toolset
#_ver 3.2
<#

    .AUTHOR
    HiSurfAdvisory

    .SYNOPSIS
    Written for cybersecurity-focused tasks, but enables cross-processing of data
    across multiple scripts no matter the job. Also provides several automation
    utilities to speed up tasks.

    In MACROSS, your automation scripts are referred to as "diamonds" in these
    comments and functions.


    .DESCRIPTION
	MACROSS is a script manager that provides numerous utilities to allow automation
    scripts to communicate with each other and format different forms of data.

    Type "debug" in the main menu for a list of quality-of-life utilities; type
    "config" in the main menu to view/change configurations after initial setup.

    There are two example scripts included, BASARA and MYLENE. They each contain
    comments explaining how MACROSS's functions can you automate your automations.

    NOTE: I strongly recommend AGAINST using MACROSS to access APIs (or at least,
    avoid using the kawamori function to access them) unless your environment *strictly*
    enforces code-signing. It uses lots of methods to restrict access, but if anybody 
    can edit the code, they can find a way around it.


    HOW IT WORKS:
    =====================================================================
    Scripts (called diamonds in MACROSS) should be coded to:
        1. assign your investigation/processing values to a global variable, $PROTOCULTURE, AND 
        2. automatically act on that variable if it already contains a value when the diamond executes.

    Before performing any setup, review the "site.ps1" file in the corefuncs folder. By default, your
    configuration file will be written to and read from the corefuncs folder; you'll need to update
    this to an access-controlled network share if you intend to use MACROSS with a group or team.
    Then, you'll be able to add the active-directory groups that your team(s) are members of so that
    they can be added to MACROSS' access control configuration.

    At first run, you are prompted to create a password, which is only used for modifying configs and
    optionally restricting some debugging functions; and you'll need to create a shareable passphrase,
    which is what your teammates will use when their encrypted files need to be rotated or repaired.
    
    You'll be asked to enter values that will be used in MACROSS' default configuration, notably:
        -the path to an alternate python executable, if applicable; MACROSS can use both the typical
            install with powershell's "py" alias, along with one other version (for example, if you
            run a portable python environment)
        -the location of a content folder, if you want to use one external to MACROSS for
            storing non-executable files that may be needed for your diamonds (default is the local
            \corefuncs\resources folder, but you can specify a network share instead)
        -lists of usernames or group-policy names, used for basic access-control. MACROSS allows
            using 3 levels of access: tier1, tier2, and tier3, and can specify usernames for both
            user-level and admin-level accounts. This can be used to determine which users will
            access and execute diamonds or functions you specify. The default behavior is to
            disable access control unless you enter one or more of these values. Note that this
            is a convenience feature, not a security one! MACROSS' role-based access control is only
            a control if digitally-signed code is policy-enforced.

    The key utilities for processing data across multiple diamonds/scripts are "findDF"
    and "collab". See the \corefuncs\validation.ps1 file for details on these, or type
    "debug" in the main menu, and then "help <function name>".


    ##################################    PYTHON USAGE   ###########################################
    MACROSS looks for the static path to Python3 to determine whether or not to bother with python
    diamonds. You can modify this check for your system in the validation.ps1 file, function "setPY()".
    Alternatively, at setup you can specify a custom path to a specific python version, for example
    if you're using portable packages. MACROSS can use up to two different python versions.

    ############# ADDING NEW SCRIPTS (or modifying existing scripts to work with MACROSS) ############

        -Your powershell & python diamonds go in the \diamonds folder
        -Files containing common classes, powershell modules, or extra functionality
            need to go in the \corefuncs\plugins folder. You can reference this
            folder with the global $dyrl_PLUGINS variable. Python plugins need an
            admin's approval like python diamonds (config form > Plugins tab); run
            them with "runPlugin" instead of calling python on them directly.

		1. For your ps & python scripts to work in MACROSS, reserve the first 3 lines;
		    for the FIRST line of your script, add

			    #_sdf1 <your description of the script>

            This description gets written to the main menu.

        2. The second line is used for version control. It should begin "#_ver 0.1" or whatever
            number you want to use.

		3. The third line must contain "#_class" followed by seven comma-separated values that
            are used to classify your script using the [macross] class (each field requires a
            non-empty value):

                #_class $priv,$access,$valtype,$lang,$author,$evalmax,$rtype

                priv = the LOWEST level of privilege required for your script
                    to run (user vs. admin)
                access = tier1, tier2, tier3, or common; this is used for distributing
                    scripts or resources based on roles. This field is required even
                    if you aren't using the access control. NOTE: this is a convenience
                    feature, **NOT** a security control! Without strict code-signing
                    enforcement, anybody can bypass this.
                valtype = the task or type of data your script is meant to process; be
                    brief but descriptive with this field, as it is the main filter
                    used by MACROSS to automatically forward data (i.e. if you have
                    multiple scripts that do things with active directory, don't just
                    use "active directory" in this field or MACROSS might execute every
                    script that equals this valtype).
                lang = powershell vs. python0 (the alt python executable you specified at
                    setup, if any) vs. python1 (the system python that is executed using 
                    powershell's "py" alias)
                author = who wrote the code
                evalmax = the maximum number of args accepted by your script;
                    this does NOT count the global $PROTOCULTURE value that MACROSS scripts
                    should hunt for. If your script is coded to process $PROTOCULTURE
                    but does not accept params, your evalmax should be 0. The collab
                    function only forwards a single extra param, "-spiritia", so scripts
                    that require multiple parameters may need some reworking to combine or
                    split values.
                rtype = the type of response your script returns or the filetype it
                    writes to (json, csv, doc, xlsx, etc.); 'none' if no response
                    is generated.

            This is what enables quick jumping between all the scripts via the findDF
            function, which can filter based on these values. See the classes.ps1 file in the
            corefuncs folder for more details on the [macross] class.

            !!! If the "#_sdf1", "#_ver" and "#_class" lines are not present, your script
            is ignored. If the "#_class" line does not contain exactly 7 fields in the order
            specified above, MACROSS' valkyrie function may not be able to execute it correctly.


        ############## FOR EXISTING AUTOMATIONS ###################
        One thing to note is that MACROSS' valkyrie function, which is what your script would use to collaborate
        with other MACROSS scripts, only accepts a single parameter to pass along to other scripts as -spiritia,
        so if you have existing automations that take multiple parameters (what would be your script's .evalmax
        value in MACROSS), your code would need to be modified to accept a -spiritia parameter, and split it into
        the values you use. Also remember that I coded MACROSS with the global $PROTOCULTURE value intended as
        the primary item for everything to act on *without using any parameters*.

        Alternately, you can manually execute other diamonds without using collab.


        4. Keep the diamond's filename under 15 characters to preserve the menu's
		    uniformity (not including the file extension).

		5. Where it makes sense, prefix your powershell variables with "vf_", for example
		    "$vf_var1". MACROSS flushes all scoped variables beginning with "vf_" each time the
		    menu loads to make sure the diamonds function as expected, and no leftover
            values are sitting in memory to muck up the next task.

		6. Include a function that displays any help or extended description of your
            diamonds. Set the function to run if the global variable $HELP is true, and
            automatically return to MACROSS after the function finishes. The $HELP value
            is managed within MACROSS, no need to worry about clearing it. I wrote these
            help files outside the normal conventions because the CYOC automations aren't
            meant to be executable outside of MACROSS.

        7. The following variables are recognized globally within MACROSS for reference in your diamonds,
            and are automatically cleared out when necessary (items with an asterisk need to be set by
            your diamonds, and get deleted the next time the main menu loads; items without an asterisk
            are handled internally):

                $USR is the local user
                $dyrl_HN0 is the local hostname
                $ROBOTECH is set 'True' when users do not have admin privilege. This allows
                    disabling functions that do not work without administrive privs.
                $HELP is set to 'true' if a user enters 'help' with their diamond selection
                    in the main menu. Your diamond should be coded to present a help
                    message if this value is set.
                $CALLER is used when one diamond calls functions in another diamond;
                    it passes the name of the current diamond to the one that is
                    being called. This way, a called automation can use the findDF
                    function to determine the characteristics of the caller diamond,
                    and adjust its behavior as necessary.
                $dyrl_CONF is a hashtable containing all of the configurations you
                    created during initial setup, or added later through the config
                    menu
                $dyrl_PT is used by MACROSS' "gerwalk" function, which decodes encoded
                    strings. The plaintext is written to $dyrl_PT, and either overwritten
                    when gerwalk is called again, or deleted when the main menu loads
                    (whichever comes first)
                $dyrl_PLUGINS is the \corefuncs\plugins folder where you can execute
                    any custom modules you created.
                $dyrl_CONTENT is the location of the content folder you specify during
                    initial setup
                $dyrl_RESOURCES is the local \corefuncs\resources folder where you store
                    any extra files needed (images, json, etc.)
                $dyrl_OUTFILES is the local MACROSS\outputs folder you can use for writing
                    common files into
                $dyrl_OPT1 gets set 'True' when a user appends an 's' to their module selection
                    (e.g. 3s). This allows your diamond to switch modes or provide added
                    functionality that normally wouldn't be used/needed.
                $dyrl_TMP is a folder path for writing temporary files to
                    %localappdata%\Temp\MACROSS (MACROSS empties this folder at startup & exit)
                $dyrl_LATTS is a hashtable containing all of the diamonds and their [macross]
                    properties
                $dyrl_AI is the URL to your AI service's API, if you configured it at setup;
                    Add your AI harness to MACROSS and use this variable to reference the API.
                    The kawamori function can help you store any related information that may
                    be needed but shouldn't be kept in plaintext.

                *$PROTOCULTURE is the data your diamonds should automatically act on if it
                    has a value assigned
                *$HOWMANY is what I used to track the number of search results or successful
                    executions between diamonds working through a $PROTOCULTURE value
                *$RESULTFILE is used to reference any output file generated by any of the diamonds,
                    so that they all know when it exists and can read or write to it as necessary.
                    Your code can either look at the $RESULTFILE file's extension or use the $dyrl_LATTS
                    object to determine the format. If the writing diamond's ID is MYSCRIPT:

                        $dyrl_LATTS.MYSCRIPT.rtype

                    ...should tell you what kind of file MYSCRIPT has written to.


        8. These are some of the utilities MACROSS provides to make life easier (type "debug" in the
            main menu for a full list):

                -w: quickly format the way text is presented on screen
                -battroid: transform screen text into the blocky ascii-art used in MACROSS'
                    main menu
                -screenResults: formats your outputs in a colorized table on screen, allows
                    highlighting items of interest. Handles large blocks of text, and you
                    can create up to three separate columns within the table.
                -screenResultsAlt: the same as the previous function, but meant for smaller
                    data sets. Writes outputs in a structured list format instead of a table.
                -screenResultsForm: yet another output option, intended for displaying outputs
                    from an AI response that may not show correctly on command line.
                -sheetz: writes outputs to a formatted Excel (or LibreOffice Calc) .xlsx document. Allows colorizing
                    cells and text, and writing to multiple sheets within a document
                -kawamori: a keygen that can store data needed by diamonds in a
                    protected format
                -uniStrip: strips out all non-ascii characters from a block of text
                -gerwalk: encode or decode strings using Base64 or hexadecimal
                -errLog: record custom information or error messages to a MACROSS logfile
                    (requires configuring a logging location at setup); can also forward
                    logs to a log server.
                -decodePdf: extracts plaintext from a PDF document
                -decodeDoc: extracts plaintext, macros & images from MS Office and LibreOffice documents
                -getFile: opens an explorer dialog for users to select a file or folder
                -getBlox: opens an input box for users to paste large blocks of text for
                    processing
                -yorn: opens a dialog with a selection of buttons for users to supply
                    responses like "yes" or "no". Allows custom selections & messages
                -houseKeeping: scans a specified directory for output files generated by your
                    diamond, offers to delete old/unnecessary outputs.

        9. MACROSS provides its own python library, macross, that replicates most of the
            powershell utilities and variables listed above for use in python diamonds. Its
            valkyrie() function handles passing and retrieving PROTOCULTURE data between
            python and powershell.

            In python, global variable names do not bother with a "dyrl_" prefix, since the
            entire python session is torn down as soon as the diamond finishes. So,
            $dyrl_CONTENT is just CONTENT, $dyrl_LATTS is just LATTS, etc.

        10. UNLISTED MENU OPTIONS
            -To modify the macross.conf file, enter "config" in the main menu.
            -To open the debugger and view help, logs, or test commands, enter "debug".
            -To view stats on protected .mori files, enter "keys".
            -To view a slideshow of available ascii art you can use in your scripts,
                enter "screens".


#>


##################################
## Start fresh & >/dev/null any errors
##################################
[console]::WindowWidth = 120
$Script:ErrorActionPreference = 'SilentlyContinue'
Remove-Variable dyrl_* -Scope Global
cls

Write-Host -f GREEN "`n       Loading core functions:`n"

##################################
## Import core functions; quit if requirements not met
##################################
## site.ps1 is required: it lists the core files to load, in order ($dyrl_SITE.Order), and the
## per-deployment settings (locked in further down, once lockIn exists)
try{
    if(-not (Test-Path "$PSScriptRoot\corefuncs\site.ps1")){ throw 'the file was not found' }
    . "$PSScriptRoot\corefuncs\site.ps1"
    if(-not ($Global:dyrl_SITE -and $dyrl_SITE.Order -and @($dyrl_SITE.Order.Keys).Count)){ throw "it has no 'Order' list" }
}
catch{
    Write-Host -f CYAN "`n       ERROR! corefuncs\site.ps1 failed to load: $($_.Exception.Message)`n       Exiting."
    Remove-Variable dyrl_* -Scope Global
    Exit
}
$cores = $dyrl_SITE.Order
Foreach( $cf in $cores.keys ){
    if( Test-Path "$PSScriptRoot\corefuncs\$cf" ){
        try{
            . "$PSScriptRoot\corefuncs\$cf"
            Write-Host -f GREEN "       $($cores[$cf])"
        }
        catch{
            Write-Host -f CYAN "
            ERROR! The core file $cf failed to load. Exiting.

            $($Error[0])"
            Remove-Variable dyrl_* -Scope Global
            Exit
        }
    }
    else{
        Write-Host -f CYAN "
        ERROR! Required file $cf not found! Exiting...

        "
        Remove-Variable dyrl_* -Scope Global
        Exit

    }
}
Remove-Variable -Force cf,cores


Write-Host -f GREEN '
       Final checks complete! Generating menu...
       '
## Set session-permanent values
function lockIn(){
    param(
        [Parameter(Mandatory=$true)]
        [string]$n,
        [Parameter(Mandatory=$true)]
        $v
    )
    Set-Variable -Name $n -Value $v -Scope Global -Option ReadOnly
}


## Menu validation:
$dyrl_CHOICE = [regex]"^(help[\s\w]*|[\drsw]{1,3})$"


################################
## Set main global defaults
################################
lockIn -n dyrl_MACROSS -v "$PSScriptRoot"                           ## The local root path $dyrl_MACROSS
$dyrl_VERSION = (Get-Content "$dyrl_MACROSS\MACROSS.ps1" |
    Select -Index 1) -replace "^#_ver "
lockIn -n dyrl_OUTFILES -v "$dyrl_MACROSS\outputs"                  ## Local folder for writing outputs
lockIn -n dyrl_HN0 -v "$([string]$env:COMPUTERNAME)"                ## The local hostname $dyrl_HN0
lockIn -n dyrl_DMDS -v "$dyrl_MACROSS\diamonds"                     ## Your primary automations go in $dyrl_DMDS
lockin -n dyrl_PYLIB -v "$dyrl_MACROSS\corefuncs\pycross"           ## The macross python library lives here
lockIn -n dyrl_PG -v @("$dyrl_PYLIB","$dyrl_PYLIB\gbio")            ## gbio holds the .vf1 files powershell & python share
lockIn -n dyrl_PLUGINS -v "$dyrl_MACROSS\corefuncs\plugins"         ## Additional custom modules/functions go in $dyrl_PLUGINS
lockIn -n dyrl_RESOURCES -v "$dyrl_MACROSS\corefuncs\resources"     ## Any common csv/json/whatever files your diamonds might need go in $dyrl_RESOURCES
lockIn -n dyrl_CONFIG -v @("$dyrl_MACROSS\corefuncs\macross.conf")   ## Local config (see confPaths_)

## Per-deployment settings (core file order, central config path, tier groups, admin signing
## key), loaded from corefuncs\site.ps1 before the core files. Lock them in now that lockIn exists.
## Sign site.ps1 along with the rest of MACROSS; see corefuncs\site.ps1.example.
$site_ = $dyrl_SITE.Clone(); Remove-Variable dyrl_SITE -Scope Global -Force
lockIn -n dyrl_SITE -v $site_; Remove-Variable site_
cls

$rn = $(Get-Random -Minimum 0 -Maximum 12)     ## -Maximum is exclusive; art is numbered 0-11
minmay $rn; rv rn


foreach($reqdir in @($dyrl_OUTFILES,$dyrl_PG[1])){
    if(! (Test-Path -Path $reqdir)){ New-Item -ItemType Directory -Path $reqdir | Out-Null }
}
rv reqdir


startUp -i

## Use $dyrl_PYCROSS to reference the alternate python version you configured at setup, if any;
## use $dyrl_AI to reference your AI service's API if you configured one at setup;
## use $dyrl_CONTENT to reference a resource server external to MACROSS, if you configured one at setup
foreach($k in @(@('cre','PYCROSS'),@('hrn','AI'),@('con','CONTENT')) ){
    $get = $k[0]
    $set = "dyrl_$($k[1])"
    gerwalk $dyrl_CONF[$get]
    lockIn -n $set -v $dyrl_PT
}
gerwalk $dyrl_CONF.log
lockIn -n dyrl_LOG -v $dyrl_PT
setUser -i
cleanGBIO


## Verify any desired programs are installed: add program names and a descriptive
## variable name for it in the installed_programs.json file ($dyrl_CONTENT, or
## corefuncs\resources if the central share doesn't have one).
$plist = @("$dyrl_CONTENT\installed_programs.json","$dyrl_RESOURCES\installed_programs.json") |
    ?{ $_ -and (Test-Path $_) } | Select -First 1
if($plist){
    $proglist = @{}
    (Get-Content -Raw $plist | ConvertFrom-Json).PSObject.Properties | %{ $proglist[$_.Name] = $_.Value }
    ## Installed programs' display names (key names are often GUIDs), plus registered
    ## executables (App Paths: e.g. excel.exe exists for every Office edition)
    $all = @(
        Get-ItemProperty -ErrorAction SilentlyContinue -Path @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*') | %{ $_.DisplayName }
        Get-ChildItem -ErrorAction SilentlyContinue -Path @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths') | %{ $_.PSChildName }
    ) -join "`n"
    ## Plain case-insensitive text match (names like "Notepad++" are not treated as regex)
    foreach($prog in $proglist.Keys){
        if($all.IndexOf($prog,[StringComparison]::OrdinalIgnoreCase) -ge 0){ lockIn -n $proglist[$prog] -v $true }
    }
    Remove-Variable plist,proglist,all,prog
}
setPY



################################
## MAIN
################################


while( $true ){
    try{
        $Global:dyrl_LDEPTH = 0     ## No diamonds are running at the menu
        $Global:dyrl_NEWW = $false
        varCleanup                  # Start with a clean slate!
        setUser -c
        diamondCount
        $Global:dyrl_MPAGE = 0

        splashBanner                ## write the MACROSS banner
        diamondSelect               ## load the menu with available tools for user to select
    }
    catch{
        ## Anything that escapes a diamond or menu option lands here instead of ending the
        ## session: show it (unless the launcher already did), then reload the menu
        if("$($_.Exception.Message)" -ne $dyrl_HALT){ diamondFault -r $_ -s 'MACROSS' }
    }
}
