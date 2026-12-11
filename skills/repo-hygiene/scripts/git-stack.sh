#!/usr/bin/env bash
# GENERATED COPY — source of truth: src/scripts/git-stack.sh
# Edit the source and run `node src/sync-scripts.mjs`. Do not edit here.
set -u

# Compact, cross-runtime Git safety runner. It intentionally prints summaries,
# not raw diffs or command logs, so agents can call it without polluting context.

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# Shared secret regex + optional gitleaks escalation. Sourced rather than
# duplicated: the pattern previously lived in two files and drifted unnoticed.
# shellcheck source=secret-patterns.sh
. "$SCRIPT_DIR/secret-patterns.sh"

OP=${1:-}
shift 2>/dev/null || true

MODE=check
MESSAGE=
VERSION=
REMOTE=origin
ALLOW_MAIN=0
ALLOW_LARGE=0
NO_FETCH=0
PUBLISH_TAG=0
STALE_DAYS=90
PATH_ARGS=()
VISUAL=0
OP_MACHINE=0

usage() {
  cat <<'EOF'
Usage: git-stack.sh <state|classify|diffsum|conflicts|switch-check|commit|push|tag|release|cleanup|scan|worktrees|branches|topology|tree|ship> [options]

Write ops: commit, push, tag, release, ship
Read-only reports (never write):
  state               Compact local branch/status/worktree/target facts
  classify            History ownership evidence (upstream, dependents, protection)
  diffsum             Staged/working diff summary with type & scope hints
  conflicts / triage  Interrupted op & conflict file status with recovery ref
  switch-check        Pre-checkout collision & worktree occupancy check
  cleanup             Repo hygiene counts: branches, stashes, junk, size
  scan                Commit subjects since last tag, grouped by type
  worktrees           Active worktrees map (path, branch, dirty status, HEAD commit)
  branches            Branch status (upstream, ahead/behind, merged, worktree location)
  topology / tree     ASCII branch hierarchy and stack topology
  ship                Atomic preflight + commit + push + post-verify pipeline

Options:
  --execute             Perform the clean-path write after checks pass
  --message <text>      Commit message (required to execute commit/ship)
  --version <X.Y.Z>     Version for tag/release
  --remote <name>       Remote name (default: origin)
  --publish-tag         With tag --execute, also publish the new tag to the remote
  --allow-main          Explicitly allow commit/push/ship on the default branch
  --allow-large         Explicitly allow staged files larger than 500KB
  --no-fetch            Skip fetch during push/release/cleanup/ship checks
  --stale-days <n>      Stale-branch threshold for cleanup (default: 90)
  --path <path>         Report existence/tracking/dirty state plus branches with
                        unmerged commits touching the path (repeatable; state only)
  --visual              Emit left-border ASCII box (┌─ / │ / └─) output
  --machine             Force machine-readable KEY=value output

Exit: 0 clean/done, 1 blocker or command failure, 2 nothing to do.
EOF
}

if [[ "$OP" == "-h" || "$OP" == "--help" ]]; then
  usage
  exit 0
fi

while (($#)); do
  case "$1" in
    --execute) MODE=execute ;;
    --message) shift; MESSAGE=${1:-} ;;
    --version) shift; VERSION=${1:-} ;;
    --remote) shift; REMOTE=${1:-} ;;
    --allow-main) ALLOW_MAIN=1 ;;
    --allow-large) ALLOW_LARGE=1 ;;
    --no-fetch) NO_FETCH=1 ;;
    --publish-tag) PUBLISH_TAG=1 ;;
    --stale-days) shift; STALE_DAYS=${1:-90} ;;
    --path) shift; PATH_ARGS+=("${1:-}") ;;
    --visual) VISUAL=1 ;;
    --machine) OP_MACHINE=1; VISUAL=0 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'VERDICT=BLOCKED\nBLOCKER=unknown-option:%s\n' "$1"; exit 1 ;;
  esac
  shift
done

case "$OP" in state|commit|push|tag|release|cleanup|scan|classify|diffsum|conflicts|triage|switch-check|worktrees|branches|topology|tree|ship) ;; *) usage; exit 1 ;; esac

if ((PUBLISH_TAG)) && [[ "$OP" != tag || "$MODE" != execute ]]; then
  printf 'VERDICT=BLOCKED\nBLOCKER=publish-tag-requires-tag-execute\n'
  exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  printf 'VERDICT=BLOCKED\nOP=%s\nBLOCKER=not-a-git-repository\n' "$OP"
  exit 1
fi

branch=$(git branch --show-current 2>/dev/null || true)
default_branch=$(git symbolic-ref --quiet --short "refs/remotes/$REMOTE/HEAD" 2>/dev/null | sed "s#^$REMOTE/##")
default_branch_source=remote-head
if [[ -z "$default_branch" ]]; then
  case "$branch" in
    main|master) default_branch=$branch; default_branch_source=current-conventional ;;
    *) default_branch=main; default_branch_source=heuristic-main ;;
  esac
fi

