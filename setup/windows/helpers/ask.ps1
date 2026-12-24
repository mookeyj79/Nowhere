# ask.ps1: yes-or-no questions (dot-sourced after messages.ps1, never run).
#
#   Confirm-Yes <question>   $true for a yes. Anything else is a no. Throws when there
#                            is nobody to ask (a script, a scheduled task).

function Confirm-Yes([string]$Question) {
    Write-LogText "[?] $Question"        # the question, never the answer
    try {
        Write-Marker '?'
        $reply = Read-Host " $Question [y/N]"
    }
    catch { throw 'nobody to ask. To go ahead without asking, add -Yes' }
    $reply -match '^\s*y'
}
