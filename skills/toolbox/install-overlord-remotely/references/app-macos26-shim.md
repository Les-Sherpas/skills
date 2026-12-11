# Fix Overlord.app on macOS 26 (error -10669) — only when the launcher is a script

**Check both files first; never shim blindly.** Cask 5.2.0 already solves `-10669`: its
`Contents/MacOS/Overlord` is a Mach-O whose only job is to exec `Contents/Resources/launcher.sh`,
a bash script that installs the LaunchAgents if needed, waits for the daemon and opens the web
app. The app is therefore *already* in the shimmed shape, and the recipe below is destructive on
it: `cp MacOS/Overlord Resources/launcher.sh` overwrites the real launcher script with the Mach-O,
after which the app execs `/bin/bash` on a binary and dies silently — `open` still returns `0`,
no window and no tab appear. One command distinguishes the two layouts:

```bash
ssh <alias> 'file /Applications/Overlord.app/Contents/MacOS/Overlord \
  /Applications/Overlord.app/Contents/Resources/launcher.sh; \
  head -1 /Applications/Overlord.app/Contents/Resources/launcher.sh'
```

- main executable `Mach-O` **and** `launcher.sh` exists starting with `#!/bin/bash` → already
  correct, nothing to do, go to step 7.
- main executable a `Bourne-Again shell script` → old cask, apply the shim below (its guard
  refuses anyway).
- main executable `Mach-O` whose `strings` mention `Resources/launcher.sh` while that file is
  missing or is itself a Mach-O → someone shimmed a 5.2.0+ app; reinstall the cask:

  ```bash
  ssh <alias> 'zsh -lc '"'"'export HOMEBREW_GITHUB_API_TOKEN="$(cat ~/.brew-token)"
    brew reinstall --cask <org>/tap/overlord'"'"'
  ```

  (stage `~/.brew-token` from `<tap-reader>` first, as in step 4).

When the launcher *is* a script, LaunchServices on macOS 26.5.2 refuses to launch it:

```
$ open -a /Applications/Overlord.app
_LSOpenURLsWithCompletionHandler() failed for the application /Applications/Overlord.app with error -10669.
```

It fails from Finder too, and from a `.command` opened in the Aqua session — it is not a session
or quarantine problem (`xattr -l` is empty, `codesign --verify` passes, and Mimic, also ad-hoc
signed but a Mach-O, opens fine). Minimal proof: an app bundle with a `#!/bin/bash` executable
fails `-10669`; the same bundle with `/usr/bin/true` copied in opens.

Fix: keep the script, replace the executable with a Mach-O shim that execs it, re-sign ad hoc.

```bash
ssh <alias> 'bash -s' <<'EOS'
set -e
APP=/Applications/Overlord.app
case "$(file -b "$APP/Contents/MacOS/Overlord")" in
  *Mach-O*) echo "main executable is already Mach-O; refusing to overwrite launcher.sh"; exit 0;;
esac
if [ -e "$APP/Contents/Resources/launcher.sh" ]; then
  echo "Resources/launcher.sh already exists; refusing"; exit 1
fi
cp "$APP/Contents/MacOS/Overlord" "$APP/Contents/Resources/launcher.sh"
chmod 755 "$APP/Contents/Resources/launcher.sh"
cat > /tmp/ovl-shim.c <<'C'
#include <mach-o/dyld.h>
#include <libgen.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(void) {
    char exe[PATH_MAX], real[PATH_MAX], dir[PATH_MAX], script[PATH_MAX];
    uint32_t size = sizeof exe;
    if (_NSGetExecutablePath(exe, &size) != 0) return 1;
    if (!realpath(exe, real)) return 1;
    strncpy(dir, real, sizeof dir - 1); dir[sizeof dir - 1] = 0;
    snprintf(script, sizeof script, "%s/../Resources/launcher.sh", dirname(dir));
    char *argv[] = { "/bin/bash", script, NULL };
    execv("/bin/bash", argv);
    return 127;
}
C
clang -O2 -o "$APP/Contents/MacOS/Overlord" /tmp/ovl-shim.c
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
rm -f /tmp/ovl-shim.c
open -a "$APP" && echo "app launches"
EOS
```

The script computes `contents` from `$0`, so `Resources/launcher.sh` resolves
`Contents/Resources/install` correctly. Re-check both files after any `brew upgrade --cask
overlord`: a rebuild can ship either layout, and the failure to watch for is a Mach-O main
executable with a missing or binary `launcher.sh`, which opens nothing and returns 0.
