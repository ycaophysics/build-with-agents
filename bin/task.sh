#!/usr/bin/env bash
# Start and bring back a parallel task, each in a worktree of its own, and print ONE line.
#
#   task.sh start <build-worktree> <task-worktree> <task-branch>
#     Makes <task-worktree> on a new branch at the build worktree's HEAD. The line ends with that
#     commit: record it as the task's start in status.md (merge needs it).
#
#   task.sh merge <build-worktree> <task-worktree> <task-branch> <start> <owned-paths-regex>
#     Cherry-picks <start>..<task-branch> onto the build worktree, then removes the task worktree
#     (and anything git leaves of it, such as node_modules) and deletes the task branch.
#     <owned-paths-regex> is an extended regex for the repo paths the task owns, for example
#     '^(backend/screens/|backend/tests/test_screens)'. Nothing is merged or removed when:
#       - the task worktree is the build worktree or the main checkout, or not a git worktree
#         (NOTATASK);
#       - the task worktree is not on <task-branch>, so commits made elsewhere would be lost
#         (WRONGBRANCH);
#       - <start> is not where the task began: it must be an ancestor of both <task-branch> and the
#         build branch, which is what `start` printed (BADSTART);
#       - the task worktree has uncommitted files (UNCOMMITTED), or the build worktree is not
#         clean (NOTCLEAN);
#       - the task changed a file outside its paths (OUTSIDE; the line lists them: check no other
#         running task owns them, then merge with a regex that includes them).
#     A conflict is aborted, so the build worktree is never left in the middle of a cherry-pick;
#     the task can be dispatched again from the new head.
#
# Exit codes: 0 STARTED, MERGED or NOCOMMITS (nothing to merge; the worktree is removed);
# 2 usage or not a git checkout; 3 a refusal above (nothing changed); 4 CONFLICT (aborted, nothing
# changed); 5 MERGED or NOCOMMITS, but the task folder is still on disk.
#
# Leads wrote these steps by hand (new-task.sh and merge-task.sh, 2026-12-10); SKILL.md section 4
# says when to use them. Every path is made absolute first: git resolves a relative path from the
# build worktree, and `git worktree remove` also accepts the end of another worktree's path.

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=roster.sh
. "$HERE/roster.sh"   # git_safe_dir

# An absolute path for a folder, in the form git and the other scripts print: C:/... under Git Bash
# (pwd -W), plain pwd elsewhere.
abs_dir() { (cd "$1" 2>/dev/null && { pwd -W 2>/dev/null || pwd; }); }

usage() {
  echo "usage: task.sh start <build-worktree> <task-worktree> <task-branch>" >&2
  echo "       task.sh merge <build-worktree> <task-worktree> <task-branch> <start> <owned-paths-regex>" >&2
  exit 2
}
[ "$#" -ge 4 ] || usage
CMD="$1"; BR="$4"
BWT="$(abs_dir "$2")" || { echo "$BR NOCHECKOUT $2 does not exist" >&2; exit 2; }
git_safe_dir "$BWT"
git -C "$BWT" rev-parse --git-dir >/dev/null 2>&1 || { echo "$BR NOCHECKOUT $BWT is not a git checkout" >&2; exit 2; }

case "$CMD" in
start)
  [ "$#" -eq 4 ] || usage
  [ -e "$3" ] && { echo "$BR EXISTS $3 is already there" >&2; exit 2; }
  parent="$(abs_dir "$(dirname "$3")")" || { echo "$BR NOFOLDER the folder that would hold $3 does not exist" >&2; exit 2; }
  TWT="$parent/$(basename "$3")"
  start="$(git -C "$BWT" rev-parse HEAD)" || exit 2
  if ! out="$(git -C "$BWT" worktree add -q "$TWT" -b "$BR" "$start" 2>&1)"; then
    echo "$BR FAIL git worktree add: $(printf '%s' "$out" | tail -2 | tr '\n' ' ')" >&2; exit 2
  fi
  echo "$BR STARTED $TWT from $start"
  ;;
