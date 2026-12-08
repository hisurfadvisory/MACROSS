""" MACROSS v1.0 python conversion of MACROSS powershell utilities

    IMPORTANT:
    To facilitate your powershell scripts being able to respond to python queries, you
    need to include this check at the start of your **powershell** code in the modules
    folder:

    param(
        $spiritia,
        $pythonsrc
    )
    if( $pythonsrc ){
        $Global:CALLER = $pythonsrc
        $cores = "$(($env:TEMPENV -Split ';')[0])\corefuncs"
        . "$cores\site.ps1"
        foreach($core in $dyrl_SITE.Order){ . "$cores\$($core[0])" }
        spaceFold
    }

    The above will load MACROSS's core functions in a unique session, then execute the
    spaceFold function to restore all of MACROSS's default configs in that session
    so that the powershell script will have all the resources it might require.

    Additionally, to aid in sharing query results back and forth between powershell and
    python, the pycross folder contains a subfolder called 'gbio'. MACROSS powershell
    scripts can write their outputs into this directory, using *.vf1 files, whenever they
    get called from python (powershell diamonds answer with "valkyrie -p <results> -r", the
    same as macross.valkyrie(response=True)). These are plaintext json files that
    facilitate sharing data between python and powershell.

    When using the macross.valkyrie() function, your investigation value gets written to the
    file PROTOCULTURE.vf1; the diamond you call with valkyrie will read the PROTOCULTURE value from
    the t800 file, then writes its response to that file. Finally, the valkyrie function will read
    and return the response to your python script.

    All t800 files are automatically deleted when MACROSS exits cleanly, or when MACROSS
    starts after a crash where it did not get to delete them when expected.

    ** The tkinter library does not work with portable python environments. This makes the getFile() 
    function a little buggy if you use one.

    This library imports a lot of common functions, so I just make them available here
    to avoid having to code multiple imports into a script. i.e. instead of importing
    libs like re, os or datetime, you might be able to just use macross.rgx(),
    macross.psc() or macross.cdate() to do the basics.

 CLASSES

    macross
        Applies MACROSS properties to each diamond script

 DATA
    PROTOCULTURE
        The investigation value for diamond scripts to process

    CALLER
        The name of the diamond script querying other diamonds

    DESKTOP
        The path to your desktop

    PSVER
        The major version of powershell currently in use

    USR
        The logged in user

    ROBOTECH
        If true, the user doesn't have elevated system/network privilege

    HELP
        Check if user is requesting to view a diamond's help message

    GBIO
        Path to the local gbio folder that contains the
        PROTOCULTURE.mori file

    OUTFILES
        Path to the local MACROSS output folder

    PLUGINS
        Path to the local MACROSS plugins folder

    RESOURCES
        Path to the local MACROSS resources folder

    CONTENT
        Path to the remote MACROSS resources folder (default will be
        the same as RESOURCES if not configured)

    LATTS
        A dictionary of all local diamonds and their macross class attributes



 FUNCTIONS

    valkyrie():
        sends your data to a MACROSS diamond

    cdate():
        get the current date + time

    delfile():
        delete a file

    errLog():
        write to a MACROSS error log

    findDF():
        find relevant MACROSS diamonds to process your data

    getFile():
        open a dialog to select files or folders

    ispath():
        verify a file or folder path is valid

    minmay():
        display ascii Macross anime art.

    kawamori():
        decrypt a MACROSS data key

    psc():
        execute a system command

    gerwalk():
        decode/encode base64 or hexadecimal

    rgx():
        search and replace with regular expressions

    screenResults():
        format blocks of text into a table of up to 3 columns

    screenResultsForm():
        show markdown text and/or images in a window (uses powershell, not tkinter)

    battroid():
        generate ascii-art of large block words

    slp():
        sleep for n seconds/milliseconds

    w():
        onscreen text formatting



"""


################################################################
###################    IMPORT SECTION    #######################
################################################################
import sys
import traceback
from subprocess import run,PIPE,DEVNULL
import subprocess as _sp
## Hidden console for powershell children that don't need the user's console, so nothing
## they do (code page changes, progress bars) can alter it; 0 outside of Windows
NOCON = getattr(_sp,"CREATE_NO_WINDOW",0)
from datetime import datetime as dt
from os import chdir,path,getenv,environ,system,popen,remove,makedirs
from json import dumps,load,loads
from time import sleep as ts
from time import monotonic as _mono
import ssl as _ssl
import urllib.request as _ureq
import urllib.error as _uerr
from urllib.parse import urlsplit as _usplit
from math import ceil
from random import randint
import base64 as b64
from hashlib import sha256 as _sha256
import textwrap
import socket
import tempfile
from shutil import rmtree
import ctypes
from ctypes import *
from ctypes import wintypes
from re import match,search,sub,IGNORECASE

## tkinter library makes the getFile function a lot smoother
nokinter = False
try:
    from tkinter import Tk
    from tkinter.filedialog import askopenfilename as aof
    from tkinter.filedialog import askdirectory as aod
except:
    nokinter = True


################################################################
####################  CLASSES SECTION  #########################
################################################################
class macross:
    """ Create attribute properties for tracking and launching MACROSS diamonds.
    """
    def __init__(self,n,ac,p,vt,l,au,e,r,v,f,s="",pr=0):
        self.name = n               ## The filename minus extension, used as the script's ID in MACROSS
        self.access = ac            ## tier 1, 2, 3 or "common" for all tiers
        self.priv = p               ## admin or user
        self.valtype = vt           ## What function does your diamond script perform
        self.lang = l               ## powershell or python
        self.author = au
        self.evalmax = int(e)       ## The number of params/args accepted by the script
        self.rtype = r              ## The type of response given by the script
        try:
            self.ver = float(v)     ## Version number
        except:
            self.ver = float('.'.join(v.split('.')[:2]))
        self.fname = f              ## The filename including the extension
        self.sig = s                ## The script's SHA256 (when the menu loaded)
        try:
            self.protect = int(pr)  ## 1 if the script can reach protected functions (see pyscan)
        except (TypeError,ValueError):
            self.protect = 1

    def __str__(self):
        atts: dict = {
            "Name":self.name,
            "Access":self.access,
            "Privilege":self.priv,
            "Evaluates":self.valtype,
            "Language":self.lang,
            "Author":self.author,
            "Max Args":self.evalmax,
            "Response":self.rtype,
            "Version":self.ver,
            "Fullname":self.fname,
            "SHA256":self.sig,
            "Protected":bool(self.protect)
        }
        attrs: list = []
        labels: int = len(max(atts.keys(),key=len))
        for A in atts.keys():
            attrs.append(f"{A: <{labels}}: {atts[A]}")
        return "\n".join(attrs)

    def __repr__(self):
        return_string: list = [
            f"name={self.name}",
            f"access={self.access}",
            f"priv={self.priv}",
            f"valtype={self.valtype}",
            f"lang={self.lang}",
            f"author={self.author}",
            f"evalmax={self.evalmax}",
            f"rtype={self.rtype}",
            f"ver={self.ver}",
            f"fname={self.fname}",
            f"sig={self.sig}",
            f"protect={self.protect}"
        ]
        return f"macross({', '.join(return_string)})"




## Default values for use in MACROSS python scripts
global TEMPENV,PROTOCULTURE,CALLER,CONTENT,HELP,LATTS,MACROOT,DIAMONDS,DESKTOP,\
LOGS,N_,OPT1,USR,TMP,GBIO,ROBOTECH,CONF,sc_file,PLUGINS,RESOURCES,OUTFILES,MACPY,PSVER
TEMPENV,PROTOCULTURE,CALLER,CONTENT,HELP,LATTS,MACROOT,DIAMONDS,DESKTOP,\
LOGS,N_,OPT1,USR,TMP,GBIO,ROBOTECH,CONF,PLUGINS,RESOURCES,OUTFILES,MACPY,PSVER = [False] * 22



## Set all default MACROSS values to keep python scripts from trippin'
if getenv("HELP"):
    HELP: bool = True
if getenv("LOCALAPPDATA"):
    LAD = getenv('LOCALAPPDATA')
    TMP: str = f"{LAD}\\Temp\\MACROSS"

if getenv("MACROSS"):
    environ["TEMPENV"] = getenv("MACROSS")
    if getenv("PYTHONPATH"):
        environ["PYTHONPATH"] = getenv("PYTHONPATH")
    TEMPENV = [getenv("MACROSS")]
    ## Field order is set by the powershell macrossMirror function:
    ##  0 MACROSS root; 1 outputs; 2 content; 3 logs; 4 N_; 5 user; 6 temp folder;
    ##  7 ROBOTECH (T/F); 8 OPT1 (T/F); 9 powershell major version
    snet = getenv("MACROSS").split(";")
    MACROOT: str = snet[0]
    DIAMONDS: str = f"{MACROOT}\\diamonds"
    PLUGINS: str = f"{MACROOT}\\corefuncs\\plugins"
    RESOURCES: str = f"{MACROOT}\\corefuncs\\resources"
    OUTFILES: str = f"{MACROOT}\\outputs"
    GBIO: str = path.join(MACROOT,"corefuncs","pycross","gbio")
    MACPY: str = sys.executable     ## Python diamonds calling python diamonds reuse this interpreter
    if getenv("USERPROFILE"):
        DESKTOP: str = f"{getenv('USERPROFILE')}\\Desktop"
    if len(snet) >= 10:
        OUTFILES = snet[1]
        CONTENT: str = snet[2]
        LOGS: str = snet[3]
        n1: int = int(snet[4].split(",")[0])
        n2: list[int] = [int(d) for d in str(snet[4].split(",")[1])]
        n3: list[int] = [int(d) for d in str(snet[4].split(",")[2])]
        N_: list = [n1,n2,n3]
        USR: str = snet[5]
        if snet[6]:
            TMP = snet[6]
        if snet[7] == "T":
            ROBOTECH: bool = True
        if snet[8] == "T":
            OPT1: bool = True
        PSVER: int = int(snet[9])
        del n1,n2,n3
    del snet


