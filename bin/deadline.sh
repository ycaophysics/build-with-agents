# run_deadline <seconds> <command...>: run a command, and stop it and everything it started when
# the deadline passes. Sourced by dispatch.sh, review.sh and preflight.sh.
#
# Returns the command's own exit code, or 124 when the deadline stopped it. It returns only after
# the command has exited, so a caller that cleans up afterwards (dispatch.sh removes the task
# lock) never does so while a worker is still writing.
#
# A caller may also name files that mean "finished": DEADLINE_DONE_FILES (one path per line) and
# DEADLINE_DONE_GRACE (seconds, 0 = off), and files that must also have gone quiet:
# DEADLINE_QUIET_FILES (one path per line; a log, say). Once every done file exists and is not
# empty, and neither they nor the quiet files have changed for that many seconds while the command
# still runs, the command is stopped the same way and 125 is returned. dispatch.sh uses it for agy
# workers, which wrote their report and verdict and then sat idle until their deadline ("waiting
# for 1 background task", 2026-12-02).
#
# GNU timeout is not used: on Windows it often stops only the wrapper and leaves agy, Node or
# Codex running, and macOS does not have it. Here the command runs in the background, and at the
# deadline its whole process tree is killed:
#   Windows  with taskkill under Git Bash (the Windows pid comes from /proc/<pid>/winpid; Git Bash
#            needs taskkill's slashes doubled)
#   Linux    by process group: setsid starts the command in a group of its own
#   macOS    the same, but perl starts it, because macOS has no setsid
#   other    every process below the command, read from ps (one whose parent already exited is
#            missed)

_deadline_msys_tree() {  # prints "<pid> <winpid>" for a Git Bash pid and every descendant
  # Git Bash processes do not carry their Windows parent, so taskkill //T alone misses the ones a
  # Git Bash child started (tested 2026-11-12). Their parents are read from Git Bash's own ps.
  ps 2>/dev/null | awk -v root="$1" '
    NR > 1 { o = ($1 ~ /^[0-9]+$/) ? 0 : 1; par[$(1+o)] = $(2+o); wp[$(1+o)] = $(4+o) }
    END {
      keep[root] = 1; grew = 1
      while (grew) { grew = 0; for (p in par) if (!(p in keep) && (par[p] in keep)) { keep[p] = 1; grew = 1 } }
      for (p in keep) if (p in wp) print p, wp[p]
    }'
}

_deadline_descendants() {  # prints every pid below a pid, read from ps (macOS and Linux)
  ps -A -o pid= -o ppid= 2>/dev/null | awk -v root="$1" '
    { par[$1] = $2 }
    END {
      keep[root] = 1; grew = 1
      while (grew) { grew = 0; for (p in par) if (!(p in keep) && (par[p] in keep)) { keep[p] = 1; grew = 1 } }
      for (p in keep) if (p != root) print p
    }'
}

_deadline_kill_tree() {  # _deadline_kill_tree <pid> <own-process-group: yes|no>
  local pid="$1" own_group="$2" p w
  if [ -r "/proc/$pid/winpid" ]; then
    # Every Git Bash process in the tree is listed first, then each is killed together with the
    # Windows programs it started (agy, Node, Codex), which taskkill //T does follow.
    _deadline_msys_tree "$pid" | while read -r p w; do
      [ -n "$w" ] && taskkill //PID "$w" //T //F >/dev/null 2>&1
      kill -KILL "$p" 2>/dev/null
    done
    kill -KILL "$pid" 2>/dev/null
  elif [ "$own_group" = yes ]; then
    kill -TERM -- "-$pid" 2>/dev/null
    sleep 5
    kill -KILL -- "-$pid" 2>/dev/null
  else
    # The whole list is read before the first kill: once a parent is gone, its children belong
    # to init and can no longer be traced to the command.
    for p in "$pid" $(_deadline_descendants "$pid"); do kill -KILL "$p" 2>/dev/null; done
  fi
}

run_deadline() {
  local secs="$1"; shift
  local own_group=no pid start
  # `<&0` keeps the caller's stdin (a pipe or a file): a background command would otherwise read
  # /dev/null.
  # Off Windows the command leads a new session, so its whole process group can be killed without
  # killing this script. A background job of this script never leads a group, so setsid (and perl)
  # can start that session without forking, and $! stays the command's own pid.
  if [ -r /proc/self/winpid ]; then
    "$@" <&0 & pid=$!
  elif command -v setsid >/dev/null 2>&1; then
    setsid "$@" <&0 & pid=$!; own_group=yes
  elif command -v perl >/dev/null 2>&1; then
    perl -MPOSIX -e 'defined POSIX::setsid() or POSIX::setpgid(0, 0);
      exec { $ARGV[0] } @ARGV or do { print STDERR "$ARGV[0]: $!\n"; exit 127 }' -- "$@" <&0 & pid=$!
    own_group=yes
  else
    "$@" <&0 & pid=$!
  fi
  start=$SECONDS
  local grace="${DEADLINE_DONE_GRACE:-0}" f all sig last="" since=0
  local -a done_files=() watched=()
  if [ "$grace" -gt 0 ] 2>/dev/null && [ -n "${DEADLINE_DONE_FILES:-}" ]; then
    while IFS= read -r f; do [ -n "$f" ] && done_files+=("$f"); done <<EOF
$DEADLINE_DONE_FILES
EOF
    watched=("${done_files[@]}")
    while IFS= read -r f; do [ -n "$f" ] && watched+=("$f"); done <<EOF
${DEADLINE_QUIET_FILES:-}
EOF
  fi
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - start)) -ge "$secs" ]; then
      _deadline_kill_tree "$pid" "$own_group"
      # Wait for the child itself to be gone before returning.
      wait "$pid" 2>/dev/null
      return 124
    fi
    if [ "${#done_files[@]}" -gt 0 ]; then
      all=yes
      for f in "${done_files[@]}"; do [ -s "$f" ] || { all=""; break; }; done
      if [ -n "$all" ]; then
        sig="$(cksum "${watched[@]}" 2>/dev/null)"
        if [ "$sig" != "$last" ]; then last="$sig"; since=$SECONDS
        elif [ $((SECONDS - since)) -ge "$grace" ]; then
          _deadline_kill_tree "$pid" "$own_group"
          wait "$pid" 2>/dev/null
          return 125
        fi
      else
        last=""
      fi
    fi
    sleep 1
  done
  wait "$pid"
}