merge)
  [ "$#" -eq 6 ] || usage
  START="$5"; OWNED="$6"
  [ -n "$OWNED" ] || { echo "$BR the owned-paths regex is empty: name the task's paths" >&2; exit 2; }
  TWT="$(abs_dir "$3")" || { echo "$BR NOCHECKOUT $3 does not exist" >&2; exit 2; }
  git_safe_dir "$TWT"
  git -C "$TWT" rev-parse --git-dir >/dev/null 2>&1 || { echo "$BR NOCHECKOUT $TWT is not a git checkout" >&2; exit 2; }

  # The task worktree must be a linked worktree of the same repository, and neither the build
  # worktree nor the main checkout: this command removes it.
  top="$(abs_dir "$(git -C "$TWT" rev-parse --show-toplevel)")"
  if [ "$top" != "$TWT" ]; then
    echo "$BR NOTATASK $TWT is inside a checkout, not the top of a task worktree; nothing changed"; exit 3
  fi
  if [ "$TWT" = "$BWT" ]; then
    echo "$BR NOTATASK $TWT is the build worktree; nothing changed"; exit 3
  fi
  tgit="$(cd "$TWT" && abs_dir "$(git rev-parse --git-dir)")"
  tcommon="$(cd "$TWT" && abs_dir "$(git rev-parse --git-common-dir)")"
  bcommon="$(cd "$BWT" && abs_dir "$(git rev-parse --git-common-dir)")"
  if [ "$tgit" = "$tcommon" ]; then
    echo "$BR NOTATASK $TWT is a main checkout, not a task worktree; nothing changed"; exit 3
  fi
  if [ "$tcommon" != "$bcommon" ]; then
    echo "$BR NOTATASK $TWT belongs to another repository; nothing changed"; exit 3
  fi
  # Its commits must be on the task branch, or removing the worktree would lose them.
  on="$(git -C "$TWT" symbolic-ref -q --short HEAD)"
  if [ "$on" != "$BR" ]; then
    echo "$BR WRONGBRANCH $TWT is on ${on:-a detached HEAD}, not $BR: its commits would be lost; nothing changed"; exit 3
  fi
  if ! git -C "$BWT" merge-base --is-ancestor "$START" "$BR" 2>/dev/null \
     || ! git -C "$BWT" merge-base --is-ancestor "$START" HEAD 2>/dev/null; then
    echo "$BR BADSTART $START is not where $BR began on the build branch: give the commit task.sh start printed; nothing changed"; exit 3
  fi
  dirty="$(git -C "$TWT" status --porcelain 2>/dev/null)"
  if [ -n "$dirty" ]; then
    echo "$BR UNCOMMITTED in $TWT: $(printf '%s\n' "$dirty" | head -5 | cut -c4- | tr '\n' ' ')"; exit 3
  fi
  if [ -n "$(git -C "$BWT" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    echo "$BR NOTCLEAN the build worktree $BWT has uncommitted changes; nothing merged"; exit 3
  fi
  commits="$(git -C "$BWT" rev-list --reverse "$START..$BR" 2>/dev/null)" \
    || { echo "$BR FAIL cannot list $START..$BR" >&2; exit 2; }
  remove_task() {  # removes the task worktree and branch; false when its folder is still there
    if git -C "$BWT" worktree remove "$TWT" >/dev/null 2>&1 || git -C "$BWT" worktree remove --force "$TWT" >/dev/null 2>&1; then
      # git can leave ignored folders such as node_modules behind on Windows. The worktree was
      # clean, on its own branch, and git no longer knows it, so what is left of it goes too.
      [ -e "$TWT" ] && rm -rf -- "$TWT"
      git -C "$BWT" branch -D "$BR" >/dev/null 2>&1
    fi
    git -C "$BWT" worktree prune >/dev/null 2>&1
    [ ! -e "$TWT" ]
  }
  if [ -z "$commits" ]; then
    if remove_task; then echo "$BR NOCOMMITS nothing after $START; $TWT removed"; exit 0; fi
    echo "$BR NOCOMMITS nothing after $START; FOLDER LEFT $TWT"; exit 5
  fi
  outside="$(git -C "$BWT" diff --name-only "$START" "$BR" | grep -v -E -- "$OWNED")"
  if [ -n "$outside" ]; then
    echo "$BR OUTSIDE changed files it does not own: $(printf '%s\n' "$outside" | head -8 | tr '\n' ' ')"; exit 3
  fi
  # shellcheck disable=SC2086  # one argument per commit
  if ! out="$(git -C "$BWT" cherry-pick --keep-redundant-commits $commits 2>&1)"; then
    git -C "$BWT" cherry-pick --abort >/dev/null 2>&1
    echo "$BR CONFLICT aborted, nothing merged: $(printf '%s' "$out" | grep -iE 'conflict|error' | head -3 | tr '\n' ' ')"; exit 4
  fi
  n="$(printf '%s\n' "$commits" | wc -l | tr -d ' ')"
  head="$(git -C "$BWT" rev-parse --short HEAD)"
  if remove_task; then echo "$BR MERGED $n commit(s), build head $head; $TWT removed"; exit 0; fi
  echo "$BR MERGED $n commit(s), build head $head; FOLDER LEFT $TWT (remove it and check git worktree list)"; exit 5
  ;;
*) usage ;;
esac
