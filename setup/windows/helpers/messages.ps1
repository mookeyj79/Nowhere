# =============================================================================
#  messages.ps1: everything Nowhere's scripts print, and their log (dot-sourced,
#  never run). messages.sh is its twin. Plain ASCII, and nothing newer than
#  Windows PowerShell 5.1.
#
#    Say <text>      [*] green    progress and results
#    Warn <text>     [!] yellow   worth knowing; nothing you asked for failed
#    Fail <text>     [X] red      something failed
#    Trace <text>    [D] cyan     to the log; on screen too with NOWHERE_DEBUG=1
#
#    Invoke-Logged <text> <script block> [-OkCodes 0,5] [-Module] [-Optional] [-Reason <script block>]
#      One line for one command: "[*] <text>...done." Its output goes to the log
#      only. It failed when it threw or ended with another exit code: the line is
#      then "[X] <text>...failed (exit N).", with the last lines of its output and
#      the log's path below. Returns $true or $false.
#      -Module   100 is "Already latest." and 101 "Not installed.", not failures
#      -Optional its failure doesn't fail the script: a [!], not an [X]
#      -Reason   gets the output and the exit code, and answers with why it
#                failed, or nothing when it didn't
#
#    Invoke-Step <title> <script>
#      Run one step. One that had nothing to do says nothing itself, so its one
#      line comes from here. Its exit code is in $LASTEXITCODE.
#
#    Show-Line <line>   print a line another process wrote, colored by its marker
#
#    Open-Log <name> [<what runs>]
#      Start this run's part of <name>.log, in %LOCALAPPDATA%\nowhere (elsewhere
#      ~/.local/state/nowhere), and set NOWHERE_LOG. At 5 MB the log becomes
#      <name>.log.1; .1 to .5 are kept.
#
#  Only the marker has a color, one of the terminal's own sixteen; with NO_COLOR
#  set, or output that isn't a terminal, there is none. A log that can't be
#  written never stops anything.
# =============================================================================

$script:MarkerColors = @{ '*' = 'Green'; '!' = 'Yellow'; 'X' = 'Red'; '?' = 'Magenta'; 'D' = 'Cyan' }

function Write-Marker([string]$Sign) {
    if ($env:NO_COLOR) { Write-Host -NoNewline "[$Sign]" }
    else { Write-Host -NoNewline -ForegroundColor $script:MarkerColors[$Sign] "[$Sign]" }
}
function Write-LogText([string]$Text) {
    if (-not $env:NOWHERE_LOG) { return }
    try { [IO.File]::AppendAllText($env:NOWHERE_LOG, "$Text`n") } catch { $null = $_ }
}
function Write-Message([string]$Sign, [string]$Text) {
    $global:NowhereSaid = $true
    Write-LogText "[$Sign] $Text"
    Write-Marker $Sign
    Write-Host " $Text"
}
function Say([string]$Text) { Write-Message '*' $Text }
function Warn([string]$Text) { Write-Message '!' $Text }
function Fail([string]$Text) { Write-Message 'X' $Text }
function Trace([string]$Text) {
    if ($env:NOWHERE_DEBUG -eq '1') { Write-Message 'D' $Text } else { Write-LogText "[D] $Text" }
}
function Show-Line([string]$Line) {
    if ($Line -match '^\[([*!XD])\] (.*)$') {
        if ($Matches[1] -eq 'D') { Trace $Matches[2] } else { Write-Message $Matches[1] $Matches[2] }
    } else {
        Write-LogText $Line
        Write-Host $Line
    }
}

function Open-Log([string]$Name, [string]$What = $Name) {
    if ($env:NOWHERE_LOG) { return }        # a script that another one runs
    $userHome = if ($env:NOWHERE_TEST_HOME) { $env:NOWHERE_TEST_HOME } else { $HOME }
    $dir = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'nowhere' }
           elseif ($env:XDG_STATE_HOME) { Join-Path $env:XDG_STATE_HOME 'nowhere' }
           else { Join-Path $userHome '.local/state/nowhere' }
    $log = Join-Path $dir "$Name.log"
    $max = if ($env:NOWHERE_LOG_MAX) { [long]$env:NOWHERE_LOG_MAX } else { 5MB }
    try {
        $null = [IO.Directory]::CreateDirectory($dir)
        if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -ge $max) {
            foreach ($n in 4, 3, 2, 1) {
                if (Test-Path -LiteralPath "$log.$n") { Move-Item -LiteralPath "$log.$n" -Destination "$log.$($n + 1)" -Force -ErrorAction Stop }
            }
            Move-Item -LiteralPath $log -Destination "$log.1" -Force -ErrorAction Stop
        }
        [IO.File]::AppendAllText($log, "`n=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $What ===`n")
        # %LOCALAPPDATA% is already yours alone
        if ($env:OS -ne 'Windows_NT') { & chmod 700 $dir; & chmod 600 $log }
        $env:NOWHERE_LOG = $log
    } catch { Warn "Can't write $log, so this run has no log" }
}

