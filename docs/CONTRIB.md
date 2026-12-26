# KOReader contrib maintenance

Notebook is already included in KOReader contrib: [initial submission #194](https://github.com/koreader/contrib/pull/194).
The [v1.11.4 pointer update #231](https://github.com/koreader/contrib/pull/231) was also merged.
Listing is separate from inclusion in official KOReader releases.

Contrib pins a commit; it does not automatically track new releases. Inkbound Tools
maintains a [shared stable-release sync script and maintenance guide](https://github.com/inkbound-tools/.github/blob/main/docs/MAINTENANCE.md).
The script proposes stable Notebook and Library Sync updates in one PR, checks
release artifacts and CI, and never merges upstream changes automatically.
Run it on request after stable publication; no scheduled tasks or commit/push hooks are installed.

Use upstream release ZIPs for installation: source under `lua/` is not an installable
plugin directory. Before publishing a stable release, run `make ci` and
`python3 tools/test-native-features.py --all-languages`; describe actual verification
without inferring physical stylus or e-ink validation from offscreen checks.
[Reader annotations](READER_ANNOTATIONS.md) remain a future integration plan.

The organization transfer is deferred because pre-1.11.4 updaters reject the new
owner's asset URLs. Keep the existing repository and both allowed updater roots;
see the shared maintenance guide before changing ownership.
