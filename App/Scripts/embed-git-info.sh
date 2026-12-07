#!/bin/bash
# Szkolny iOS — wpisuje informacje o rewizji git do Info.plist zbudowanej aplikacji.
# Odpowiednik mechanizmu z oryginalnej aplikacji (gitInfo w build.gradle) — NIE USUWAĆ:
# wersje „release” bez opublikowanej rewizji publicznego repozytorium są blokowane (wymóg licencji).
set -u
PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
REPO_DIR="${SRCROOT}/.."

if ! command -v git >/dev/null 2>&1 || ! git -C "$REPO_DIR" rev-parse HEAD >/dev/null 2>&1; then
  echo "warning: brak repozytorium git — informacje o rewizji nie zostaną zapisane"
  exit 0
fi

COMMIT=$(git -C "$REPO_DIR" rev-parse HEAD)
REMOTE=$(git -C "$REPO_DIR" config --get remote.origin.url || true)
# usuń dane uwierzytelniające z adresu (https://user:token@host/...)
REMOTE=$(printf '%s' "$REMOTE" | sed -E 's#^(https?://)[^/@]+@#\1#')
if [ -n "$(git -C "$REPO_DIR" status --porcelain --untracked-files=no)" ]; then DIRTY=1; else DIRTY=0; fi

set_key() {
  /usr/libexec/PlistBuddy -c "Set :$1 $2" "$PLIST" 2>/dev/null || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$PLIST"
}
set_key SzkolnyGitCommit "$COMMIT"
set_key SzkolnyGitRemote "$REMOTE"
set_key SzkolnyGitDirty "$DIRTY"
echo "Szkolny: commit $COMMIT, remote $REMOTE, dirty $DIRTY"
