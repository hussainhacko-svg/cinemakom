#!/usr/bin/env bash
# Runs tool/windows_input.ps1 on a Windows PC over SSH, in the logged-on
# user's desktop session (docs/DESKTOP.md §8.3). An SSH session has no
# desktop, so a scheduled task ("CinemakomInput", interactive, made on the
# first run) starts it there, hidden through wscript so that no console
# window takes the focus from the app. Waits for it, then prints its
# output. Screenshots stay on the PC until fetched with --get.
#
#   tool/windows_remote.sh USER@HOST STEP...        (steps: windows_input.ps1)
#   tool/windows_remote.sh USER@HOST --get NAME LOCAL   (a file it wrote)
#
# Paths in steps may start with "~\", meaning the PC's work folder
# (%USERPROFILE%\cinemakom-input), e.g. shot:~\a.png. The user must be
# logged on with the screen unlocked.
set -euo pipefail
host=$1; shift
here=$(cd "$(dirname "$0")" && pwd)
quiet() { grep -av -e 'post-quantum' -e 'store now, decrypt later' -e 'may need to be upgraded' || true; }
remote_ps() { # runs PowerShell on the PC, without any quoting trouble
  local encoded
  encoded=$(printf '%s' "$1" | iconv -t UTF-16LE | base64 -w0)
  ssh "$host" "powershell -NoProfile -EncodedCommand $encoded" 2>&1 | quiet
}

profile=$(ssh "$host" 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')
work="$profile\\cinemakom-input"
if [[ ${1:-} == --get ]]; then
  scp -q "$host:cinemakom-input/$2" "$3" 2>&1 | quiet
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for s in "$@"; do printf '%s\r\n' "${s//\~\\/$work\\}"; done > "$tmp/steps.txt"
cat > "$tmp/run.vbs" <<EOF
CreateObject("WScript.Shell").Run "cmd /c powershell -NoProfile -ExecutionPolicy Bypass -File ""$work\\windows_input.ps1"" -StepsFile ""$work\\steps.txt"" > ""$work\\out.txt"" 2>&1 & echo done> ""$work\\done.txt""", 0, True
EOF
sed -i 's/$/\r/' "$tmp/run.vbs"
ssh "$host" "if not exist \"$work\" mkdir \"$work\"" 2>&1 | quiet
scp -q "$here/windows_input.ps1" "$tmp/steps.txt" "$tmp/run.vbs" "$host:cinemakom-input/" 2>&1 | quiet

remote_ps "
\$ProgressPreference = 'SilentlyContinue'
\$d = '$work'
Remove-Item \"\$d\\done.txt\", \"\$d\\out.txt\" -ErrorAction SilentlyContinue
if (-not (Get-ScheduledTask -TaskName CinemakomInput -ErrorAction SilentlyContinue)) {
  \$a = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('\"' + \$d + '\\run.vbs\"')
  \$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  \$p = New-ScheduledTaskPrincipal -UserId \$me -LogonType Interactive
  Register-ScheduledTask -TaskName CinemakomInput -Action \$a -Principal \$p | Out-Null
}
\$ErrorActionPreference = 'Stop'
\$ProgressPreference = 'SilentlyContinue'
try { Start-ScheduledTask -TaskName CinemakomInput } catch { 'windows_remote: ' + \$_; exit 1 }
for (\$i = 0; \$i -lt 1500 -and -not (Test-Path \"\$d\\done.txt\"); \$i++) { Start-Sleep -Milliseconds 200 }
if (-not (Test-Path \"\$d\\done.txt\")) { 'windows_remote: timed out' }
if (Test-Path \"\$d\\out.txt\") { Get-Content \"\$d\\out.txt\" }
"
