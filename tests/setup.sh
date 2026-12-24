#!/usr/bin/env bash
# Builds every interpreter so the test harness can run them.
# Idempotent — safe to run repeatedly.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
interp="$repo/interpreters"

log() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[warn]\033[0m %s\n' "$*"; }

# ---- system packages ------------------------------------------------------

need_apt=()
command -v ocamlopt  >/dev/null || need_apt+=("ocaml")
command -v guile     >/dev/null || need_apt+=("guile-3.0")
command -v perl      >/dev/null || need_apt+=("perl")
command -v node      >/dev/null || warn "node is not installed; homespring.js and Quin's interpreter will be unavailable"
command -v cargo     >/dev/null || warn "cargo is not installed; Addison Bean's Rust interpreter will be unavailable"

if [ ${#need_apt[@]} -gt 0 ]; then
    log "installing system packages: ${need_apt[*]}"
    sudo apt-get update
    sudo apt-get install -y "${need_apt[@]}"
fi

# Applies $here/patches/$1.patch inside the submodule $2 if it's not already
# applied. Uses `git apply --check` as the source of truth.
#
# .gitmodules sets "ignore = dirty" on the patched submodules, so git status
# (and the unpushed-code scan) won't show edits made straight in them. Compare
# the submodule's changes with the patch instead, so such edits aren't lost.
apply_patch() {
    local patch="$here/patches/$1.patch"
    local dir="$2"
    ( cd "$dir"
      if git apply --check --whitespace=nowarn "$patch" >/dev/null 2>&1; then
          log "  applying $(basename "$patch")"
          git apply --whitespace=nowarn "$patch"
      elif git apply --check --whitespace=nowarn --reverse "$patch" >/dev/null 2>&1; then
          : # already applied
      else
          warn "  could not apply or verify $(basename "$patch") against $dir"
          exit 0
      fi
      if [ "$(git diff --no-ext-diff | git patch-id --stable)" != "$(git patch-id --stable < "$patch")" ]; then
          warn "  $dir has changes $(basename "$patch") doesn't; to keep them: git -C $dir diff > $patch"
      fi
    )
}

# ---- Joe Neeman (OCaml, 2005) --------------------------------------------
# Patch fixes OCaml >= 4.07 build errors, adds HS_QUIET/HS_TICKS/HS_LIMIT
# env-var controls, and handles EOF on stdin gracefully.

joe="$interp/2005-joe-neeman"
log "building Joe Neeman's OCaml interpreter"
apply_patch 2005-joe-neeman "$joe"
(
    cd "$joe"
    GTKLIBS=" " OCAMLFLAGS=" " ./configure >/dev/null
    # clean first: objects left from an older OCaml can't be linked with new
    # ones, and make only notices when a source file changes. Takes seconds.
    (cd src && make clean && make hsrun_opt) >/dev/null
)
log "  built $joe/src/hsrun_opt"

# ---- Jeff Binder (Guile Scheme, 2003) ------------------------------------
# Needs execute bit; patched so EOF on stdin does not cause the interpreter
# to exit early.

jeff="$interp/2003-jeff-binder"
log "preparing Jeff Binder's Guile interpreter"
chmod +x "$jeff/hs"
apply_patch 2003-jeff-binder "$jeff"
log "  ready"

# ---- Cal Henderson (Perl, 2003) ------------------------------------------

cal="$interp/2003-cal-henderson"
log "building Cal Henderson's Perl module"
(
    cd "$cal"
    # always regenerate: a Makefile left from an older perl names that perl's
    # Config.pm, and make stops when it's gone
    perl Makefile.PL >/dev/null
    make >/dev/null
)
log "  built $cal/blib/"

# ---- Quin Kennedy (Node.js, 2012) ----------------------------------------
# Nothing to build; the script is loaded directly by node at runtime.

log "Quin Kennedy's Node.js interpreter needs no build step"

# ---- Cal Henderson (homespring.js, 2017) ---------------------------------
# Nothing to build; the library is loaded directly by our driver.

log "homespring.js needs no build step"

# ---- Martijn Arts (JavaScript, 2018) -------------------------------------
# Nothing to build; loaded as an ES module by the .mjs driver.

log "Martijn Arts's homespring-js needs no build step"

# ---- James Thistlewood (JavaScript, 2023) --------------------------------
# Nothing to build; the driver loads index.js into a vm sandbox with
# stubbed DOM.

log "James Thistlewood's homespring-visualizer needs no build step"

# ---- Addison Bean (Rust, 2017) -------------------------------------------
# The crate itself is an unfinished WIP — Program::execute is still
# `unimplemented!()` for River programs and main.rs is a hardcoded demo.
# To get the harness to exercise whatever DOES work, we build a separate
# driver under tests/patches/addison_bean_driver that depends on the
# submodule as a path dep and runs a minimal tick loop (skipping the two
# tick phases whose Node::tick arm is unimplemented).

addison_driver="$here/patches/addison_bean_driver"
if command -v cargo >/dev/null; then
    log "building Addison Bean driver"
    (cd "$addison_driver" && cargo build --release >/dev/null)
    log "  built $addison_driver/target/release/addison_bean_driver"
else
    warn "skipping Addison Bean driver build (cargo missing)"
fi

log "all interpreters ready. Run  \`python3 $here/run.py\`  to execute the tests."
