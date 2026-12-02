# Project cleanup and local backup policy — 2026-12-02

Project: `/Users/shangbao666/Desktop/pro/HiHey`. No cloud data, deployed functions, account settings, balances or accepted social workflows were changed or retested.

## Cleanup

Deleted **51 files / 30,192,806 bytes** and **10 empty asset folders**:

- Nine unused retired gift/backpack image sets and the unused NavigationMore image set.
- Superseded intermediate visual screenshots and build logs; final captures, galleries, build36 evidence and functional acceptance records remain.
- The independent StoreKit diagnostic probe for another Bundle/SKU, two empty stderr files and Finder metadata. The probe's purchase outcome records remain.

The exact paths, sizes, reasons and pre-deletion hashes are in `.planning/2026-11-30-yoga-app-planning/cleanup-manifest-2026-12-02.json`. Every path/hash was checked before deletion. The existing deletion of `docs/social-app-reuse-guide.md` was preserved and its broken README link removed; it is not counted among these51files. Licensed originals, source/deployment repositories and database migration history were retained. All249tracked files outside the intended changes/deletions matched their preservation hashes.

## Local data restrictions

- `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` are explicitly false.
- `LocalDataPolicy` marks the app-owned Documents and Library directories excluded from backup, at launch and whenever a scene becomes active. A failure in one directory does not skip the other; unsuccessful application is logged without file contents and retried on activation.
- Content networking remains ephemeral, credentials remain in the existing device-bound Keychain and media creation continues to use temporary files. No private-data backup/export UI was found. Public video sharing remains a separate content feature.
- [Apple documents backup exclusions as system guidance](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup), **not a guarantee that bytes never appear in a device backup**. This policy cannot disable iOS device backups or erase existing backups. Device-bound Keychain does not mean that no encrypted Keychain data can appear in a backup. Supabase server retention is unchanged.

## Focused verification

- RED: the initial no-op policy failed with `Documents was not excluded from backup.`
- GREEN: the production Foundation policy passed actual filesystem attribute readback, preservation of existing files, container scope, reapplication after resetting a flag, new-directory handling and independent per-directory failure handling. Tests use disposable Mac directories, not the simulator or user files.
- A test initially reread cached URL resource values after resetting a flag. Independent fresh-URL readback proved the disk flag was true while the reused URL still read false. The test now constructs a fresh URL for disk readback.
- Swift frontend parsing, Info.plist/entitlements/project plist lint, source membership and asset-file checks passed. All23Swift files are registered exactly once, including LocalDataPolicy. Dynamically named selected-tab images remain present. `git diff --check` passed.
- **No iOS app build, installation, simulator launch or actual device-backup capture was performed.** Installed build44 predates these source edits. Prior block/report acceptance was reviewed, not rerun; its native final-confirmation limitations remain in the dated reports.

To repeat only the host filesystem check:

```sh
python3 - <<'PY'
from pathlib import Path
import subprocess, tempfile
with tempfile.TemporaryDirectory(prefix='hihey-policy-check-') as directory:
    binary = str(Path(directory) / 'policy-check')
    subprocess.run(['xcrun', 'swiftc', 'HiHey/Core/LocalDataPolicy.swift',
                    'verification/local-data-policy/LocalDataPolicyTests.swift',
                    '-o', binary], check=True)
    subprocess.run([binary], check=True)
PY
```