## Set python's PROTOCULTURE tracker
temp = False
## None (not False) when there's no MACROSS session: open(False) would read stdin
sc_file = None
if GBIO:
    sc_file = path.join(GBIO,"PROTOCULTURE.vf1")

## Set default PROTOCULTURE and CALLER values;
## powershell and python require different methods
if sc_file:
    try:
        ## This checks for values in the temp file written by the valkyrie function
        ## (python or powershell) for sharing data between the two. Format:
        ##      {"caller": <requesting diamond>, "target": <value to process>,
        ##       "result": "WAITING" | <response>}
        with open(sc_file) as tmp:
            temp = load(tmp)
        if not isinstance(temp,dict):
            temp = False
    except (OSError,TypeError,ValueError):
        pass

## Environment vars take priority over the PROTOCULTURE temp file
if getenv("CALLER"):
    CALLER = getenv("CALLER")
elif temp and temp.get("caller"):
    CALLER = temp["caller"]
if getenv("PROTOCULTURE"):
    PROTOCULTURE = getenv("PROTOCULTURE")
elif temp:
    if temp.get("result") == "WAITING":
        PROTOCULTURE = temp.get("target")
    else:
        PROTOCULTURE = temp.get("result")
del temp

## Calling powershell from a python script using "collab" requires duplicating the
## MACROSS environment vars into a new temporary powershell session.
if getenv("MACONF"):
    TEMPENV.append(getenv("MACONF"))
    CONF: dict = {}
    for d in getenv("MACONF").split(';'):
        k = d.split('::')[0]
        v = d.split('::')[1]
        CONF[k] = v
    del d,k,v

## Convert powershell's [macross] objects to python macross class
if GBIO:
    attfile = path.join(GBIO,"LATTS.vf1")
    if path.isfile(attfile):
        LATTS = {}
        with open(attfile,encoding="utf-8-sig") as af:
            pa = load(af)
        ## Read attributes by name; the order powershell serializes them in
        ## (name,priv,access,...) doesn't match this class' argument order
        for K,V in pa.items():
            LATTS[K] = macross(
                n=str(V.get("name",K)),
                ac=str(V.get("access","")),
                p=str(V.get("priv","")),
                vt=str(V.get("valtype","")),
                l=str(V.get("lang","")),
                au=str(V.get("author","")),
                e=V.get("evalmax",0) or 0,
                r=str(V.get("rtype","")),
                v=str(V.get("ver","0")),
                f=str(V.get("fname","")),
                s=str(V.get("sig") or ""),
                pr=V.get("protect",0))
        del pa,attfile



## When a python diamond crashes, save the traceback where MACROSS' powershell launcher
## can find it ($dyrl_TMP\pyerror.vf1), so the user sees the error that stopped the
## diamond before returning to the main menu. The normal traceback still prints.
def _macrossExcepthook(etype,value,tb):
    if TMP and not issubclass(etype,KeyboardInterrupt):
        try:
            makedirs(TMP,exist_ok=True)
            with open(path.join(TMP,"pyerror.vf1"),"w",encoding="utf-8") as pe:
                pe.write("".join(traceback.format_exception(etype,value,tb)))
        except OSError:
            pass
    sys.__excepthook__(etype,value,tb)

sys.excepthook = _macrossExcepthook


## Enable colorized terminal in Windows
system("")
## Foreground (text) colors
fcolor = {
    "g":"\033[92m",     ## green
    "c":"\033[96m",     ## cyan
    "m":"\033[95m",     ## magenta
    "y":"\033[93m",     ## yellow
    "b":"\033[94m",     ## blue
    "r":"\033[91m",     ## red
    "k":"\033[30m",     ## blacK
    "w":"\033[97m",     ## white
    "ul":"\033[4m",     ## underline
    "rs":"\033[0m"      ## Reset formatting to default
}
## Background (highlight) colors
bcolor = {
    "n":"",
    "k":"\033[40m",
    "r":"\033[101m",
    "g":"\033[102m",
    "y":"\033[103m",
    "b":"\033[104m",
    "m":"\033[105m",
    "c":"\033[106m",
    "w":"\033[107m"
}


################################################################
###############  FUNCTION DEFINITIONS  #########################
################################################################
def ispath(check,p=None) -> bool:
    """ Check if a path exists. Send p="file" or p="dir" to specify files vs.
 folders (optional). Default checks either.

 OPTIONS
    p: Specify if path-type is a file or folder. Default checks for both.
        'file': does filepath exist
        'dir':  does folder exist
        None:   does path exist whether file or folder

 USAGE
    ispath(path_to_check,p=<"file"|"dir">)

    """
    if p == "file":
        a = path.isfile(check)
    elif p == "dir":
        a = path.isdir(check)
    else:
        a = path.exists(check)

    return a


## Alias to write colorized text to screen
def w(TEXT,f="rs",b="n",i=False,u=False) -> None:
    """ Pass this function your text/string as arg 1, and the first letter of the
 color you want as arg2 ("k" for black). Send a second color to highlight
 the text (args f and b respectively).

 Setting u=True will underline the text. Setting i=True for "inline" will write
 the next block of text on the same line as the last.

 Colors: (c)yan, (g)reen, (y)ellow, (r)ed, (m)agenta, blac(k), (b)lue
 (default is (w)hite)

 USAGE:

 For green text underlined:
    w(text,'g',u=True)

 For yellow text followed by black text highlighted in red on the same line:
    w(text,'y',i=True)
    w(text,f='k',b='r')

    """
    tail = fcolor["rs"]     ## Reset text color after every line
    if f not in fcolor:
        lead = fcolor["w"]  ## Default to white if unknown option was passed
    else:
        lead = fcolor[f]
    endln = "\n"
    if u:
        lead = fcolor["ul"] + lead  ## Add underline code
    if i == True:
        endln = ""                  ## Omit newline from print()
    if b != None and b in bcolor:
        print(lead + bcolor[b] + TEXT + tail,end=endln)
    else:
        print(lead + TEXT + tail,end=endln)

def minmay(i=0):
    """ Display 1 of 12 Macross eries images by supplying a number between 0-11.
    """
    if i in range(0,12):
        j = f"{RESOURCES}\\macross_art.json"
        with open(j) as o:
            arts = loads(o.read())
        art = gerwalk(arts["art"][i])
        title = arts["titles"][i]
        print(f"{art}\n\n{title}")

def battroid(text=None,b=False):
    """ Rewrite your console text in blocky ascii art style. Single words only,
 and whitespace is stripped out except when used at the beginning of your string.

 Alternately, the "b" option returns the separator bar used in
 MACROSS's main menu.

 This requires the "alphanum.json" file included in MACROSS's local resource folder.

 USAGE:

    title = battroid('hello')
    bar = battroid(b=True)

    """
    if b:
        return chr(9553)

    alpha = f"{RESOURCES}\\alphanum.json"
    if not ispath(alpha,p="file"):
        return f"ERROR! Missing required file\n{alpha}"

    title = []
    with open(alpha) as o:
        alphanum = loads(o.read())
    decoded = gerwalk("".join(alphanum["alpha"]))
    reference = loads(decoded)
    buffer = " " * len(sub("\\w+","",text))
    text = [t for t in text if t in reference]
    for i in range(0,6):
        for t in text:
            if text.index(t) == 0:
                block = f"{buffer}{reference[t][i]}"
            else:
                block = reference[t][i]
            title.append(block)
        if i < 5:
            title.append("\n")
    return "".join(title)



def slp(s,m=False) -> None:
    """ The "slp" function will pause your script for the number of seconds you
 pass to it. Set m=True for milliseconds.

 USAGE: Pause your script for 3 seconds
    slp(3)

    """
    if m:
        ts(s/1000)
    else:
        ts(s)


def cdate(hms=False,d="/"):
    r""" Get the current date/time. Change the delimiter with d=DELIMTER

    USAGE:

        cdate()                 ## Returns "20xx/xx/xx"
        cdate(hms=True,d="-")   ## Returns "'20xx-xx-xx HH:MM:SS

    """
    if hms:
        return dt.now().strftime(f"%Y{d}%m{d}%d %H:%M:%S")
    else:
        return dt.now().strftime(f"%Y{d}%m{d}%d")



