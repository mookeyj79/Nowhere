# ask.ps1: yes-or-no questions (dot-sourced, never run).
#
#   Confirm-Yes <question>   $true for a yes. Anything else is a no. Throws when there
#                            is nobody to ask (a script, a scheduled task).

function Confirm-Yes([string]$Question) {
    try { $reply = Read-Host "$Question [y/N]" }
    catch { throw 'nobody to ask. To go ahead without asking, add -Yes' }
    $reply -match '^\s*y'
}
