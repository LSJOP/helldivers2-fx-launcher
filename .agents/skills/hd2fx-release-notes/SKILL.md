---
name: hd2fx-release-notes
description: Maintain offline What's New, bilingual changelogs and the GitHub Release together when preparing or verifying any HD2 FX Launcher Stable or public Beta from v1.8.0 onward.
---

# Prepare release notes

Work from the launcher root. Apply [release policy](../../../docs/NATIVE_UPDATES.md#current-release-policy--发布规则) and existing release authorization. This skill does not authorize a tag, upload, publication or a new Beta. Skip public announcements for internal builds.

## Check the shipped changes

1. Resolve `PREVIOUS` to the last published tag in the same channel and `CANDIDATE` to the exact proposed source. Exclude drafts, unpublished tags and the other channel. Check `git diff --stat "$PREVIOUS" "$CANDIDATE"`, `git log --oneline "$PREVIOUS..$CANDIDATE"` and the actual relevant diffs. Reconcile the current ledger, tests and applicable live evidence. Recheck the final delta before freezing the build.
2. Select three to five distinct, verified changes players notice. Describe the action or result in plain language. Omit implementation details, commit messages, plans and unverified support. State any material compatibility or migration limit. Do not infer game acceptance from fixtures.
3. Set `TAG` from `native-app/Config/Updates.xcconfig` with a leading `v`. Use `MARKETING_VERSION` for Stable and `HD2_BETA_RELEASE_VERSION` for public Beta. Preserve prior entries in `native-app/Resources/release-notes-v1.json`. Add the version without `v`, numeric `CURRENT_PROJECT_VERSION`, `stable` or `beta`, ISO publication date and exact GitHub tag URL. Use `null` for the date until preparing the actual release.
4. Reference consecutive `ui.update.highlights.VERSION.N` keys in `native-locales.json`. Write equivalent English and Simplified Chinese text and translate the other eight native locales. Use the existing plain-text limit of 240 characters. Classify each item as `new` (新增), `improved` (优化), `fixed` (修复), `compatibility` (兼容性) or `important` (重要提示). Omit empty categories. Use `highlight: true` sparingly for changes needed by users skipping versions. Important items are always included.

## Render and verify

Use an output file outside the checkout. Replace `--prepare` with `--preview` for an undated offline draft. Preview leaves the changelogs untouched.

```sh
OUT="$(mktemp -d)"
python3 -IB native-app/script/beta_release_notes.py "$TAG" --prepare "$OUT/notes.md"
python3 -IB native-app/script/check_localization.py
python3 -B script/check_docs.py --allow-pending-tag
git diff -- CHANGELOG.md CHANGELOG.zh-CN.md native-app/Resources
```

Keep the generated sections intact. Add technical details below them in each changelog and after the generated GitHub fragment. Use the rendered file for the existing Stable draft. The public Beta script renders the same fragment from the verified signed summary. Check a local body with `python3 -IB native-app/script/beta_release_notes.py "$TAG" --check-body "$OUT/notes.md"`. Regenerate from the index if the verified scope, version, date, build or text changes before freezing. Keep the same reviewed resources in all signed artifacts.

The existing release scripts check the exact channel, version, build, offline resources in full and Core ZIPs, changelog summaries and visible GitHub draft text. Resolve differences at the source. Retain normal signature, recovery and channel checks. No additional approval or in-place update test is required for notes alone.