def errLog(*fields):
    """ Write messages to MACROSS's log file. Timestamps are added automatically
 as the first field. Send any number of fields for your log entry, but the
 first field should be the log type (ERROR, INFO, etc.)

 **This function gives no response if executed outside of MACROSS, or if
 MACROSS is not configured for logging.

 Usage:
    errLog("<ERROR|INFO|WARN>","message field 1","message field 2"...)

    """

    ## Default path to MACROSS logs must be configured in setup
    ## (LOGS is False outside MACROSS, and path.exists(False) checks file descriptor 0)
    if not isinstance(LOGS,str) or LOGS == 'none' or not ispath(LOGS):
        return

    cd = cdate(d="-")
    cm = cdate(d="-",hms=True)
    msg = str(f"{cm}\t")
    current_log = f"{LOGS}\\{cd}.txt"

    if fields:
        for f in fields:
            msg = str(f"{msg}\t{f}")

    msge = gerwalk(msg,'eb') + "\n"

    if ispath(current_log,p="file"):
        with open(current_log,"a") as cl:
            cl.write(msge)
    else:
        with open(current_log,"w") as cl:
            cl.write(msge)


def delfile(d,force=False) -> None:
    """ Delete files.\n\n USAGE:\n\n\tdelfile(path_to_file)"""
    if not ispath(d):
        errLog("ERROR",f"Attempted to delete non-existent file '{d}'")
    else:
        if not force:
            confirm = input(f"""Are you sure you want to delete {d}?""")
        if force or search("^y",confirm):
            remove(d)


def rgx(pattern,string,replace=None,exact=False) -> str:
    """ Perform pattern matching/replacement. The pattern and string arguments are
 required; add a third positional arg to perform replacement action. Use
 exact=True to perform exact pattern-matching. I had to import re for tasks
 in this library anyway, might as well make it part of macross.

 USAGE:
    Search a string:
    rgx(pattern,string)

    Search exact match:
    rgx(pattern,string,exact=True)

    Replace a string:
    rgx(pattern,string,replace)
 """
    if replace or replace == '':
        return sub(pattern,replace,string)
    else:
        r = None
        if exact:
            try:
                r = match(pattern,string).string
            except:
                pass
        else:
            try:
                r = search(pattern,string).string
            except:
                pass
        if r:
            return r


## Console snapshot/restore. On legacy conhost (Win10, Server 2016/2019) the console font has
## switched from Consolas to a raster font during kawamori calls, and the cause isn't confirmed
## (it isn't the [Console]::OutputEncoding change removed 2026-11-24). Calls that could touch the
## shared console put back its code pages and font if they changed, and log what changed and
## where, so the cause can be found.
class _CFI(ctypes.Structure):
    _fields_ = [("cbSize",wintypes.ULONG),("nFont",wintypes.DWORD),("X",wintypes.SHORT),("Y",wintypes.SHORT),
                ("FontFamily",wintypes.UINT),("FontWeight",wintypes.UINT),("FaceName",wintypes.WCHAR * 32)]

try:
    _K32 = ctypes.WinDLL("kernel32",use_last_error=True)
    _K32.GetStdHandle.restype = wintypes.HANDLE
    _K32.GetStdHandle.argtypes = [wintypes.DWORD]
    _K32.GetCurrentConsoleFontEx.argtypes = [wintypes.HANDLE,wintypes.BOOL,ctypes.POINTER(_CFI)]
    _K32.SetCurrentConsoleFontEx.argtypes = [wintypes.HANDLE,wintypes.BOOL,ctypes.POINTER(_CFI)]
except (AttributeError,OSError):
    _K32 = None


def _conState():
    """ (output code page, input code page, font) of this process' console, or None """
    if not _K32:
        return None
    try:
        f = _CFI()
        f.cbSize = ctypes.sizeof(_CFI)
        if not _K32.GetCurrentConsoleFontEx(_K32.GetStdHandle(wintypes.DWORD(-11 & 0xFFFFFFFF)),False,ctypes.byref(f)):
            return None
        return (_K32.GetConsoleOutputCP(),_K32.GetConsoleCP(),f)
    except (OSError,ValueError):
        return None


def _conRestore(before,where: str) -> None:
    """ Put the console back as it was in 'before' (from _conState) if it changed, and log it """
    after = _conState()
    if not before or not after:
        return
    key = lambda c: (c[0],c[1],c[2].FaceName,c[2].Y,c[2].FontFamily)
    if key(after) == key(before):
        return
    desc = lambda c: f"code page {c[0]}/{c[1]}, font '{c[2].FaceName}' {c[2].Y}"
    try:
        if after[0] != before[0]:
            _K32.SetConsoleOutputCP(before[0])
        if after[1] != before[1]:
            _K32.SetConsoleCP(before[1])
        f = before[2]
        f.cbSize = ctypes.sizeof(_CFI)
        _K32.SetCurrentConsoleFontEx(_K32.GetStdHandle(wintypes.DWORD(-11 & 0xFFFFFFFF)),False,ctypes.byref(f))
        ok = key(_conState() or after) == key(before)
    except (OSError,ValueError):
        ok = False
    errLog("WARN","MACROSS.console",f"Console changed during {where}: {desc(before)} -> {desc(after)}; "
           + ("restored" if ok else "could NOT be restored"))


def _psq(s) -> str:
    """ Quote a value for a powershell single-quoted string """
    return "'" + str(s if s else "").replace("'","''") + "'"


def _kawaPS(args: str, stdin: str = None):
    """ Run powershell's kawamori (no prompts). Returns (ok, value_or_error). """
    script = path.join(str(MACROOT),"corefuncs","kawamoriNG.ps1")
    exe = "pwsh.exe" if (PSVER and PSVER >= 7) else "powershell.exe"
    ## Don't set [Console]::OutputEncoding/InputEncoding here: that changes the code page of
    ## the console, and on legacy conhost (Win10, Server 2016/2019) the font switches to
    ## raster. UTF-8 goes through the raw stdin/stdout streams instead.
    setup = f"$ErrorActionPreference = 'Stop'; . {_psq(script)}; "
    if stdin is not None:
        setup += ("$in = (New-Object IO.StreamReader([Console]::OpenStandardInput(),"
                  "(New-Object Text.UTF8Encoding $false))).ReadToEnd(); ")
    ## -klog lets kawamori write its own access/failure log entries (it logs every
    ## failure itself, so callers here don't log those again)
    cmd = setup + (f"$v = kawamori {args} -kshare {_psq(CONTENT)} -klocal {_psq(RESOURCES)} "
                   f"-klog {_psq(LOGS)}; $b = [Text.Encoding]::UTF8.GetBytes([string]$v); "
                   "$o = [Console]::OpenStandardOutput(); $o.Write($b,0,$b.Length); $o.Flush()")
    con = _conState()
    try:
        r = run([exe,"-NoProfile","-NonInteractive","-Command",cmd],
                input=stdin,stdin=(DEVNULL if stdin is None else None),
                capture_output=True,text=True,encoding="utf-8",errors="replace",
                creationflags=NOCON)
    except OSError as e:
        errLog("ERROR","MACROSS.kawamori()",f"Could not start {exe} to read a protected key: {e}")
        return False,f"Could not start {exe}: {e}"
    finally:
        _conRestore(con,"kawamori (powershell call)")
    if r.returncode != 0:
        return False,(r.stderr or r.stdout or "unknown error").strip()
    return True,r.stdout


def _kawamoriShared(cid: str):
    """ Retrieve a shared key through powershell's kawamori (never prompts; if this
 account isn't enrolled, the user is told to type "enroll" in the MACROSS menu). """
    ok,res = _kawaPS(f"-cid {_psq(cid)} -silent")
    if not ok:
        w(f" Key {cid} is unavailable: {res}","y")     ## already logged by kawamori
        return None
    return res


def _kawamoriOwn(name: str, ask: str = None, replace: bool = False):
    """ Personal (-own) value: use the saved one, or ask for it once and save it. """
    from getpass import getpass
    if not replace:
        ok,res = _kawaPS(f"-cid {_psq(name)} -own -silent")
        if ok:
            return res
        if "KAWAMORI_NOT_SAVED" not in res:      ## (kawamori has already logged why)
            w(f" Your saved '{name}' value could not be used, so it needs to be entered again.","y")
            ## same text as kngOwnHint_ in kawamoriNG.ps1
            w(" This usually means your Windows profile was reset or recreated, or you're on a different or rebuilt"
              " computer (personal values are locked to your account's profile). MACROSS config changes and key"
              " rotations don't affect them.","y")
    prompt = ask or f"Paste your value for '{name}' (it will be protected for your account only)"
    w(f" {prompt}","c")
    con = _conState()
    try:
        value = getpass(" > ").strip()
    finally:
        _conRestore(con,"kawamori (value prompt)")
    if not value:
        w(" No value entered.","y")
        return None
    ok,res = _kawaPS(f"-cid {_psq(name)} -own -value $in",stdin=value)
    if not ok:
        w(f" Could not save your '{name}' value: {res}","y")
        return value        ## still usable for this run
    w(" Saved. It will be used automatically from now on.","g")
    return res