# The line is shown while the command runs only on a terminal, where it can be finished later
function Test-LiveLine {
    if ($env:NOWHERE_DEBUG -eq '1' -or $env:NOWHERE_LIVE -eq '0') { return $false }
    -not [Console]::IsOutputRedirected
}

function Invoke-Logged {
    param(
        [Parameter(Mandatory, Position = 0)] [string]$loggedText,
        [Parameter(Mandatory, Position = 1)] [scriptblock]$loggedCommand,
        [Alias('OkCodes')] [int[]]$loggedOkCodes = @(0),
        [Alias('Module')] [switch]$loggedModule,
        [Alias('Optional')] [switch]$loggedOptional,
        [Alias('Reason')] [scriptblock]$loggedReason
    )
    # Every name here is one no command would use: a script block sees the variables of
    # the function that runs it, so a plain $Module here would hide a step's own $module
    $global:NowhereSaid = $true
    $loggedLive = Test-LiveLine
    $loggedOut = New-Object System.Collections.Generic.List[string]
    $loggedError = $null
    Write-LogText "[*] $loggedText..."
    if ($loggedLive) { Write-Marker '*'; Write-Host -NoNewline " $loggedText..." }
    $global:LASTEXITCODE = 0
    try {
        & $loggedCommand *>&1 | ForEach-Object {
            # Programs redraw a progress line with carriage returns: keep the last
            foreach ($loggedLine in ("$_" -split "`r?`n")) {
                $loggedLine = ($loggedLine -split "`r")[-1].TrimEnd()
                if (-not $loggedLine) { continue }
                $loggedOut.Add($loggedLine)
                Write-LogText "    $loggedLine"
                if ($env:NOWHERE_DEBUG -eq '1') { Write-Host "    $loggedLine" }
            }
        }
    } catch {
        $loggedError = "$_"
        $loggedOut.Add($loggedError)
        Write-LogText "    $loggedError"
    }
    $code = $global:LASTEXITCODE
    $result = 'done.'
    $why = $null
    if ($loggedError) { $why = 'failed.' }
    elseif ($loggedReason) {
        $said = & $loggedReason $loggedOut.ToArray() $code
        if ($said) { $why = "failed: $said" }
    }
    elseif ($loggedModule -and $code -eq 100) { $result = 'Already latest.' }
    elseif ($loggedModule -and $code -eq 101) { $result = 'Not installed.' }
    elseif ($code -notin $loggedOkCodes) { $why = "failed (exit $code)." }

    if (-not $why) {
        Write-LogText "    $result"
        if ($loggedLive) { Write-Host $result } else { Write-Marker '*'; Write-Host " $loggedText...$result" }
        return $true
    }
    $sign = if ($loggedOptional) { '!' } else { 'X' }
    Write-LogText "[$sign] $loggedText...$why"
    if ($loggedLive) { Write-Host -NoNewline "`r" }
    Write-Marker $sign
    Write-Host " $loggedText...$why"
    if (-not $loggedReason) { $loggedOut | Select-Object -Last 10 | ForEach-Object { Write-Host "    $_" } }
    if ($env:NOWHERE_LOG) { Write-Host "    Log: $env:NOWHERE_LOG" }
    $false
}

# The last line of every run: where its log is
function Show-Log { if ($env:NOWHERE_LOG) { Say "Log: $env:NOWHERE_LOG" } }

function Invoke-Step([string]$Title, [string]$Script) {
    $global:NowhereSaid = $false
    $global:LASTEXITCODE = 0
    Trace "step $Script"
    $global:NowhereSaid = $false
    & $Script | Out-Host
    if ($LASTEXITCODE -eq 0 -and -not $global:NowhereSaid) { Say "$Title...Already latest." }
}
