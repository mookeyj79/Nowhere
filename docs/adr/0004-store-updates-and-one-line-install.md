# Store updates through the Store's own agent, and a one-line install

**Store updates.** winget's `msstore` source upgrades only the Store apps it can match to a listing, so apps such as WhatsApp, To Do and the inbox apps were left behind. The MDM `UpdateScanMethod` call that was meant to cover them starts a scan but reports nothing. `Update-System` now has a separate `Store` step that runs after `Winget`:

- First, winget's `msstore` source, so each app it knows is named as it upgrades.
- Then the Store's install agent (`AppInstallManager.SearchForAllUpdatesAsync`, the same search as the Store's "Get updates" button). It finds the rest, and the step waits for each update and reports it in the same `[*]` / `[!] Error` format. The agent is a WinRT API that PowerShell 7 cannot load, so `powershell/core/lib/StoreUpdate.ps1` runs under Windows PowerShell 5.1. If the agent can't be reached, the step falls back to the MDM scan.
- A bare `update` includes the step only when the Microsoft Store app is installed (`Get-AppxPackage Microsoft.WindowsStore`). Servers and LTSC editions skip it without a warning. `-Store` always runs it, and it says when the Store is missing.

**One-line install.** `install.sh` and `install.ps1` at the repo root take a bare machine to a bootstrapped one. They install git with apt or winget (and PowerShell 7 on Windows, because a fresh machine has only 5.1), clone to `NOWHERE_DIR` (default `~/Nowhere`) or fast-forward an existing clone, and run bootstrap for the role. Bootstrap stays the only thing that installs the manifests, so the one-liners only cover what bootstrap needs before it can run. `install.sh` also makes zsh the login shell, a step that bootstrap leaves out so its sandbox never touches the account.