def kawamori(cid: str, own: bool = False, ask: str = None, replace: bool = False) -> str:
    """ Retrieve MACROSS keys for use in your scripts.  Shared keys must
 be generated in MACROSS's powershell kawamori function; this
 python implementation can only retrieve existing shared keys.

 Set own=True for values each analyst keeps for themselves (e.g. personal
 API keys): the first time, the user is asked to paste the value, which is
 then protected for their account and saved in their local kawa folder; later
 calls return it without asking. ask= sets the prompt text; replace=True asks
 for a new value (e.g. the user's key changed).

 USAGE:

    temp_key = kawamori(<your macross id>)
    my_vt_key = kawamori("virustotal", own=True, ask="Paste your VirusTotal API key")

    """
    if own:
        if not MACROOT:
            return None
        return _kawamoriOwn(cid,ask=ask,replace=replace)

    ## Keys are decrypted by powershell, which has the Windows key-protection APIs
    if not MACROOT:
        return None
    return _kawamoriShared(cid)


################################################################
## REST + AI helpers: python mirror of restCall, jsonPath and aiAsk in utility.ps1.
## restCall knows HOW to talk HTTP; a provider "profile" (a dict kept in the diamond)
## knows WHO it's talking to. Standard library only (urllib); on Windows, ssl uses the
## Windows trust store, so a private CA installed there works like it does in powershell.
################################################################
class RestError(Exception):
    """ Raised by restCall. .status is the HTTP code (0 = no response). """
    def __init__(self,msg,status=0):
        super().__init__(msg)
        self.status = status


def jsonPath(obj,p:str) -> any:
    """ Get a value out of parsed JSON with a dotted path. Numeric parts index
 lists. Returns None if any part is missing.

 USAGE:

    jsonPath(r,"choices.0.message.content")

    """
    if not p:
        return None
    for part in str(p).split("."):
        if obj is None:
            return None
        if part.isdigit():
            if isinstance(obj,(list,tuple)):
                i = int(part)
                obj = obj[i] if i < len(obj) else None
            else:
                obj = obj if int(part) == 0 else None   ## same as powershell's @($obj)[0]
        elif isinstance(obj,dict):
            obj = obj.get(part)
        else:
            return None
    return obj


def restCall(uri:str,method:str="GET",body:any=None,headers:dict=None,auth=None,authCtx:any=None,
             timeout:int=30,retry:int=2,errPath=("error.message","error","message","detail"),
             raw:bool=False) -> any:
    """ Send a REST request and get the parsed JSON back (the text with raw=True).
 Same behavior as MACROSS's powershell restCall: UTF-8 bodies, retries with
 backoff on 429/5xx/no response (honoring Retry-After), and one 401 retry
 after asking auth for a fresh token.

 body can be a dict/list (sent as JSON) or a string that's already JSON.
 auth is a function auth(force,authCtx) that returns a dict of headers; force is
 True after a 401. errPath lists jsonPath strings for the error text in a failed
 response. Failures raise RestError (.status = HTTP code, 0 = no response) and
 are logged as METHOD + scheme://host/path only (never headers, bodies or query
 strings). retry also applies to timeouts, so send retry=0 for long calls.

 USAGE:

    tags = restCall("http://10.0.0.5:11434/api/tags")

    V = {"key": "virustotal-Ab3dE9xQ2mPz"}
    def vtAuth(force,c):
        if force or not c.get("tok"):
            c["tok"] = kawamori(c["key"])
        return {"x-apikey": c["tok"]}
    r = restCall(f"https://www.virustotal.com/api/v3/files/{h}",auth=vtAuth,authCtx=V)

    try:
        r = restCall(uri,"POST",{"q": PROTOCULTURE})
    except RestError as e:
        if e.status == 404: ...

    """
    if isinstance(errPath,str):
        errPath = [errPath]
    u = _usplit(uri)
    where = f"{method.upper()} {u.scheme}://{u.netloc}{u.path}"     ## no query string: it can hold keys
    data = None
    if body is not None:
        data = (body if isinstance(body,str) else dumps(body)).encode("utf-8")
    ctx = _ssl.create_default_context()

    force = False; reauthed = False; tries = 0
    while True:
        h = dict(headers or {})
        if auth:
            a = auth(force,authCtx)
            if a:
                h.update(a)
        force = False
        if data is not None:
            h["Content-Type"] = "application/json; charset=utf-8"
        req = _ureq.Request(uri,data=data,headers=h,method=method.upper())

        code = 0; msg = ""; ra = None; txt = None
        try:
            with _ureq.urlopen(req,timeout=timeout,context=ctx) as r:
                txt = r.read().decode("utf-8",errors="replace")
        except _uerr.HTTPError as e:
            code = e.code
            ra = e.headers.get("Retry-After") if e.headers else None
            try:
                msg = e.read().decode("utf-8",errors="replace")
            except Exception:
                msg = ""
            try:
                ej = loads(msg)
                for ep in errPath:
                    v = jsonPath(ej,ep)
                    if isinstance(v,str) and v:
                        msg = v
                        break
            except Exception:
                pass
            if not msg:
                msg = str(e.reason)
        except Exception as e:                  ## URLError, timeout, refused connection
            msg = str(getattr(e,"reason",e))

        if txt is not None:
            if raw or not txt.strip():
                return txt
            return loads(txt)

        ## 401: let auth refresh its token once
        if code == 401 and auth and not reauthed:
            reauthed = True; force = True
            continue

        ## 429 / 5xx / no response: back off and retry
        if (code == 0 or code == 429 or code >= 500) and tries < retry:
            tries += 1
            wait = min(30,2 ** tries)
            if ra and match(r"^\d+(\.\d+)?$",str(ra).strip()):
                wait = min(60,float(ra))
            ts(wait)
            continue

        c = str(code) if code else "no response"
        errLog("WARN",f"restCall: {where} -> {c}",msg)
        raise RestError(f"{where} -> {c}: {msg}",code)


def aiAsk(p:dict,prompt:str,system:str="",opts:dict=None,timeout:int=300) -> dict:
    """ Send one prompt to an AI provider through a provider profile, and get back
 the same result no matter which provider answered. Python mirror of MACROSS's
 powershell aiAsk (see "macrossHelp aiAsk" for the profile keys). Here the
 profile is a dict, and auth/body/parse are functions:

    auth(force,P) -> dict of headers      (or None for no auth)
    body(prompt,system,opts,P) -> request object
    parse(raw,out)                        (optional)

 Returns a dict: text, think, tokIn, tokOut, stop, seconds, provider, raw.
 Requests aren't retried. Every call is logged (provider, host, characters sent,
 tokens), never the prompt or reply. NOTE: site.ps1's aiRedact hook only applies
 to the powershell aiAsk.

 USAGE:

    P = {
        "name": "gateway", "base": "https://ai.corp.example", "path": "/v1/chat/completions",
        "model": "gpt-x", "key": "ai-gateway-Ab3dE9xQ2mPz",
        "auth": lambda force,P: {"Authorization": f"Bearer {kawamori(P['key'])}"},
        "body": lambda prompt,system,opts,P: {"model": P["model"], "messages":
                ([{"role":"system","content":system}] if system else []) +
                [{"role":"user","content":prompt}]},
        "text": "choices.0.message.content", "tokIn": "usage.prompt_tokens",
        "tokOut": "usage.completion_tokens", "stop": "choices.0.finish_reason",
        "err": "error.message"
    }
    r = aiAsk(P,"Summarize these findings: ...",system="You are a SOC analyst.")
    screenResultsForm(r["text"],header="AI summary")

    """
    opts = opts or {}
    body = p["body"](prompt,system,opts,p)
    errp = p.get("err") or ("error.message","error","message","detail")

    t0 = _mono()
    r = restCall(f"{p['base']}{p.get('path','')}","POST",body,auth=p.get("auth"),authCtx=p,
                 timeout=timeout,retry=0,errPath=errp)
    secs = _mono() - t0

    t = jsonPath(r,p.get("text"))
    out = {"text": "" if t is None else str(t)}
    for k in ("think","tokIn","tokOut","stop"):
        out[k] = jsonPath(r,p.get(k))
    out["seconds"] = secs
    out["provider"] = p.get("name")
    out["raw"] = r

    ## Models that put their reasoning inline in <think> tags
    m = match(r"(?s)^\s*<think>(.*?)</think>\s*(.*)$",out["text"])
    if m:
        out["think"] = m.group(1).strip(); out["text"] = m.group(2)
    if p.get("parse"):
        p["parse"](r,out)

    errLog("INFO",f"aiAsk: {p.get('name')} @ {_usplit(str(p['base'])).netloc}",
           f"sent {len(prompt) + len(system or '')} chars; tokens in/out {out['tokIn']}/{out['tokOut']}")
    return out


def psc(cc=None,cr=None) -> any:
    """ The psc function uses subfunctions of os.system() and os.popen() to
 execute any Windows commands that you might require. Send your arg as "cc"
 to simply execute a task; use "cr" instead if you need to save the result
 from the task.

 USAGE EXAMPLES:

    # Launch a powershell script with args, but won't save any outputs
    psc(cc='powershell.exe "filepath\\myscript.ps1" "argument 1"')

    # Return your AD enumeration as a usable object
    result = psc(cr='powershell.exe "get-aduser -filter *"')

    """
    if cc:
        system(cc)
    if cr:
        TASK = popen(cr)
        return TASK.read()