rel_path() {
  local p="$1"
  local base="${2:-$root}"
  if [[ "$p" == "$base" ]]; then
    printf '.'
  elif [[ "$p" == "$base"/* ]]; then
    printf './%s' "${p#"$base"/}"
  else
    local parent_dir
    parent_dir=$(dirname "$base")
    if [[ "$p" == "$parent_dir"/* ]]; then
      printf '../%s' "${p#"$parent_dir"/}"
    else
      printf '%s' "${p/#"$HOME"/~}"
    fi
  fi
}

# ---- read-only reports: emit compact counts and exit, never write ----------
if [[ "$OP" == state ]]; then
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  status=$(git status --porcelain 2>/dev/null || true)
  staged=$(printf '%s\n' "$status" | awk 'NF && substr($0,1,2)!="??" && substr($0,1,1)!=" "{n++} END{print n+0}')
  unstaged=$(printf '%s\n' "$status" | awk 'NF && substr($0,1,2)!="??" && substr($0,2,1)!=" "{n++} END{print n+0}')
  untracked=$(printf '%s\n' "$status" | awk 'substr($0,1,2)=="??"{n++} END{print n+0}')

  upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null || true)
  ahead=0
  behind=0
  if [[ -n "$upstream" ]]; then
    counts=$(git rev-list --left-right --count "$upstream...HEAD" 2>/dev/null || printf '0 0')
    behind=${counts%%[[:space:]]*}
    ahead=${counts##*[[:space:]]}
  fi

  interrupted=NONE
  for item in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_START; do
    marker=$(git rev-parse --git-path "$item" 2>/dev/null || true)
    if [[ -n "$marker" && -e "$marker" ]]; then interrupted=$item; break; fi
  done
  if [[ "$interrupted" == NONE ]]; then
    for item in rebase-merge rebase-apply; do
      marker=$(git rev-parse --git-path "$item" 2>/dev/null || true)
      if [[ -n "$marker" && -e "$marker" ]]; then interrupted=REBASE; break; fi
    done
  fi

  worktree_count=$(git worktree list --porcelain 2>/dev/null | awk '/^worktree /{n++} END{print n+0}')
  stashes=$(git stash list 2>/dev/null | awk 'NF{n++} END{print n+0}')

  if ((VISUAL)); then
    disp_root=$(rel_path "$root")
    up_info="${upstream:-local-only}"
    if [[ -n "$upstream" ]]; then
      up_info="$upstream (ahead $ahead · behind $behind)"
    fi
    printf '┌─ REPO STATE · %s · %s\n' "$disp_root" "${branch:-DETACHED}"
    printf '│ status    staged %s · unstaged %s · untracked %s\n' "$staged" "$unstaged" "$untracked"
    printf '│ upstream  %s\n' "$up_info"
    printf '│ worktrees %s active\n' "$worktree_count"
    printf '│ stashes   %s\n' "$stashes"
    printf '└─\n'
    exit 0
  fi

  printf 'OP=state\nROOT=%s\nBRANCH=%s\nDEFAULT_BRANCH=%s\nDEFAULT_BRANCH_SOURCE=%s\nSTAGED=%s\nUNSTAGED=%s\nUNTRACKED=%s\nUPSTREAM=%s\nAHEAD=%s\nBEHIND=%s\nINTERRUPTED=%s\nSTASHES=%s\nWORKTREES=%s\n' \
    "$root" "${branch:-DETACHED}" "$default_branch" "$default_branch_source" "$staged" "$unstaged" "$untracked" "${upstream:-NONE}" "$ahead" "$behind" "$interrupted" "$stashes" "$worktree_count"

  worktree_index=0
  while IFS= read -r line; do
    case "$line" in
      'worktree '*)
        worktree_index=$((worktree_index + 1))
        wt_path=${line#worktree }
        printf 'WORKTREE_%s_PATH=%q\n' "$worktree_index" "$wt_path"
        wt_dirty=$(git -C "$wt_path" status --porcelain 2>/dev/null | awk 'NF{n++} END{print n+0}')
        printf 'WORKTREE_%s_DIRTY=%s\n' "$worktree_index" "$wt_dirty"
        ;;
      'branch refs/heads/'*)
        printf 'WORKTREE_%s_BRANCH=%s\n' "$worktree_index" "${line#branch refs/heads/}"
        ;;
      detached)
        printf 'WORKTREE_%s_BRANCH=DETACHED\n' "$worktree_index"
        ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)

  target_index=0
  if ((${#PATH_ARGS[@]})); then
    for target in "${PATH_ARGS[@]}"; do
      [[ -n "$target" ]] || continue
      target_index=$((target_index + 1))
      exists=no
      [[ -e "$target" || -L "$target" ]] && exists=yes
      tracked=no
      git ls-files --error-unmatch -- "$target" >/dev/null 2>&1 && tracked=yes
      dirty=no
      [[ -n "$(git status --porcelain -- "$target" 2>/dev/null)" ]] && dirty=yes
      overlap=NONE
      # Named-branch overlap: which local branches carry unmerged commits that
      # touch this path. Changed-file overlap is the strongest workstream
      # evidence, so it must name candidates, not just a commit hash.
      overlap_info=$(git log --branches --not HEAD -n 5 --format='%h' -- "$target" 2>/dev/null \
        | while IFS= read -r sha; do
            [[ -n "$sha" ]] || continue
            names=$(git branch --contains "$sha" --format='%(refname:short)' 2>/dev/null | paste -sd, -)
            [[ -n "$names" ]] && printf '%s(%s) ' "$sha" "$names"
          done)
      [[ -n "${overlap_info//[[:space:]]/}" ]] && overlap="${overlap_info% }"
      printf 'TARGET_%s_PATH=%q\nTARGET_%s_EXISTS=%s\nTARGET_%s_TRACKED=%s\nTARGET_%s_DIRTY=%s\nTARGET_%s_OVERLAP=%s\n' \
        "$target_index" "$target" "$target_index" "$exists" "$target_index" "$tracked" "$target_index" "$dirty" "$target_index" "$overlap"
    done
  fi
  printf 'TARGETS=%s\nVERDICT=OBSERVED\n' "$target_index"
  exit 0
fi

if [[ "$OP" == worktrees ]]; then
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  wt_count=0
  wt_lines=()
  wt_path=""
  wt_branch=""
  wt_head=""
  wt_locked=""
  wt_prunable=""

  flush_worktree() {
    [[ -n "$wt_path" ]] || return 0
    wt_count=$((wt_count + 1))
    local is_curr="no"
    local marker="○"
    if [[ "$wt_path" == "$root" ]]; then
      is_curr="yes"
      marker="●"
    fi

    local dirty_cnt
    dirty_cnt=$(git -C "$wt_path" status --porcelain 2>/dev/null | awk 'NF{n++} END{print n+0}')
    local dirty_str="clean"
    ((dirty_cnt > 0)) && dirty_str="dirty (+$dirty_cnt)"

    local lock_str=""
    [[ -n "$wt_locked" ]] && lock_str=" [locked]"
    [[ -n "$wt_prunable" ]] && lock_str="${lock_str} [prunable]"

    local disp_path
    disp_path=$(rel_path "$wt_path")

    local commit_info
    commit_info=$(git -C "$wt_path" log -1 --format='(at %h · %s)' 2>/dev/null || true)

    if ((VISUAL)); then
      wt_lines+=("│  $marker  $(printf '%-20s %-16s %-12s%s %s' "${wt_branch:-DETACHED}" "$disp_path" "$dirty_str" "$lock_str" "$commit_info")")
    else
      printf 'WORKTREE_%s_CURRENT=%s\nWORKTREE_%s_BRANCH=%s\nWORKTREE_%s_PATH=%q\nWORKTREE_%s_DIRTY=%s\nWORKTREE_%s_HEAD=%s\nWORKTREE_%s_LOCKED=%s\n' \
        "$wt_count" "$is_curr" "$wt_count" "${wt_branch:-DETACHED}" "$wt_count" "$wt_path" "$wt_count" "$dirty_cnt" "$wt_count" "${wt_head:0:7}" "$wt_count" "$([[ -n "$wt_locked" ]] && printf 'yes' || printf 'no')"
    fi

    wt_path=""
    wt_branch=""
    wt_head=""
    wt_locked=""
    wt_prunable=""
  }

  while IFS= read -r line; do
    case "$line" in
      'worktree '*)
        flush_worktree
        wt_path=${line#worktree }
        ;;
      'HEAD '*)
        wt_head=${line#HEAD }
        ;;
      'branch refs/heads/'*)
        wt_branch=${line#branch refs/heads/}
        ;;
      'detached')
        wt_branch="DETACHED"
        ;;
      'locked'*)
        wt_locked="yes"
        ;;
      'prunable'*)
        wt_prunable="yes"
        ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
  flush_worktree

  if ((VISUAL)); then
    printf '┌─ WORKTREES · %d active %s\n' "$wt_count" "$([[ $wt_count -eq 1 ]] && printf 'tree' || printf 'trees')"
    for l in "${wt_lines[@]}"; do
      printf '%s\n' "$l"
    done
    printf '└─\n'
  else
    printf 'OP=worktrees\nWORKTREE_COUNT=%s\nVERDICT=OBSERVED\n' "$wt_count"
  fi
  exit 0
fi

if [[ "$OP" == branches ]]; then
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  cutoff=$(( $(date +%s) - STALE_DAYS * 86400 ))

  branches=()
  while IFS= read -r b; do
    [[ -n "$b" ]] && branches+=("$b")
  done < <(git for-each-ref --format='%(refname:short)' refs/heads/ 2>/dev/null)

  branch_count=${#branches[@]}
  if ((!VISUAL)); then
    printf 'OP=branches\nDEFAULT_BRANCH=%s\nBRANCH_COUNT=%s\n' "$default_branch" "$branch_count"
  fi

  max_len=12
  for b in "${branches[@]}"; do
    len=${#b}
    ((len > max_len && len <= 28)) && max_len=$len
  done

  b_idx=0
  b_lines=()
  for b in "${branches[@]}"; do
    b_idx=$((b_idx + 1))
    marker="○"
    is_curr="no"
    if [[ "$b" == "$branch" ]]; then
      marker="●"
      is_curr="yes"
    fi

    upstream=$(git rev-parse --abbrev-ref --symbolic-full-name "${b}@{upstream}" 2>/dev/null || true)
    up_str="[local only]"
    div_str=""
    ahead=0
    behind=0
    if [[ -n "$upstream" ]]; then
      up_str="[$upstream]"
      counts=$(git rev-list --left-right --count "$upstream...$b" 2>/dev/null || printf '0 0')
      behind=${counts%%[[:space:]]*}
      ahead=${counts##*[[:space:]]}
      if ((ahead > 0 && behind > 0)); then
        div_str="ahead $ahead · behind $behind"
      elif ((ahead > 0)); then
        div_str="ahead $ahead"
      elif ((behind > 0)); then
        div_str="behind $behind"
      else
        div_str="in sync"
      fi
    fi

    merged="no"
    merged_str=""
    if [[ "$b" != "$default_branch" ]]; then
      if git merge-base --is-ancestor "$b" "$default_branch" 2>/dev/null; then
        merged="yes"
        merged_str="(merged into $default_branch)"
      fi
    fi

    held_wt=$(git worktree list --porcelain 2>/dev/null | awk -v tb="refs/heads/$b" '
      /^worktree /{wt=$2}
      /^branch /{if ($2 == tb) {print wt}}
    ')
    wt_str=""
    if [[ -n "$held_wt" && "$held_wt" != "$root" ]]; then
      rel_wt=$(rel_path "$held_wt")
      wt_str="[worktree: $rel_wt]"
    fi

    status_str=""
    if [[ "$b" == "$branch" ]]; then
      d_cnt=$(git status --porcelain 2>/dev/null | awk 'NF{n++} END{print n+0}')
      if ((d_cnt > 0)); then status_str="dirty (+$d_cnt)"; else status_str="clean"; fi
    fi

    ts=$(git log -1 --format='%ct' "$b" 2>/dev/null || echo 0)
    stale="no"
    stale_str=""
    if [[ "$b" != "$default_branch" && "$ts" -gt 0 && "$ts" -lt "$cutoff" ]]; then
      stale="yes"
      rel_age=$(git log -1 --format='%cr' "$b" 2>/dev/null || echo "old")
      stale_str="stale ($rel_age)"
    fi

    if ((VISUAL)); then
      details=""
      for part in "$div_str" "$up_str" "$merged_str" "$wt_str" "$stale_str" "$status_str"; do
        if [[ -n "$part" ]]; then
          if [[ -z "$details" ]]; then details="$part"; else details="$details  $part"; fi
        fi
      done
      b_lines+=("│  $marker $(printf "%-${max_len}s  %s" "$b" "$details")")
    else
      printf 'BRANCH_%s_NAME=%s\nBRANCH_%s_CURRENT=%s\nBRANCH_%s_UPSTREAM=%s\nBRANCH_%s_AHEAD=%s\nBRANCH_%s_BEHIND=%s\nBRANCH_%s_MERGED=%s\nBRANCH_%s_WORKTREE=%s\nBRANCH_%s_STALE=%s\n' \
        "$b_idx" "$b" "$b_idx" "$is_curr" "$b_idx" "${upstream:-NONE}" "$b_idx" "$ahead" "$b_idx" "$behind" "$b_idx" "$merged" "$b_idx" "${held_wt:-NONE}" "$b_idx" "$stale"
    fi
  done

  if ((VISUAL)); then
    printf '┌─ BRANCHES · default: %s\n' "$default_branch"
    for l in "${b_lines[@]}"; do
      printf '%s\n' "$l"
    done
    printf '└─\n'
  else
    printf 'VERDICT=OBSERVED\n'
  fi
  exit 0
fi

if [[ "$OP" == topology || "$OP" == tree ]]; then
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  ((VISUAL == 0 && OP_MACHINE == 0)) && VISUAL=1

  branches=()
  while IFS= read -r b; do
    [[ -n "$b" ]] && branches+=("$b")
  done < <(git for-each-ref --format='%(refname:short)' refs/heads/ 2>/dev/null)

  edges=()
  for b in "${branches[@]}"; do
    if [[ "$b" == "$default_branch" ]]; then
      continue
    fi

    best_parent="$default_branch"
    best_depth=0

    mb_def=$(git merge-base "$b" "$default_branch" 2>/dev/null || true)
    if [[ -n "$mb_def" ]]; then
      best_depth=$(git rev-list --count "$mb_def" 2>/dev/null || echo 0)
    fi

    for cand in "${branches[@]}"; do
      if [[ "$cand" == "$b" || "$cand" == "$default_branch" ]]; then
        continue
      fi
      if git merge-base --is-ancestor "$b" "$cand" 2>/dev/null; then
        continue
      fi
      mb_cand=$(git merge-base "$b" "$cand" 2>/dev/null || true)
      if [[ -n "$mb_cand" ]]; then
        depth=$(git rev-list --count "$mb_cand" 2>/dev/null || echo 0)
        if ((depth > best_depth)); then
          best_depth=$depth
          best_parent=$cand
        fi
      fi
    done

    edges+=("$b:$best_parent")
  done

  get_children() {
    local parent="$1"
    ((${#edges[@]} == 0)) && return 0
    for edge in "${edges[@]}"; do
      if [[ "${edge#*:}" == "$parent" ]]; then
        printf '%s\n' "${edge%%:*}"
      fi
    done
  }

  if ((VISUAL)); then
    printf '┌─ BRANCH TOPOLOGY\n'
    root_up=$(git rev-parse --abbrev-ref --symbolic-full-name "${default_branch}@{upstream}" 2>/dev/null || true)
    root_marker="○"
    [[ "$default_branch" == "$branch" ]] && root_marker="●"
    printf '│  %s %s%s\n' "$root_marker" "$default_branch" "${root_up:+ ($root_up)}"

    render_node() {
      local p_node="$1"
      local prefix="$2"
      local kids=()
      while IFS= read -r k; do
        [[ -n "$k" ]] && kids+=("$k")
      done < <(get_children "$p_node")

      local total=${#kids[@]}
      [[ $total -eq 0 ]] && return 0
      local i=0

      for child in "${kids[@]}"; do
        i=$((i + 1))
        local is_last=0
        [[ $i -eq $total ]] && is_last=1

        local branch_char="├── "
        local next_prefix="${prefix}│   "
        if ((is_last)); then
          branch_char="└── "
          next_prefix="${prefix}    "
        fi

        local c_marker="○"
        [[ "$child" == "$branch" ]] && c_marker="●"

        local c_up=$(git rev-parse --abbrev-ref --symbolic-full-name "${child}@{upstream}" 2>/dev/null || true)

        local ahead=$(git rev-list --count "${p_node}..${child}" 2>/dev/null || echo 0)
        local behind=$(git rev-list --count "${child}..${p_node}" 2>/dev/null || echo 0)

        local rel_info=""
        if ((ahead == 0)); then
          rel_info="(merged)"
        elif ((behind > 0)); then
          rel_info="(ahead $ahead · behind $behind)"
        else
          rel_info="(ahead $ahead)"
        fi

        local stacked_info=""
        if [[ "$p_node" != "$default_branch" ]]; then
          stacked_info="[stacked]"
        fi

        local wt_tag=""
        local held=$(git worktree list --porcelain 2>/dev/null | awk -v tb="refs/heads/$child" '
          /^worktree /{wt=$2}
          /^branch /{if ($2 == tb) {print wt}}
        ')
        if [[ -n "$held" && "$held" != "$root" ]]; then
          local r_wt=$(rel_path "$held")
          wt_tag="[worktree: $r_wt]"
        fi

        local details="$rel_info"
        [[ -n "$stacked_info" ]] && details="$details $stacked_info"
        [[ -n "$wt_tag" ]] && details="$details $wt_tag"
        [[ -n "$c_up" ]] && details="$details ($c_up)"

        printf '│  %s%s%s %s %s\n' "$prefix" "$branch_char" "$c_marker" "$child" "$details"

        render_node "$child" "$next_prefix"
      done
    }

    render_node "$default_branch" ""
    printf '└─\n'
  else
    printf 'OP=topology\nDEFAULT_BRANCH=%s\nNODE_COUNT=%s\n' "$default_branch" "${#edges[@]}"
    idx=0
    if ((${#edges[@]} > 0)); then
      for edge in "${edges[@]}"; do
        idx=$((idx + 1))
        b="${edge%%:*}"
        p="${edge#*:}"
        ahead=$(git rev-list --count "$p..$b" 2>/dev/null || echo 0)
        behind=$(git rev-list --count "$b..$p" 2>/dev/null || echo 0)
        printf 'NODE_%s_BRANCH=%s\nNODE_%s_PARENT=%s\nNODE_%s_AHEAD=%s\nNODE_%s_BEHIND=%s\n' \
          "$idx" "$b" "$idx" "$p" "$idx" "$ahead" "$idx" "$behind"
      done
    fi
    printf 'VERDICT=OBSERVED\n'
  fi
  exit 0
fi

if [[ "$OP" == cleanup ]]; then
  [[ "$NO_FETCH" -eq 1 ]] || git fetch --quiet --prune "$REMOTE" >/dev/null 2>&1 || true

  merged=$(git branch --merged "$default_branch" --format='%(refname:short)' 2>/dev/null \
    | grep -vxE "$default_branch|main|master" | awk 'NF{n++} END{print n+0}')

  cutoff=$(( $(date +%s) - STALE_DAYS * 86400 ))
  stale=0; unsynced=0
  while IFS=$'\t' read -r ref ts up; do
    [[ -n "$ref" ]] || continue
    [[ "$ref" == "$default_branch" ]] && continue
    ((ts < cutoff)) && stale=$((stale + 1))
    [[ -z "$up" ]] && unsynced=$((unsynced + 1))
  done < <(git for-each-ref --format='%(refname:short)%09%(committerdate:unix)%09%(upstream:short)' refs/heads/ 2>/dev/null)

  gone=$(git for-each-ref --format='%(upstream:track)' refs/heads/ 2>/dev/null | grep -c 'gone' || true)
  stashes=$(git stash list 2>/dev/null | awk 'NF{n++} END{print n+0}')
  oldest_stash=$(git stash list --format='%cr' 2>/dev/null | tail -1)
  size=$(git count-objects -vH 2>/dev/null | awk '/^size-pack:/{print $2 $3}')
  loose_size=$(git count-objects -vH 2>/dev/null | awk '/^size:/{print $2 $3}')
  loose=$(git count-objects -v 2>/dev/null | awk '/^count:/{print $2}')
  junk=$(git ls-files 2>/dev/null | grep -cE '(^|/)(\.DS_Store|Thumbs\.db|npm-debug\.log|\.env\.bak)$' || true)

  printf 'OP=cleanup\nDEFAULT_BRANCH=%s\nBRANCHES_MERGED=%s\nBRANCHES_STALE=%s\nBRANCHES_UNSYNCED=%s\nBRANCHES_GONE=%s\nSTASHES=%s\nOLDEST_STASH=%s\nPACKED_SIZE=%s\nLOOSE_SIZE=%s\nLOOSE_OBJECTS=%s\nTRACKED_JUNK=%s\nSTALE_DAYS=%s\n' \
    "$default_branch" "$merged" "$stale" "$unsynced" "${gone:-0}" "$stashes" "${oldest_stash:-none}" "${size:-unknown}" "${loose_size:-unknown}" "${loose:-0}" "${junk:-0}" "$STALE_DAYS"

  # The verdict covers only what needs a human decision: which branch to delete,
  # whether a stash is still wanted, whether junk should be untracked. Loose
  # objects are deliberately excluded — git creates them on every commit and
  # packs them during routine `gc`, so counting them made DIRTY fire on any
  # repo touched since its last repack. A verdict that is always DIRTY gets
  # ignored, which is how a real forgotten stash slips past.
  if ((merged + stale + unsynced + stashes + junk > 0)); then
    printf 'VERDICT=DIRTY\n'
  else
    printf 'VERDICT=CLEAN\n'
  fi

  # Loose objects are a maintenance hint (tier 2), not repo dirt. Report them
  # separately so `gc` can still be suggested against a CLEAN verdict.
  ((${loose:-0} > 500)) && printf 'SUGGEST=gc\n'
  exit 0
fi

if [[ "$OP" == scan ]]; then
  last_tag=$(git describe --tags --abbrev=0 2>/dev/null || true)
  range=${last_tag:+$last_tag..HEAD}
  subjects=$(git log --no-merges --format='%s' ${range:-} 2>/dev/null || true)
  total=$(printf '%s\n' "$subjects" | awk 'NF{n++} END{print n+0}')

  printf 'OP=scan\nSINCE=%s\nCOMMITS=%s\n' "${last_tag:-repo-root}" "$total"
  for t in feat fix docs refactor test chore perf ci; do
    n=$(printf '%s\n' "$subjects" | grep -cE "^$t(\(|!|:)" || true)
    ((n > 0)) && printf '%s=%s\n' "$(printf '%s' "$t" | tr '[:lower:]' '[:upper:]')" "$n"
  done
  other=$(printf '%s\n' "$subjects" | grep -vcE '^(feat|fix|docs|refactor|test|chore|perf|ci)(\(|!|:)' || true)
  ((other > 0)) && printf 'UNCONVENTIONAL=%s\n' "$other"
  printf '%s\n' "$subjects" | grep -qE '^[a-z]+(\(.*\))?!:|BREAKING CHANGE' && printf 'BREAKING=yes\n'

  if ((total == 0)); then printf 'VERDICT=NOTHING_TO_DO\n'; exit 2; fi
  printf 'VERDICT=CLEAN\n'
  exit 0
fi

if [[ "$OP" == classify ]]; then
  target_ref="${PATH_ARGS[0]:-${branch:-HEAD}}"
  ref_sha=$(git rev-parse -q --verify "$target_ref" 2>/dev/null || true)
  if [[ -z "$ref_sha" ]]; then
    printf 'OP=classify\nREF=%s\nVERDICT=NOT_FOUND\n' "$target_ref"
    exit 1
  fi

  upstream=$(git rev-parse --abbrev-ref --symbolic-full-name "${target_ref}@{upstream}" 2>/dev/null || true)
  ahead=0; behind=0; published=no
  if [[ -n "$upstream" ]]; then
    published=yes
    counts=$(git rev-list --left-right --count "$upstream...$target_ref" 2>/dev/null || printf '0 0')
    behind=${counts%%[[:space:]]*}
    ahead=${counts##*[[:space:]]}
  else
    upstream=NONE
  fi

  dependents=$(git branch --format='%(refname:short)' --contains "$ref_sha" 2>/dev/null | grep -vxE "$target_ref|$default_branch" | paste -sd, - || true)
  dep_count=0
  [[ -n "$dependents" ]] && dep_count=$(printf '%s\n' "$dependents" | tr ',' '\n' | awk 'NF{n++} END{print n+0}')

  protected=no
  case "$target_ref" in
    "$default_branch"|main|master|production|release/*) protected=yes ;;
  esac

  suggested_class=PRIVATE
  evidence=local-only
  if [[ "$protected" == yes ]]; then
    suggested_class=SHARED
    evidence=protected-branch
  elif [[ "$dep_count" -gt 0 ]]; then
    suggested_class=SHARED
    evidence="dependents:$dependents"
  elif [[ "$published" == yes ]]; then
    suggested_class=PUBLISHED_SOLO
    evidence="upstream:$upstream"
  fi

  printf 'OP=classify\nREF=%s\nSHA=%s\nUPSTREAM=%s\nAHEAD=%s\nBEHIND=%s\nPUBLISHED=%s\nDEPENDENTS=%s\nDEPENDENT_BRANCHES=%s\nPROTECTED=%s\nSUGGESTED_CLASS=%s\nEVIDENCE=%s\nVERDICT=CLASSIFIED\n' \
    "$target_ref" "${ref_sha:0:7}" "$upstream" "$ahead" "$behind" "$published" "$dep_count" "${dependents:-NONE}" "$protected" "$suggested_class" "$evidence"
  exit 0
fi

if [[ "$OP" == diffsum ]]; then
  cached_flag="--cached"
  staged_names=$(git diff --cached --name-only 2>/dev/null || true)
  if [[ -z "$staged_names" ]]; then
    cached_flag=""
  fi

  stat_summary=$(git diff $cached_flag --shortstat 2>/dev/null || true)
  files=$(printf '%s\n' "$stat_summary" | awk '/changed/{print $1+0}')
  ins=$(printf '%s\n' "$stat_summary" | awk '/insertion/{print $4+0}')
  del=$(printf '%s\n' "$stat_summary" | awk '/deletion/{print $6+0}')
  [[ -z "$files" ]] && files=0
  [[ -z "$ins" ]] && ins=0
  [[ -z "$del" ]] && del=0

  names=$(git diff $cached_flag --name-only 2>/dev/null || true)
  
  type_hint=chore
  scope_hint=root
  tests_touched=no
  
  if printf '%s\n' "$names" | grep -Eq 'test|spec|\.evals'; then
    tests_touched=yes
  fi
  
  if [[ -z "$names" ]]; then
    type_hint=none
    scope_hint=none
  elif printf '%s\n' "$names" | grep -Eq '^docs/|README|\.md$'; then
    type_hint=docs
    scope_hint=docs
  elif printf '%s\n' "$names" | grep -Eq '^tests/|__tests__/'; then
    type_hint=test
    scope_hint=tests
  elif printf '%s\n' "$names" | grep -Eq '^\.github/|^\.ci/'; then
    type_hint=ci
    scope_hint=ci
  elif printf '%s\n' "$names" | grep -Eq '^skills/repo-governance/'; then
    type_hint=feat
    scope_hint=governance
  elif printf '%s\n' "$names" | grep -Eq '^skills/git-ops/'; then
    type_hint=feat
    scope_hint=git-ops
  elif printf '%s\n' "$names" | grep -Eq '^skills/repo-guardrails/'; then
    type_hint=feat
    scope_hint=guardrails
  elif printf '%s\n' "$names" | grep -Eq '^src/scripts/|^scripts/'; then
    type_hint=refactor
    scope_hint=scripts
  fi

  top_files=$(git diff $cached_flag --stat 2>/dev/null | head -n 5 | tr '\n' ';' || true)

  printf 'OP=diffsum\nCACHED=%s\nFILES=%s\nINS=%s\nDEL=%s\nTYPE_HINT=%s\nSCOPE_HINT=%s\nTESTS_TOUCHED=%s\nTOP_FILES=%s\nVERDICT=SUMMARIZED\n' \
    "${cached_flag:+yes}" "$files" "$ins" "$del" "$type_hint" "$scope_hint" "$tests_touched" "${top_files:-none}"
  exit 0
fi

if [[ "$OP" == conflicts || "$OP" == triage ]]; then
  interrupted=NONE
  target=NONE
  for item in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_START; do
    marker=$(git rev-parse --git-path "$item" 2>/dev/null || true)
    if [[ -n "$marker" && -e "$marker" ]]; then
      interrupted=$item
      break
    fi
  done
  if [[ "$interrupted" == NONE ]]; then
    for item in rebase-merge rebase-apply; do
      marker=$(git rev-parse --git-path "$item" 2>/dev/null || true)
      if [[ -n "$marker" && -e "$marker" ]]; then
        interrupted=REBASE
        target=$(cat "$marker/onto_name" 2>/dev/null || cat "$marker/onto" 2>/dev/null || printf 'UNKNOWN')
        break
      fi
    done
  fi

  conflict_files=$(git status --porcelain 2>/dev/null | awk '/^(UU|AA|UD|DU|DD|AU|UA) /{print $2}' | paste -sd, - || true)
  conflict_count=0
  [[ -n "$conflict_files" ]] && conflict_count=$(printf '%s\n' "$conflict_files" | tr ',' '\n' | awk 'NF{n++} END{print n+0}')

  recovery_ref=$(git rev-parse -q --short 'HEAD@{1}' 2>/dev/null || printf 'HEAD')

  printf 'OP=conflicts\nINTERRUPTED=%s\nTARGET=%s\nCONFLICT_COUNT=%s\nCONFLICT_FILES=%s\nRECOVERY_POINT=%s\nVERDICT=%s\n' \
    "$interrupted" "$target" "$conflict_count" "${conflict_files:-NONE}" "$recovery_ref" "${interrupted:-NONE}"
  exit 0
fi

if [[ "$OP" == switch-check ]]; then
  target_branch="${PATH_ARGS[0]:-${1:-}}"
  if [[ -z "$target_branch" ]]; then
    printf 'OP=switch-check\nVERDICT=BLOCKED\nBLOCKER=missing-target-branch\n'
    exit 1
  fi

  held_worktree=$(git worktree list --porcelain 2>/dev/null | awk -v tb="refs/heads/$target_branch" '
    /^worktree /{wt=$2}
    /^branch /{if ($2 == tb) {print wt}}
  ')

  dirty_count=$(git status --porcelain 2>/dev/null | awk 'NF{n++} END{print n+0}')
  
  clobber_risk=no
  if ((dirty_count > 0)); then
    if ! git checkout --dry-run "$target_branch" >/dev/null 2>&1 && ! git checkout -b "$target_branch" --dry-run >/dev/null 2>&1; then
      clobber_risk=yes
    fi
  fi

  safe_switch=yes
  [[ -n "$held_worktree" || "$clobber_risk" == yes ]] && safe_switch=no

  printf 'OP=switch-check\nTARGET_BRANCH=%s\nWORKTREE_HELD=%s\nDIRTY_COUNT=%s\nCLOBBER_RISK=%s\nSAFE_SWITCH=%s\nVERDICT=%s\n' \
    "$target_branch" "${held_worktree:-NONE}" "$dirty_count" "$clobber_risk" "$safe_switch" "$([[ "$safe_switch" == yes ]] && printf 'SAFE' || printf 'UNSAFE')"
  exit 0
fi
# ---------------------------------------------------------------------------

staged_count=$(git diff --cached --name-only 2>/dev/null | awk 'NF{n++} END{print n+0}')
unstaged_count=$(git status --porcelain 2>/dev/null | awk 'substr($0,1,2)!="??" && substr($0,2,1)!=" "{n++} END{print n+0}')
untracked_count=$(git status --porcelain 2>/dev/null | awk 'substr($0,1,2)=="??"{n++} END{print n+0}')
outgoing=0
blockers=()
warnings=()

add_blocker() { blockers+=("$1"); }
add_warning() { warnings+=("$1"); }

if [[ "$OP" == commit || "$OP" == push || "$OP" == ship ]]; then
  if [[ -z "$branch" ]]; then
    add_blocker detached-head
  elif [[ "$branch" == "$default_branch" && "$ALLOW_MAIN" -ne 1 ]]; then
    add_blocker "direct-write-to-default-branch:$branch"
  fi

  staged_names=$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null || true)
  if [[ -n "$staged_names" ]]; then
    if printf '%s\n' "$staged_names" | grep -Eq '(^|/)\.env($|\.)'; then
      add_blocker staged-env-file
    fi
    if printf '%s\n' "$staged_names" | grep -Eq '(^|/)(_archive|_backups|node_modules|dist|build)(/|$)'; then
      add_blocker staged-generated-or-stale-directory
    fi
    # Local companions (*.local.*, *.local/) hold personal notes; never staged.
    if printf '%s\n' "$staged_names" | grep -Eq "$GIT_STACK_LOCAL_COMPANION_RE"; then
      add_blocker staged-local-companion
    fi

    added_lines=$(git diff --cached --no-ext-diff --unified=0 2>/dev/null | awk '/^\+\+\+/{next} /^\+/{print}' || true)
    if printf '%s\n' "$added_lines" | grep -Eq "$GIT_STACK_SECRET_RE"; then
      add_blocker staged-secret-pattern
    fi

    # Escalate to gitleaks when it is installed. The regex above is the floor,
    # not the ceiling: it only matches known vendor prefixes. gitleaks adds
    # entropy detection and ~170 rules. Never a hard dependency — an absent
    # scanner produces a hint, not a blocker.
    gitleaks_scan >/dev/null
    case $? in
      1) add_blocker gitleaks-detected-secret ;;
      2) add_warning "$GIT_STACK_GITLEAKS_HINT" ;;
      3) add_warning gitleaks-error-skipped ;;
    esac
    if printf '%s\n' "$added_lines" | grep -Eq '(/Users/[A-Za-z0-9._-]+/|/home/[A-Za-z0-9._-]+/)'; then
      add_blocker staged-absolute-user-path
    fi

    large_files=0
    while IFS= read -r path; do
      [[ -f "$path" ]] || continue
      if stat -f '%z' "$path" >/dev/null 2>&1; then
        size=$(stat -f '%z' "$path")
      else
        size=$(stat -c '%s' "$path" 2>/dev/null || printf 0)
      fi
      ((size > 512000)) && large_files=$((large_files + 1))
    done <<< "$staged_names"
    ((large_files > 0 && ALLOW_LARGE != 1)) && add_blocker "staged-files-over-500KB:$large_files"
  fi

  if [[ ! -f .gitignore ]]; then
    add_blocker missing-gitignore
  else
    grep -Eq '(^|/)\.env([.*]|$)' .gitignore || add_warning gitignore-missing-env-pattern
    # Local companions (OPF §3.5, make-a-change check G1): `*.local.*` must be
    # ignored, and an existing `.octopus.local/` must be ignored too.
    if ! grep -Eq '^[[:space:]]*/?\*\.local\.\*[[:space:]]*$' .gitignore ||
       { [[ -d .octopus.local ]] && ! git check-ignore -q --no-index .octopus.local/ 2>/dev/null; }; then
      add_warning gitignore-missing-local-pattern
    fi
  fi

  # A tracked local companion (OPF §3.5, make-a-change check G2) is an error to
  # report, not to fix silently: untracking it (git rm --cached) is the owner's
  # decision.
  tracked_local=$(git ls-files 2>/dev/null | grep -Ec "$GIT_STACK_LOCAL_COMPANION_RE" || true)
  ((${tracked_local:-0} > 0)) && add_warning "tracked-local-companion:$tracked_local"

  if ! bash "$SCRIPT_DIR/check-author-email.sh" --staged >/dev/null 2>&1; then
    add_warning author-email-leak
  fi
fi

if [[ "$OP" == push || "$OP" == tag || "$OP" == release || "$OP" == ship ]]; then
  if ! git remote get-url "$REMOTE" >/dev/null 2>&1; then
    add_blocker "missing-remote:$REMOTE"
  elif [[ "$NO_FETCH" -ne 1 ]] && ! git fetch --quiet "$REMOTE" >/dev/null 2>&1; then
    add_blocker "fetch-failed:$REMOTE"
  fi

  upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null || true)
  if [[ -n "$upstream" ]]; then
    counts=$(git rev-list --left-right --count "$upstream...HEAD" 2>/dev/null || printf '0 0')
    behind=${counts%%[[:space:]]*}
    ahead=${counts##*[[:space:]]}
    outgoing=$ahead
    ((behind > 0)) && add_blocker "branch-behind-upstream:$behind"
    if ((ahead > 0)) && ! bash "$SCRIPT_DIR/check-author-email.sh" --range "$upstream..HEAD" >/dev/null 2>&1; then
      add_warning outgoing-author-email-leak
    fi
  else
    outgoing=$(git rev-list --count HEAD 2>/dev/null || printf 0)
    if [[ "$OP" == tag || "$OP" == release ]]; then add_blocker no-upstream; else add_warning no-upstream; fi
  fi

  if [[ "$OP" == tag && "$outgoing" -gt 0 ]]; then
    add_blocker "unpushed-commits:$outgoing"
  fi

  if [[ "$OP" == push || "$OP" == release || "$OP" == ship ]]; then
    bash "$SCRIPT_DIR/check-manifests.sh" >/dev/null 2>&1
    manifest_exit=$?
    if [[ "$manifest_exit" -eq 1 ]]; then
      if [[ "$OP" == release ]]; then add_blocker manifest-version-drift; else add_warning manifest-version-drift; fi
    fi
  fi
fi

if [[ "$OP" == tag || "$OP" == release ]]; then
  [[ -n "$VERSION" ]] || add_blocker missing-version
  VERSION=${VERSION#v}
  [[ -z "$VERSION" || "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] || add_blocker invalid-version
  [[ "$branch" == "$default_branch" ]] || add_blocker "tag-requires-default-branch:$default_branch"
  [[ -z "$(git status --porcelain 2>/dev/null)" ]] || add_blocker dirty-working-tree
  [[ -z "$VERSION" ]] || ! git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null || add_blocker "tag-exists:v$VERSION"
fi

printf 'OP=%s\nMODE=%s\nBRANCH=%s\nDEFAULT_BRANCH=%s\nSTAGED=%s\nUNSTAGED=%s\nUNTRACKED=%s\nOUTGOING=%s\n' \
  "$OP" "$MODE" "${branch:-DETACHED}" "$default_branch" "$staged_count" "$unstaged_count" "$untracked_count" "$outgoing"
if ((${#warnings[@]})); then
  for item in "${warnings[@]}"; do printf 'WARNING=%s\n' "$item"; done
fi

if ((${#blockers[@]})); then
  printf 'VERDICT=BLOCKED\n'
  for item in "${blockers[@]}"; do printf 'BLOCKER=%s\n' "$item"; done
  exit 1
fi

if [[ "$MODE" == check ]]; then
  if [[ "$OP" == commit && "$staged_count" -eq 0 ]]; then
    printf 'VERDICT=NOTHING_TO_DO\n'
    exit 2
  fi
  if [[ "$OP" == push && "$staged_count" -eq 0 && "$outgoing" -eq 0 ]]; then
    printf 'VERDICT=NOTHING_TO_DO\n'
    exit 2
  fi
  if [[ "$OP" == ship && "$staged_count" -eq 0 && "$outgoing" -eq 0 ]]; then
    printf 'VERDICT=NOTHING_TO_DO\n'
    exit 2
  fi
  printf 'VERDICT=CLEAN\n'
  exit 0
fi

if [[ "$OP" == commit ]]; then
  if ((staged_count > 0)); then
    if [[ -z "$MESSAGE" ]]; then
      printf 'VERDICT=BLOCKED\nBLOCKER=missing-commit-message\n'
      exit 1
    fi
    if ! git commit -m "$MESSAGE" >/dev/null; then
      printf 'VERDICT=BLOCKED\nBLOCKER=commit-failed\n'
      exit 1
    fi
    printf 'COMMIT=%s\n' "$(git log -1 --format='%h %s')"
  fi
fi

if [[ "$OP" == push ]]; then
  if git rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
    git push --quiet || { printf 'VERDICT=BLOCKED\nBLOCKER=push-failed\n'; exit 1; }
  else
    git push --quiet --set-upstream "$REMOTE" "$branch" || { printf 'VERDICT=BLOCKED\nBLOCKER=push-failed\n'; exit 1; }
  fi
  printf 'PUSHED=%s->%s/%s\n' "$branch" "$REMOTE" "$branch"
elif [[ "$OP" == ship ]]; then
  commit_created=no
  commit_sha=""
  commit_subj=""
  if ((staged_count > 0)); then
    if [[ -z "$MESSAGE" ]]; then
      printf 'VERDICT=BLOCKED\nBLOCKER=missing-commit-message\n'
      exit 1
    fi
    if ! git commit -m "$MESSAGE" >/dev/null; then
      printf 'VERDICT=BLOCKED\nBLOCKER=commit-failed\n'
      exit 1
    fi
    commit_created=yes
    commit_sha=$(git log -1 --format='%h')
    commit_subj=$(git log -1 --format='%s')
    printf 'COMMIT=%s %s\n' "$commit_sha" "$commit_subj"
  fi

  if git rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
    git push --quiet || { printf 'VERDICT=BLOCKED\nBLOCKER=push-failed\n'; exit 1; }
  else
    git push --quiet --set-upstream "$REMOTE" "$branch" || { printf 'VERDICT=BLOCKED\nBLOCKER=push-failed\n'; exit 1; }
  fi
  printf 'PUSHED=%s->%s/%s\n' "$branch" "$REMOTE" "$branch"

  upstream_sha=$(git rev-parse -q --verify '@{upstream}' 2>/dev/null || true)
  head_sha=$(git rev-parse -q --verify HEAD 2>/dev/null || true)
  if [[ "$upstream_sha" != "$head_sha" ]]; then
    printf 'VERDICT=BLOCKED\nBLOCKER=postcondition-failed:head-diverged-from-upstream\n'
    exit 1
  fi
  printf 'POSTCONDITION=VERIFIED\n'

  if ((VISUAL)); then
    c_info="${commit_sha:-$(git log -1 --format='%h')} ${commit_subj:-$(git log -1 --format='%s')}"
    printf '┌─ SHIPPED · %s · %s\n' "$branch" "${commit_sha:-$(git log -1 --format='%h')}"
    printf '│ commit   %s\n' "$c_info"
    printf '│ push     %s -> %s/%s\n' "$branch" "$REMOTE" "$branch"
    printf '│ status   clean · in sync with remote\n'
    printf '└─\n'
  fi
elif [[ "$OP" == tag ]]; then
  git tag -a "v$VERSION" -m "Release v$VERSION" || { printf 'VERDICT=BLOCKED\nBLOCKER=tag-failed\n'; exit 1; }
  printf 'TAGGED=v%s\n' "$VERSION"
  if ((PUBLISH_TAG)); then
    git push --quiet "$REMOTE" "v$VERSION" || { printf 'VERDICT=BLOCKED\nBLOCKER=tag-push-failed\n'; exit 1; }
    printf 'PUBLISHED_TAG=%s/v%s\n' "$REMOTE" "$VERSION"
  fi
elif [[ "$OP" == release ]]; then
  printf 'VERDICT=CLEAN\nNEXT=bump-changelog-then-run-tag\n'
  exit 0
fi

printf 'VERDICT=DONE\n'
