## MACROSS site settings -- This is an OPTIONAL settings file for use in environments
## where code-signing is enforced. 
## Modify what applies, and digitally sign it with the rest of MACROSS' .ps1 files.
## 'Order' & 'ConfigPath' are required; the 'TierGroup' and 'AdminPubKey' values are optional; 
## leave $null the ones you don't use.
##
## If you sign this script after modifying it as needed, and your enterprise enforces
## digital code-signing for scripts, these values can't be changed without breaking the
## signature, so MACROSS can't be pointed at a different config or admin key. If code-
## signing is NOT policy-enforced, I highly recommend against using MACROSS to store API
## keys with its kawamori function.
##
## If you opt not to modify this file, MACROSS will write and read its config file
## in: corefuncs\macross.conf


$Global:dyrl_SITE = @{

    ## The mandatory order of core file execution; do not modify this unless you change these files.
    Order = [ordered]@{
        'classes.ps1'='custom classes loaded...'
        'display.ps1'='display functions loaded...'
        'utility.ps1'='utilities loaded...'
        'validation.ps1'='validation functions loaded...'
        'kawamoriNG.ps1'='key protection loaded...'
        'configurations.ps1'='configurations set...'
    }

    ## Central config shared by every MACROSS user. Tier members read it through the
    ## domain slot (DPAPI-NG to the groups below); each computer keeps a protected cached
    ## copy for when the share is unreachable. Give the tier groups READ access and only
    ## MACROSS admins WRITE access to this file's folder.
    ConfigPath = "$hk_MACROSS\corefuncs\macross.conf"

    ## AD groups whose members can use your config (added to the domain slot alongside any
    ## domain accounts in the tier lists created at setup). There are only 3 tier groups,
    ## but each one allows for user accounts and admin accounts. (All of the tier1 - admin3 
    ## settings are required, just set them to $null if you don't need one or more).
    TierGroups = $null
    <#TierGroups = @{
        tier1  = 'CORP\SOC-Tier1'
        tier2  = 'CORP\SOC-Tier2'
        tier3  = 'CORP\SOC-Tier3'
        admin1 = 'CORP\SOC-Tier1-Admins'
        admin2 = 'CORP\SOC-Tier2-Admins'
        admin3 = 'CORP\SOC-Tier3-Admins'
    }#>

    ## Admin signing key (public half). When set, MACROSS refuses any config that wasn't
    ## saved with the admin password, even by someone with write access to the share.
    ## To create it: type "debug" in the main menu and run
    ## confSigningKey, then paste the <RSAKeyValue>...</RSAKeyValue> it prints here.
    AdminPubKey = $null  #'<RSAKeyValue><Modulus>...</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
}