def findDF(val:any,lang:str=".*",emax:int=None,rtype:str=".*",exact:bool=False) -> list:
    """ Use this function to search for diamonds with matching MACROSS attributes. Matching
 diamonds are returned in a list that you can forward to the
 valkyrie() function.

 You can view attributes by looking at the third line of any MACROSS script.

 **This function only works when launched within MACROSS.

 OPTIONS:
    val   = The valtype attribute(s) to filter (required)
    lang  = The lang attribute to filter
    emax  = The evalmax attribute to filter
    rtype = The rtype attribute to filter
    exact = Force exact matches for valtype attributes


 EXAMPLES:

    # Retrive a list of powershell diamonds that perform Active-Directory lookups
    ad_diamonds = findDF(val='active directory',lang='powershell')

    # Retrive a list of diamonds with the exact .valtype "active directory computer lookups"
    pc_lookups = findDF(val='active directory computer lookups',lang='powershell',exact=True)

    # Retrieve a list of diamonds that can parse IOCs from threat-intel, and can accept 2 args, and
    # returns findings as a csv file, and can be written either in python or powershell
    ioc_diamonds = findDF(val='ioc,indicators',emax=2,rtype='csv')

    """

    ## The library is likely being used without MACROSS if LATTS is "False"
    if not LATTS or not val:
        return []

    res: list = []
    for t in LATTS:
        L = str(LATTS[t].lang)
        E = int(LATTS[t].evalmax)
        R = str(LATTS[t].rtype)
        N = str(LATTS[t].name)
        V = str(LATTS[t].valtype)
        me = False
        ml = rgx(lang,L)
        mr = rgx(rtype,R)
        if not emax or (emax and emax == E):
            me = True
        if ml and me and mr:
            if exact == True:
                if val == V:
                    res.append(N)
            elif rgx(val,V):
                res.append(N)

    return res


def _aprStrict() -> bool:
    """ Strict python checks on? (config key 'str' in the MACROSS environment, '1' or '0'; a
 missing value counts as strict, like powershell's confStrict_) """
    for d in (getenv("MACONF") or "").split(";"):
        k,_,v = d.partition("::")
        if k == "str" and v:
            try:
                return b64.b64decode(v).decode("utf-8").strip() != "0"
            except (ValueError,UnicodeDecodeError):
                return True
    return True


def _aprGate(diamond: str, fullpath: str) -> bool:
    """ Approval check for a python diamond launched with valkyrie() (the MACROSS menu uses
 powershell's aprGate_). An unapproved diamond (not in the config's 'apr' list) is refused
 if pyscan finds it can reach protected functions such as kawamori. The plugins it uses
 (corefuncs/plugins, approved in 'apl') are checked the same way (_aplGate). pyscan runs in
 its own isolated python process, so the calling diamond can't interfere with the check. """
    here = path.dirname(path.abspath(__file__))
    scanner = path.join(here,"pyscan.py")
    ## The checker files must match the hashes pinned in the signed validation.ps1 (powershell
    ## passes them in MACROSSPIN); if they don't, nothing is checked and python launches are refused
    pins = dict(x.split("=",1) for x in (getenv("MACROSSPIN") or "").split(";") if "=" in x)
    changed = []
    for fn in ("pyscan.py","macross.py"):
        try:
            with open(path.join(here,fn),"rb") as f:
                h = _sha256(f.read()).hexdigest().upper()
        except OSError:
            h = None
        if not h or pins.get(fn,"").upper() != h:
            changed.append(fn)
    strict = _aprStrict()
    if changed and not strict:
        errLog("WARN","MACROSS.diamondAudit",f"{', '.join(changed)} changed (does not match the hash pinned in "
               f"validation.ps1); {diamond} launched anyway (valkyrie; strict mode off)",f"file={fullpath}")
    elif changed:
        errLog("WARN","MACROSS.diamondAudit",f"BLOCKED python diamond {diamond} for {USR} (valkyrie): "
               f"{', '.join(changed)} changed (does not match the hash pinned in validation.ps1)",f"file={fullpath}")
        w(f"\n {diamond} was not launched: MACROSS's python files ({', '.join(changed)}) have changed. Notify the admin. ","k","y")
        return False
    try:
        r = run([MACPY or sys.executable,"-I","-B",scanner,"--gate",fullpath],
                stdin=DEVNULL,capture_output=True,text=True,encoding="utf-8",errors="replace",
                creationflags=NOCON)
        g = loads(r.stdout)
    except (OSError,ValueError) as e:
        g = {"run":False,"approved":False,"sha256":None,"why":[f"could not be checked: {e}"]}
    x = f"sha256={g.get('sha256')}\tfile={fullpath}"
    if g.get("approved"):
        errLog("INFO","MACROSS.diamondAudit",f"Approved python diamond {diamond} launched by {USR} (valkyrie)",x)
        return _aplGate(diamond,g.get("plugins") or [],strict)
    if not g.get("run") and not strict:
        why = [str(y) for y in (g.get("why") or [])]
        errLog("WARN","MACROSS.diamondAudit",f"Unapproved python diamond {diamond} launched by {USR} "
               f"(valkyrie; can reach protected functions; strict mode off)",x,"why=" + "; ".join(why))
        return _aplGate(diamond,g.get("plugins") or [],strict)
    if not g.get("run"):
        why = [str(y) for y in (g.get("why") or [])]
        errLog("WARN","MACROSS.diamondAudit",f"BLOCKED unapproved python diamond {diamond} for {USR} (valkyrie)",
               x,"why=" + "; ".join(why))
        w(f"\n {diamond} is not approved for accessing core functions. Notify the admin for approval. ","k","y")
        for y in why[:5]:
            w(f"   {y}","y")
        return False
    errLog("WARN","MACROSS.diamondAudit",f"Unapproved python diamond {diamond} launched by {USR} (valkyrie; no protected functions found)",x)
    return _aplGate(diamond,g.get("plugins") or [],strict)


def _aplGate(diamond: str, plg: list, strict: bool) -> bool:
    """ The unapproved plugins a diamond uses, from pyscan's gate ({file, sha256, protect, why};
 approved ones aren't listed). Any that can reach protected functions blocks the launch in
 strict mode (like powershell's aplGate_); the others are logged. """
    bad = []
    for p in plg:
        f = str(p.get("file"))
        nm = path.basename(f)
        x = f"sha256={p.get('sha256')}\tfile={f}"
        why = [str(y) for y in (p.get("why") or [])]
        if not p.get("protect"):
            errLog("WARN","MACROSS.pluginAudit",f"Unapproved python plugin {nm} used by {diamond} for {USR} (valkyrie; no protected functions found)",x)
        elif not strict:
            errLog("WARN","MACROSS.pluginAudit",f"Unapproved python plugin {nm} used by {diamond} for {USR} "
                   f"(valkyrie; can reach protected functions; strict mode off)",x,"why=" + "; ".join(why))
        else:
            errLog("WARN","MACROSS.pluginAudit",f"BLOCKED unapproved python plugin {nm} used by {diamond} for {USR} (valkyrie)",
                   x,"why=" + "; ".join(why))
            bad.append((nm,why))
    if bad:
        w(f"\n {diamond} was not launched: it uses plugins that are not approved for accessing core functions. Notify the admin for approval. ","k","y")
        for nm,why in bad[:5]:
            w(f"   {nm}: {'; '.join(why[:2])}","y")
        return False
    return True


