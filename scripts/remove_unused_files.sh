#!/usr/bin/env bash
#  /====================================================================\
#  |                                                                    |
#  |   .---.     G R O U N D S K E E P E R                              |
#  |   |___|                                                            |
#  |     |       D I V E R G E N T   C O R T E X                        |
#  |     |                                                              |
#  |   .-^-.     Author     : Curtis Leggett                            |
#  |   |   |     Copyright  : 2026 Divergent Cortex                     |
#  |    \ /      License    : MIT                                       |
#  |     V       Version    : See docs/CHANGELOG.md                     |
#  |                                                                    |
#  |====================================================================|
#  |                                                                    |
#  |         One man's preservation...                                  |
#  |                       is another man's infestation.                |
#  |                                                                    |
#  \====================================================================/
# Permanently deletes switched-off swap files, old logs and unused model folders, after checking each again.
#
#   remove_unused_files.sh [--check] [--swap FILE] [--old-log FILE] [--model-folder FOLDER]
#
# --check runs every check and deletes nothing. Without it, the script lists everything, asks once,
# and deletes only what passed. Anything that fails a check, or whose check can't be completed, is kept.
# A model folder is renamed to end in .being-deleted first, so the same command finishes a stopped delete.
# Run it as yourself: it asks for sudo.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1
PROJECT_ROOT="$(dirname -- "$SCRIPT_DIR")"
MIN_AGE_DAYS=30
MARK=".being-deleted"

# shellcheck source=/dev/null
source "$PROJECT_ROOT/_modules/sh/shlogger/index.sh" || { echo "The shared logger did not load. Nothing was deleted." >&2; exit 1; }
init_log "$PROJECT_ROOT/logs/keeper.unused-files.log" || exit 1

deleted=()
current=""

say() { printf '%s\n' "$1"; _CMLOG_DEPTH=1 log "$1" "${2:-info}"; }
stop() { say "$1 Nothing was deleted." error; exit 1; }
free_space() { df -B1 --output=avail / | tail -n 1 | tr -d ' '; }
in_gb() { numfmt --to=si --format='%.1f' "$1"; }
size_of() { sudo du -sB1 -- "$1" | cut -f1; }

# Runs on Ctrl-C, termination or a closed terminal, once the command in progress has ended.
interrupted() {
  trap '' INT TERM HUP
  # A stop during the rename leaves the folder under its marked name.
  if [[ -n "$current" && ! -e "$current" && -e "$current$MARK" ]]; then current="$current$MARK"; fi
  if [[ -n "$current" && ! -e "$current" ]]; then deleted+=("$current"); current=""; fi
  if [[ -n "$current" ]]; then
    say "STOPPED while deleting $current. Some of it may be gone. Run the same command again to finish." error
  fi
  if (( ${#deleted[@]} )); then
    say "STOPPED. Fully deleted before the stop: ${deleted[*]}" error
  elif [[ -z "$current" ]]; then
    say "STOPPED. Nothing was deleted." error
  fi
  exit 130
}
trap interrupted INT TERM HUP

# Prints why the files can't be called unused, or nothing. Covers every user's processes. Takes full paths only.
# fuser returns 1 both when nobody has a file open and when it fails, so any message from it counts as a failure.
open_problem() {
  local output status
  output="$(sudo fuser "$@" 2>&1)"
  status=$?
  if (( status == 0 )); then
    echo "a program has it open"
  elif (( status != 1 )) || [[ -n "$output" ]]; then
    echo "the check for open files failed"
  fi
}

# Each check prints the reason an item must stay, or nothing when it passed.
swap_problem() {
  local file="$1" place attached
  [[ -f "$file" && ! -L "$file" ]] || { echo "it is not a regular file"; return; }
  [[ "$(sudo blkid -p -o value -s TYPE -- "$file")" == swap ]] || { echo "it does not hold swap data"; return; }
  awk -v f="$file" '$1 == f { found = 1 } END { exit !found }' /proc/swaps
  case $? in
    0) echo "it is switched on"; return ;;
    1) ;;
    *) echo "the list of active swap could not be read"; return ;;
  esac
  [[ -r /etc/fstab ]] || { echo "/etc/fstab could not be read"; return; }
  for place in /etc/fstab /etc/systemd/system /etc/initramfs-tools /etc/default/grub; do
    [[ -e "$place" ]] || continue
    sudo grep -rqF -- "$file" "$place"
    case $? in
      0) echo "$place mentions it"; return ;;
      1) ;;
      *) echo "$place could not be searched"; return ;;
    esac
  done
  grep -q 'resume_offset=' /proc/cmdline
  case $? in
    0) echo "this computer may wake from hibernation using a swap file"; return ;;
    1) ;;
    *) echo "the startup options could not be read"; return ;;
  esac
  attached="$(sudo losetup -j "$file" 2>&1)" || { echo "the check for attached disks failed"; return; }
  [[ -z "$attached" ]] || { echo "it is attached as a disk"; return; }
  open_problem "$file"
}

log_problem() {
  local file="$1"
  [[ -f "$file" && ! -L "$file" ]] || { echo "it is not a regular file"; return; }
  [[ "$file" == *.log ]] || { echo "its name does not end in .log"; return; }
  [[ -n "$(find "$file" -maxdepth 0 -mtime +"$MIN_AGE_DAYS")" ]] || { echo "it was written to in the last $MIN_AGE_DAYS days"; return; }
  open_problem "$file"
}