def valkyrie(Diamond:str=None,Caller:str=None,Protoculture:any=None,Spiritia:any=None,response:bool=False) -> any:
    """
######################################################################################
####   PYTHON COLLAB ~~~~~~~~~~~IMPORTANT!!!!!!~~~~~~~~~~~~~~~  ######################
######################################################################################
## If you want your MACROSS powershell scripts to be able to respond to python requests,
## you **MUST** include this parameter check at the start of your powershell script to
## ensure it can run as expected (an optional $spiritia param can accept another value
## as well):
##
##          param( [string]$pythonsrc=$null )     ## You can also include any other params needed
##          if( $pythonsrc -ne $null ){
##              $Global:CALLER = $pythonsrc
##              foreach( $core in gci "$PSScriptRoot\\..\\corefuncs\\*.ps1" |
##                Where-Object{$_.Name -ne 'configurations.ps1'}){
##                     . $core.fullname
##                  }
##              spaceFold
##          }
##
## The "spaceFold" powershell function will load all of the required resources
## in a new, temporary session outside of your current MACROSS session.
######################################################################################

 The python "collab" function writes your PROTOCULTURE value to a ".vf1"
 file in the GBIO folder for the powershell script to read and write its results to.

 **This function only works when launched within MACROSS.

 OPTIONS
    Diamond            = the name of the script you're calling
    Caller          = the name of your script
    Protoculture    = the value that needs to be investigated/enriched (global PROTOCULTURE)
    Spiritia       = "alt param", if the script you send Protoculture to can accept an
                        addition arg/parameter, set it here
    response        = set True if you're only writing data to the PROTOCULTURE.vf1 file
                    for diamonds to read from, and not requesting them to send data back

 USAGE:
 If the PROTOCULTURE.vf1 file's "result" field is "PS_", then the "target" field is meant
 to be python's PROTOCULTURE value. You can retrieve a dict of the file's contents by
 calling the function without any arguments:

        c = valkyrie()
        c['caller']
        c['target']
        c['result']  ## If 'result' == "WAITING", the 'target' field should be your
                     ## PROTOCULTURE value.
                     ## If 'result' == "PS_", valkyrie will swap 'target' & 'result' for you, as
                     ## powershell added its PROTOCULTURE response to the initial target field

 After processing the PROTOCULTURE value, write your results for powershell to retrieve:

        valkyrie(Protoculture=<script results>,response=True)

 To pass values for powershell to process and send back to your python script:

        diamond = <the name of the powershell script>
        caller = "MyScript"
        protoculture = "some ioc value"
        valkyrie(Diamond=diamond, Caller=caller, Protoculture=protoculture, spiritia="optional param")

 where Diamond is the powershell script you're calling (no extension), Caller is the name of
 your python script, and Protoculture is the value you need powershell to evaluate. You can
 also send an additional parameter (spiritia=) if the powershell script accepts one.

 The macross function "findDF()" can help you find scripts for forwarding any
 PROTOCULTURE values to.

 "corefuncs\\pycross\\gbio\\PROTOCULTURE.vf1" is a json file that contains the key-values
 "Caller.target" (the PROTOCULTURE value) and "Caller.result". If the powershell script has a
 response for your python script, it will be written to the "Caller.result" field of
 PROTOCULTURE.vf1, where this function will retrieve it and forward it to your script.

 The PROTOCULTURE.vf1 file will remain the default PROTOCULTURE value in MACROSS until
 you delete it from the menu by entering "terminate", or exit MACROSS.

 All t800 files are deleted at startup and exit, so if you want to keep persistent files in
 this directory, change the extension to anything other than ".vf1"

    """

    ## The library is likely being used without MACROSS if GBIO is "False"
    if not GBIO:
        return None

    ## Create new or update existing PROTOCULTURE.vf1 file
    def writeProto_(sc:dict=None,pf:str=sc_file) -> None:
        with open(pf,"w") as o:
            o.write(dumps(sc))

    # Read an existing PROTOCULTURE.vf1 file. Both powershell and python valkyrie write the
    # same layout: "target" is the value to process, "result" is "WAITING" until the called
    # diamond writes its response there.
    def readProto_(pf=sc_file) -> dict:
        target_pairs: dict = {"caller":None,"target":None,"result":None,"spiritia":None}
        try:
            with open(pf,encoding="utf-8-sig") as d:
                read_proto = load(d)
        except (OSError,ValueError):
            return target_pairs

        if isinstance(read_proto,dict):
            for k in target_pairs:
                target_pairs[k] = read_proto.get(k)

        return target_pairs

    ## Make sure we can define the .vf1 file's primary index
    vemsg = "Missing required Caller value!"
    if Caller:
        use_caller = Caller
    elif CALLER:
        use_caller = CALLER
    elif Protoculture:
        errLog("ERROR","MACROSS.valkyrie",vemsg)
        raise ValueError(vemsg)
        return


    if not Diamond and not Protoculture:
        if ispath(sc_file,p='file'):
            return readProto_()
        else:
            return False

    ## Writing a response (no Diamond): a Diamond to call always launches, even if an old
    ## PROTOCULTURE.vf1 is still there
    elif Protoculture and not Diamond and ispath(sc_file,p="file"):
        protoculture = readProto_(sc_file)
        c = protoculture["caller"]
        ## Give priority to existing Caller value if different from the ID in the .vf1 file
        if c != use_caller:
            c = use_caller
        protoculture["result"] = Protoculture
        writeProto_(sc=protoculture)
        return

    else:
        if not Diamond:
            Diamond = use_caller
        L = LATTS[Diamond].lang
        R = LATTS[Diamond].rtype
        fullpath = LATTS[Diamond].fname     # The MACROSS script to collaborate with
        chdir(MACROOT)
        empty = "WAITING"   # This lets python know whether or not powershell writes results to PROTOCULTURE.vf1
        pr: list = []       # Create the contents to write into PROTOCULTURE.vf1 file


        if type(Protoculture) == list:
            for P in Protoculture:
                pr.append(f"[{P}]")
        elif type(Protoculture) == dict:
            for P in Protoculture.keys():
                pr.append("{\""+f"{P}\":\"{Protoculture[P]}\""+"}")
        else:
            del pr
            pr = str(Protoculture)

        if response:
            target = empty
            result = pr
        else:
            target = pr
            result = empty
        protoculture = {"caller":use_caller,"target":target,"result":result,"spiritia":Spiritia}
        writeProto_(sc=protoculture)

        # When only writing a response to other scripts' valkyrie calls, quit here
        if response:
            return

        # Make sure any env updates carry over
        if getenv("MACONF"):
            environ["MACONF"] = getenv("MACONF")
        if getenv("MACROSS"):
            environ["MACROSS"] = getenv("MACROSS")


        # Launching a MACROSS script from python requires a brand new session
        ## Build the command as an argument list so paths/values with spaces or shell
        ## characters are passed through intact
        if L == 'powershell':
            exe = "powershell.exe" if PSVER < 7 else "pwsh.exe"
            call = [exe,"-NoProfile","-File",fullpath,"-pythonsrc",str(use_caller)]
            if Spiritia is not None:
                call += ["-spiritia",str(Spiritia)]
        else:
            ## Same approval check as the MACROSS menu (powershell's aprGate_)
            if not _aprGate(Diamond,fullpath):
                return False
            call = [MACPY or sys.executable,fullpath]
            if Spiritia is not None:
                call.append(str(Spiritia))
            environ["PROTOCULTURE"] = protoculture["target"] if isinstance(protoculture["target"],str) else dumps(protoculture["target"])
            environ["CALLER"] = use_caller
        run(call)

        res = readProto_()

        if res.get("result") and res["result"] != empty:
            return res["result"]
        else:
            return False

## getFile() definition
## Tkinter works best, but won't work if we use portable environments
if not nokinter:

    def getFile(filter:str='all',opendir:str="C:\\",folder:bool=False):
        """ The getFile() function opens a dialog window for users to select a file.

    OPTIONS
    opendir: the default directory to being selection search. Default is "C:\\"

    folder: set to True if you need users to only select a folder path

    filter: limit user selections to type of file
        'all' = All filetypes (default)
        'csv' = Comma-separated value format
        'doc' = pdf, doc, docx, rtf files
        'dox' = Microsoft Word formats
        'exe' = Executables
        'msg' = Saved email messages
        'mso' = All common Microsoft Office formats
        'pdf' = pdf files
        'ppt' = Microsoft Powerpoint formats
        'scr' = Common script types
        'txt' = Plaintext .txt files
        'web' = htm, html, css, js, json, aspx, php files
        'xls' = Microsoft Excel formats
        'zip' = zip, gz, 7z, jar, rar files

        You can send another file extension as a filter for custom file types, if
        necessary.

    USAGE:

        FOLDER_PATH = getFile(folder=True,opendir='directory\\to\\file')
        PDFDOC = getFile(opendir='directory\\to\\file',filter='pdf')
        ZIPFILE = getFile(filter='zip')
        REPORT = getFile(filter='dox')

        # Send any custom extension filter:
        XYZ_FILE = getFile(filter='xyz')

        """
        ft = {
            'all':(("All files", "*.*"),("All files", "*.*")),
            'csv':(("Comma-Separated Document", "*.csv"),("Comma-Separated Document", "*.csv")),
            'custom':(("Custom Filetype", f"*.{filter}"),("Custom Filetype", f"*.{filter}")),
            'doc':(("Document Types", "*.docx"),("Document Types", "*.doc"),("Document Types", "*.rtf"),("Document Types", "*.pdf"),\
                ("Document Types", "*.xls"),("Document Types", "*.xlsx")),
            'dox':(("MS Word Doc", "*.docx"),("MS Word Doc", "*.doc")),
            'exe':(("Executables", "*.exe"),("Executables", "*.exe")),
            'msg':(("Email message", "*.msg"),("Email message", "*.msg")),
            'mso':(("Microsoft Office", "*.doc"),("Microsoft Office", "*.docx"),("Microsoft Office", "*.xls"),("Microsoft Office", "*.xlsx"),\
                ("Microsoft Office", "*.one"),("Microsoft Office", "*.ppt"),("Microsoft Office", "*.pptx"),("Microsoft Office", "*.accdb"),
                ("Microsoft Office", "*.accde"),("Microsoft Office", "*.ost"),("Microsoft Office", "*.pst")),
            'pdf':(("Portable Document Format", "*.pdf"),("Portable Document Format", "*.pdf")),
            'ppt':(("MS Powerpoint", "*.pptx"),("MS Powerpoint", "*.ppt")),
            'scr':(("Script files", "*.ps1"),("Script files", "*.psm"),("Script files", "*.py"),("Script files", "*.pyc"),\
                ("Script files", "*.pyd"),("Script files", "*.bat"),("Script files", "*.lua"),("Script files", "*.js")),
            'txt':(("Text files", "*.txt"),("Text files", "*.txt")),
            'web':(("Web Files", "*.html"),("Web Files", "*.htm"),("Web Files", "*.css"),("Web Files", "*.js"),("Web Files", "*.aspx"),\
                ("Web Files", "*.php"),("Web Files", "*.json")),
            'xls':(("Excel Spreadsheet", "*.xlsx"),("Excel Spreadsheet", "*.xls")),
            'zip':(("Compressed", "*.zip"),("Compressed", "*.rar"),("Compressed", "*.7z"),("Compressed", "*.tar"),("Compressed", "*.gz"),\
                ("Compressed", "*.jar"))
        }
        Tk().withdraw()
        FT = ft[filter]
        selection = None
        if folder:
            selection = aod(initialdir=opendir)
        else:
            if filter not in ft.keys():
                FT = ft['custom']
            selection = aof(initialdir=opendir,filetypes=FT)
        return selection

else:
    def getFile(opendir="C:\\", filter='all', folder:bool=False) -> str:
        """
        Open a native Windows file/folder dialog to select a filepath. This function is
        no longer able to use tkinter, so it is a bit buggy.

        OPTIONS
        opendir: the default directory to begin selection. Default is "C:\\"
        folder: True -> select folder; False -> select file
        filter: restrict file selection* ->
            'all', 'csv', 'doc', 'dox', 'exe', 'msg', 'mso',
            'pdf', 'ppt', 'scr', 'txt', 'web', 'xls', 'zip', 'custom'

            *Selecting an M$ office format like 'xls' filters on both the modern and
                legacy formats, e.g. 'xls' and 'xlsx'
            *doc vs. dox: 'doc' filters for all common document types, including pdf, xls
                & rtf; 'dox' filters specifically for M$ Word .doc and .docx
            *web: filters for filetypes commonly associated with web servers, e.g. html,
                php, json, css, etc.
            *scr: filters for common script types like ps1, py, js, lua, etc.
            *custom: lets you filter for a single custom/irregular filetype


        USAGE EXAMPLES:
        # Select a pdf document
        pdf_doc = getFile(opendir="C:\\Users\\bob\\Desktop", filter="pdf")

        # Select a folder
        folder_path = getFile(folder=True, opendir="C:\\Temp")

        # Custom extension
        xyz_file = getFile(filter="xyz")
        """


        if folder:
            BIF_RETURNONLYFSDIRS = 0x0001
            BIF_NEWDIALOGSTYLE = 0x0040
            """
            class FolderInfo(ctypes.Structure):
                _fields_ = [
                    ("hwndOwner", ctypes.wintypes.HWND),
                    ("pidlRoot", ctypes.c_void_p),
                    #("pszDisplayName", ctypes.c_wchar_p),
                    ("pszDisplayName", ctypes.c_wchar_p * 260),
                    ("lpszTitle", ctypes.c_wchar_p),
                    ("ulFlags", ctypes.c_uint),
                    ("lpfn", ctypes.c_void_p),
                    ("lParam", ctypes.c_void_p),
                    ("iImage", ctypes.c_int),
                ]
            def browse_for_folder(title):
                SHBrowseForFolder = ctypes.windll.shell32.SHBrowseForFolderW
                SHGetPathFromIDList = ctypes.windll.shell32.SHGetPathFromIDListW
                bi = FolderInfo()
                bi.hwndOwner = None
                bi.pidlRoot = None
                bi.pszDisplayName = buf
                bi.lpszTitle = title
                bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE
                pidl = SHBrowseForFolder(ctypes.byref(bi))
                if pidl:
                    SHGetPathFromIDList(pidl, buf)
                    return buf.value
                return None
            return browse_for_folder("Select Folder")
            """
            def browse_for_folder(title="Select Folder"):
                MAX_PATH = 260
                buf = ctypes.create_unicode_buffer(MAX_PATH)

                class FolderInfo(ctypes.Structure):
                    _fields_ = [
                        ("hwndOwner", wintypes.HWND),
                        ("pidlRoot", ctypes.c_void_p),
                        ("pszDisplayName", wintypes.LPWSTR),  ## POINTER
                        ("lpszTitle", wintypes.LPCWSTR),
                        ("ulFlags", wintypes.UINT),
                        ("lpfn", ctypes.c_void_p),
                        ("lParam", ctypes.c_void_p),
                        ("iImage", ctypes.c_int),
                    ]

                bi = FolderInfo()
                bi.hwndOwner = None
                bi.pidlRoot = None
                bi.pszDisplayName = ctypes.cast(buf, wintypes.LPWSTR)  ## <-- THIS IS REQUIRED
                bi.lpszTitle = title
                bi.ulFlags = 0x0001 | 0x0040  ## BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE

                pidl = ctypes.windll.shell32.SHBrowseForFolderW(ctypes.byref(bi))
                if not pidl:
                    return None

                ctypes.windll.shell32.SHGetPathFromIDListW(pidl, buf)
                return buf.value

            return browse_for_folder()


        ## File filters
        ft = {
            'all': "All Files\0*.*\0",
            'csv': "Comma-Separated Files\0*.csv\0",
            'custom': f"Custom Files\0*.{filter}\0",
            'doc': "Documents\0*.docx;*.doc;*.pdf;*.rtf;*.xls;*.xlsx\0",
            'dox': "MS Word\0*.docx;*.doc\0",
            'exe': "Executables\0*.exe\0",
            'msg': "Email Messages\0*.msg\0",
            'mso': "Microsoft Office\0*.doc;*.docx;*.xls;*.xlsx;*.ppt;*.pptx;*.one;*.accdb;*.accde;*.ost;*.pst\0",
            'pdf': "PDF Files\0*.pdf\0",
            'ppt': "PowerPoint\0*.pptx;*.ppt\0",
            'scr': "Scripts\0*.ps1;*.psm;*.py;*.pyc;*.pyd;*.bat;*.lua;*.js\0",
            'txt': "Text Files\0*.txt\0",
            'web': "Web Files\0*.html;*.htm;*.css;*.js;*.aspx;*.php;*.json\0",
            'xls': "Excel Files\0*.xls;*.xlsx\0",
            'zip': "Compressed\0*.zip;*.rar;*.7z;*.tar;*.gz;*.jar\0"
        }

        file_filter = ft.get(filter, f"Custom Files*.{filter}")
        buffer = ctypes.create_unicode_buffer(260)

        ## This method sucks ass...
        class FilenameInfo(ctypes.Structure):
            _fields_ = [
                ("lStructSize", wintypes.DWORD),
                ("hwndOwner", wintypes.HWND),
                ("hInstance", wintypes.HINSTANCE),
                ("lpstrFilter", wintypes.LPCWSTR),
                ("lpstrCustomFilter", wintypes.LPWSTR),
                ("nMaxCustFilter", wintypes.DWORD),
                ("nFilterIndex", wintypes.DWORD),
                ("lpstrFile", wintypes.LPWSTR),
                ("nMaxFile", wintypes.DWORD),
                ("lpstrFileTitle", wintypes.LPWSTR),
                ("nMaxFileTitle", wintypes.DWORD),
                ("lpstrInitialDir", wintypes.LPCWSTR),
                ("lpstrTitle", wintypes.LPCWSTR),
                ("Flags", wintypes.DWORD),
                ("nFileOffset", wintypes.WORD),
                ("nFileExtension", wintypes.WORD),
                ("lpstrDefExt", wintypes.LPCWSTR),
                ("lCustData", wintypes.LPARAM),
                ("lpfnHook", wintypes.LPVOID),
                ("lpTemplateName", wintypes.LPCWSTR),
                ("pvReserved", wintypes.LPVOID),
                ("dwReserved", wintypes.DWORD),
                ("FlagsEx", wintypes.DWORD)
            ]

        ofn = FilenameInfo()
        ofn.lStructSize = ctypes.sizeof(ofn)
        ofn.lpstrFilter = file_filter
        ofn.lpstrFile = ctypes.cast(buffer, wintypes.LPWSTR) #buffer
        ofn.nMaxFile = len(buffer)
        ofn.lpstrInitialDir = opendir
        ofn.Flags = 0x00080000 | 0x00001000  ## OFN_EXPLORER | OFN_FILEMUSTEXIST

        if ctypes.windll.comdlg32.GetOpenFileNameW(ctypes.byref(ofn)):
            return buffer.value
        return None