# A folder already carrying the mark passed the first checks before an earlier delete was stopped.
model_problem() {
  local folder="$1" recent mounts contents=()
  [[ -d "$folder" && ! -L "$folder" ]] || { echo "it is not a folder"; return; }
  [[ "$(realpath -- "$folder")" == "$folder" && "$(dirname -- "$folder")" == "$HOME" ]] || { echo "it is not directly inside $HOME"; return; }
  if [[ "$folder" != *"$MARK" ]]; then
    [[ ! -e "$folder$MARK" ]] || { echo "$folder$MARK is left from an earlier delete, so name that one first"; return; }
    [[ -f "$folder/config.json" ]] && compgen -G "$folder/*.safetensors" >/dev/null || { echo "it does not look like a model"; return; }
    recent="$(sudo find "$folder" -xdev -mtime -"$MIN_AGE_DAYS" -print -quit)" || { echo "it could not be read in full"; return; }
    [[ -z "$recent" ]] || { echo "something in it changed in the last $MIN_AGE_DAYS days"; return; }
  fi
  mounts="$(findmnt -rn -o TARGET)" && [[ -n "$mounts" ]] || { echo "the list of mounted drives could not be read"; return; }
  [[ "$mounts" != *"$folder"* ]] || { echo "a drive is mounted inside it"; return; }
  mapfile -d '' -t contents < <(sudo find "$folder" -xdev -print0)
  wait "$!" || { echo "its files could not be listed in full"; return; }
  (( ${#contents[@]} )) || { echo "its files could not be listed"; return; }
  open_problem "${contents[@]}"
}

problem_with() {
  case "$1" in
    swap) swap_problem "$2" ;;
    log) log_problem "$2" ;;
    model) model_problem "$2" ;;
    *) echo "its type is unknown" ;;
  esac
}

# The path to work on: the marked folder when an earlier delete was stopped after the rename.
actual_path() {
  if [[ "$1" == model && ! -e "$2" && -d "$2$MARK" ]]; then echo "$2$MARK"; else echo "$2"; fi
}

remove() {
  current="$2"
  if [[ "$1" == model ]]; then
    if [[ "$current" != *"$MARK" ]]; then
      sudo mv -T -- "$current" "$current$MARK" || return 1
      current="$current$MARK"
    fi
    sudo rm -r --one-file-system -- "$current"
  else
    sudo rm -- "$current"
  fi
  [[ $? -eq 0 && ! -e "$current" ]]
}

check_only=false
kinds=()
items=()
while (( $# )); do
  case "$1" in
    --check) check_only=true; shift; continue ;;
    --swap) kinds+=(swap) ;;
    --old-log) kinds+=(log) ;;
    --model-folder) kinds+=(model) ;;
    *) stop "Unknown option '$1'." ;;
  esac
  [[ "${2:-}" == /* ]] || stop "$1 needs a full path."
  items+=("${2%/}")
  shift 2
done
(( ${#items[@]} )) || stop "Nothing was named."
(( EUID != 0 )) || stop "Run this as yourself, not with sudo in front."
for tool in sudo fuser blkid losetup numfmt findmnt awk; do
  command -v "$tool" >/dev/null || stop "The '$tool' command is missing."
done

sudo -v || stop "Admin rights were not given."
# This script is held open here, so a working check must report it.
exec 8< "${BASH_SOURCE[0]}"
[[ "$(open_problem "$SCRIPT_DIR/$(basename -- "${BASH_SOURCE[0]}")")" == "a program has it open" ]] || stop "The check for open files is not working."
exec 8<&-

before="$(free_space)"
say "Free space before: $(in_gb "$before")B"
ready=()
missing=0
for i in "${!items[@]}"; do
  item="$(actual_path "${kinds[$i]}" "${items[$i]}")"
  if [[ ! -e "$item" && ! -L "$item" ]]; then
    say "NOT FOUND $item" warning
    missing=$(( missing + 1 ))
    continue
  fi
  problem="$(problem_with "${kinds[$i]}" "$item")" || problem="its checks did not finish"
  if [[ -n "$problem" ]]; then
    say "KEEP     $item: $problem" warning
  else
    ready+=("$i")
    say "DELETE   $(in_gb "$(size_of "$item")")B  $item (not in use)"
  fi
done

if [[ "$check_only" == true ]]; then say "Check only. Nothing was deleted."; exit 0; fi
(( ${#ready[@]} )) || stop "Nothing passed its checks."

read -r -p "Permanently delete everything marked DELETE? This can't be undone. Type delete to go ahead: " answer
[[ "$answer" == delete ]] || stop "Not confirmed."

kept=$(( ${#items[@]} - ${#ready[@]} - missing ))
for i in "${ready[@]}"; do
  item="$(actual_path "${kinds[$i]}" "${items[$i]}")"
  problem="$(problem_with "${kinds[$i]}" "$item")" || problem="its checks did not finish"
  if [[ -n "$problem" ]]; then
    say "KEEP     $item: $problem" warning
    kept=$(( kept + 1 ))
    continue
  fi
  say "Deleting $item"
  if remove "${kinds[$i]}" "$item"; then
    deleted+=("$item")
    current=""
    say "DELETED  $item" success
  else
    say "FAILED   $current is not fully deleted. Run the same command again to finish." error
    current=""
    kept=$(( kept + 1 ))
  fi
done

after="$(free_space)"
say "Free space after: $(in_gb "$after")B (was $(in_gb "$before")B)"
if (( missing )); then say "$missing item(s) were not found, so there was nothing to delete for them." warning; fi
if (( kept )); then say "FINISHED, but $kept item(s) were not deleted. See the lines above." warning; exit 1; fi
say "PASSED: everything found on the list was deleted." success