def screenResults(A='endr',B=None,C=None,display=False) -> None:
    """ Print strings to screen in 1, 2 or 3 columns.

 Each string value is optional, and will be written to screen in separate
 rows & columns. (Your mileage may vary depending on the strings that get passed
 in; I sometimes get a display with broken columns. It usually works pretty well,
 though. Feel free to play with the math, since I suck at it)

 You can send the first letter of a color ("k" for black) and "~" to colorize
 text, for example "c~Value" to write "Value" in cyan.

 Formatting options: (c)yan, blac(k), (b)lue, (r)ed, (y)ellow, (w)hite, (m)agenta,
 and (ul) for underline.

 Note that adding formatting or colors to text can sometimes cause the columns
 to break. This isn't quite a 1-for-1 translation from the powershell version.

 To finish your outputs, call the function again without any values to
 write the closing row boundary.

 OPTIONS
    A = Creates a single column of wrapped text
    B = Creates two columns of wrapped text, if used with A
    C = Creates three columns of wrapped text, if used with A and B



 EXAMPLE: Write 3 columns, with the second column in green:

    screenResults(headerstring1,headerstring2,headerstring3)
    screenResults(string1,f"g~{string2}",string3)
    screenResults()

"""
    if display:
        return reString('7465726D696E61746F72','h')

    SEP = chr(9553)
    HB = chr(8801)
    TOTAL = 92                              ## Full row width, borders included
    BORDER = SEP + (HB * (TOTAL - 2)) + SEP

    if A == 'endr':
        w(BORDER,'g')
        return

    ## Text widths per layout
    WIDTHS = {1: [88],2: [23,62],3: [23,31,28]}

    ## Strip a leading color tag like "g~" or "ul~"; returns (text, tag)
    def splitColor_(text):
        m = match(r'([a-z]{1,2})~',text,IGNORECASE)
        if m:
            return text[m.end():],m.group(1).lower()
        return text,None

    def genBlocks_(text,width):
        text = ' '.join(str(text).split())
        lines = textwrap.wrap(text,width,
                              break_long_words=True,
                              break_on_hyphens=False)
        return lines or ['']

    ## Write text without a newline, optionally colorized
    def out_(text,tc=None):
        if tc is not None and tc in fcolor:
            print(fcolor[tc] + text + fcolor['rs'],end='')
        else:
            print(text,end='')

    if B is None:
        C = None
    columns = [splitColor_(t) for t in (A,B,C) if t is not None]
    n = len(columns)
    widths = WIDTHS[n]
    blocks = [genBlocks_(text,wd) for (text,_),wd in zip(columns,widths)]

    offsets = [0] * n
    if n == 2:
        ct1,ct2 = len(blocks[0]),len(blocks[1])
        if ct1 != ct2:
            longer,shorter = max(ct1,ct2),min(ct1,ct2)
            if shorter == 1:
                middle = ceil(longer / 2) - 1
            else:
                middle = ceil(longer / shorter) - 1
            offsets[0 if ct1 < ct2 else 1] = middle

    rows = max(len(bl) + off for bl,off in zip(blocks,offsets))

    """
    Outputs will get formatted to screen based on:
        -how many values got passed in (1, 2, or 3)
        -how many words are in each output
        -which outputs have the most words in them
        -I hate math
    """

    w(BORDER,'g')
    for i in range(rows):
        for (bl,off,wd,(_,tc)) in zip(blocks,offsets,widths,columns):
            j = i - off
            text = bl[j] if 0 <= j < len(bl) else ''
            out_(SEP,'g')
            out_(' ')
            out_(text,tc)
            out_(' ' * (wd - len(text) + 1))   ## Pad to exact width + trailing space
        w(SEP,'g')



def screenResultsForm(text:str="",images:any=None,header:str="MACROSS results",
                      fmt:str="auto",chats:bool=False,root:str=None) -> bool:
    """ Show formatted text (markdown) and/or images such as graphs in a window.

 This hands your content to MACROSS's powershell screenResultsForm function, so it
 looks and behaves exactly the same, and needs no tkinter or other GUI libraries
 (it works with the portable python environment). Type "debug" in the main menu and
 view screenResultsForm's help for the full list of supported markdown.

 The window blocks your script until the user closes it. If powershell can't open
 a window (e.g. no desktop session), it writes the text to the console instead. If
 powershell itself can't run, this function prints the text and returns False.

 SAFE FOR UNTRUSTED OUTPUT (e.g. AI/LLM replies): nothing is rendered as HTML, no
 scripts run, links are not clickable, and images are never downloaded.

 Parameters:
    text    the text to show; markdown is formatted
    images  one or a list of: file paths, bytes, or base64 strings (including
            "data:image/png;base64,..." as returned by many AI APIs)
    header  the window title
    fmt     "auto" (detects markdown), "markdown", or "text" (show as-is in a
            monospace font, for already-aligned CLI output)
    chats   True opens the saved .chat file browser instead (other args ignored
            except header and root)
    root    folder for the chats browser; default is OUTFILES

 USAGE EXAMPLES:

    # Show an AI response
    macross.screenResultsForm(reply,header="Triage summary")

    # Show a graph your script saved, with a caption
    macross.screenResultsForm("## Logons by hour",images=f"{macross.OUTFILES}\\logons.png")

    # Show an image an API returned as base64, next to its explanation
    macross.screenResultsForm(resp["text"],images=resp["image_b64"],header="Analysis")

    # Show CLI output exactly as-is
    macross.screenResultsForm("\\n".join(raw_lines),fmt="text")

    # Browse saved chats
    macross.screenResultsForm(chats=True)

    """
    if fmt not in ("auto","markdown","text"):
        fmt = "auto"
    text = "" if text is None else str(text)

    ## display.ps1 sits one folder above this library (corefuncs\pycross\..), which
    ## also works when this library is imported outside of a MACROSS session
    display = path.join(path.dirname(path.dirname(path.abspath(__file__))),"display.ps1")
    exe = "pwsh.exe" if (PSVER and PSVER >= 7) else "powershell.exe"

    def fallback_(why):
        w(f" A window could not be opened ({why}); showing the text here instead.","y")
        if text:
            print(sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]","",text))
        return False

    ## Everything goes to powershell in one UTF-8 JSON file, so there are no command-line
    ## length limits or quoting problems with model output
    base = TMP if (TMP and ispath(TMP)) else None
    work = tempfile.mkdtemp(prefix="srf_",dir=base)
    try:
        imgs = []
        if images is not None:
            if isinstance(images,(str,bytes,bytearray)):
                images = [images]
            for n,img in enumerate(images,1):
                if img is None:
                    continue
                if isinstance(img,(bytes,bytearray)):
                    f = path.join(work,f"image{n}.bin")
                    with open(f,"wb") as o:
                        o.write(bytes(img))
                    imgs.append({"k":"bytes","v":f})
                elif isinstance(img,str) and len(img) < 260 and path.isfile(img):
                    imgs.append({"k":"path","v":path.abspath(img)})
                else:
                    ## base64 (or anything else); powershell reports what it can't read
                    f = path.join(work,f"image{n}.b64")
                    with open(f,"w",encoding="utf-8") as o:
                        o.write(str(img))
                    imgs.append({"k":"b64","v":f})

        manifest = path.join(work,"srf.json")
        with open(manifest,"w",encoding="utf-8") as o:
            o.write(dumps({"text":text,"header":str(header or "MACROSS results"),"format":fmt,
                           "chats":bool(chats),"root":str(root or OUTFILES or ""),
                           "outfiles":str(OUTFILES or ""),"images":imgs}))

        ## srfChild_ (display.ps1) reads the manifest, shows the window in this process and
        ## exits non-zero on failure; a crash also gives a non-zero code, so python falls back
        ## (no [Console]::OutputEncoding change: it would alter the shared console's code page,
        ## which switches legacy conhost to a raster font; powershell's host writes Unicode anyway)
        cmd = (f"try{{ . {_psq(display)} }}catch{{ [Console]::Error.WriteLine($_.Exception.Message); exit 1 }}; "
               f"srfChild_ {_psq(manifest)}")

        ## -STA: WinForms and the clipboard ("Copy text") need a single-threaded apartment.
        ## stdout is not captured, so powershell's own console fallback still reaches the user.
        con = _conState()
        try:
            r = run([exe,"-NoProfile","-NonInteractive","-STA","-Command",cmd],
                    stderr=PIPE,text=True,encoding="utf-8",errors="replace")
        except OSError as e:
            _conRestore(con,"screenResultsForm")
            errLog("WARN","MACROSS.screenResultsForm()",f"Could not start {exe}: {e}")
            return fallback_(f"could not start {exe}")
        _conRestore(con,"screenResultsForm")
        if r.returncode != 0:
            err = (r.stderr or "unknown error").strip()
            errLog("WARN","MACROSS.screenResultsForm()",err)
            return fallback_(err)
        return True
    finally:
        rmtree(work,ignore_errors=True)




def gerwalk(v,action='b',encd='utf8') -> str:
    """ This is the same as MACROSS's powershell function 'gerwalk'. Your
 first argument is the encoded string you want to de/encode, and your
 second arg (action=) will be:

    'b' if decoding base64 (default action), or
    'h' if decoding hexadecimal, or
    'eb' if encoding to base64, or
    'eh' if encoding to hexadecimal.

 Unlike the powershell function, this function does NOT write to
 "dyrl_PT", it just returns your processed string.

 You can pass an optional arg encd= to specify the out-encoding (ascii,
 ANSI, etc.; default is UTF-8).

 Usage:
    PLAINTEXT       = gerwalk(base64string)
    PLAINTEXTASCII  = gerwalk(base64string,encd='ascii')
    PLAINTEXT       = gerwalk(hexstring,action='h')
    HEX             = gerwalk('plaintext',action='eh')
    BASE64          = gerwalk('plaintext',action='eb')

    """
    newval = None
    if action == 'b':
        newval = b64.b64decode(v)
        newval = newval.decode(encd)
    elif action == 'h':
        if search('0x',v):
            v = sub('0x','',v)
        if search(' ',v):
            v = sub(' ','',v)
        newval = bytes.fromhex(v).decode(encd)
    elif action == 'eb':
        newval = str(b64.b64encode(v.encode()).decode())
    elif action == 'eh':
        newval = ''
        for b in v:
            hb = "{0:02x}".format(ord(b)).upper()
            newval = newval + hb

    return newval



